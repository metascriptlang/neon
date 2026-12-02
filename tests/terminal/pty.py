import fcntl
import os
import pty
import re
import select
import signal
import struct
import subprocess
import sys
import termios
import time

ENTER = b"\x1b[?1049h\x1b[?25l\x1b[?7l"
RESTORE = b"\x1b[?2026l\x1b[0m\x1b[?7h\x1b[?25h\x1b[?1049l"
SYNC_BEGIN = b"\x1b[?2026h"
SYNC_END = b"\x1b[?2026l"
CLEAR_SCREEN = b"\x1b[2J"
WAIT = 30.0
IDLE = 1.5
SETTLE = 0.4
MIN_FRAME_GAP_MS = 14
MAX_IDLE_CPU = 0.6
METER = re.compile(rb"meter (\d+) @(\d+)")

failures = []


def report(name, ok, detail):
    print(("PASS " if ok else "FAIL ") + name + ": " + detail, flush=True)
    if not ok:
        failures.append(name)


def set_size(fd, columns, rows):
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, columns, 0, 0))


class Session:
    def __init__(self, app, mode, columns=80, rows=24):
        self.buf = b""
        self.eof = False
        self.status = None
        self.cpu = None
        master, slave = pty.openpty()
        set_size(slave, columns, rows)
        pid = os.fork()
        if pid == 0:
            os.close(master)
            os.setsid()
            fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
            for target in (0, 1, 2):
                os.dup2(slave, target)
            os.close(slave)
            os.execv(app, [app, mode])
        self.pid = pid
        self.fd = master
        self.slave = slave

    def echo_on(self):
        for fd in (self.slave, self.fd):
            try:
                return bool(termios.tcgetattr(fd)[3] & termios.ECHO)
            except termios.error:
                pass
        raise RuntimeError("the pty's terminal settings are unreadable")

    def set_size(self, columns, rows):
        set_size(self.slave, columns, rows)

    def reap(self, block):
        if self.status is not None:
            return True
        done, status, usage = os.wait4(self.pid, 0 if block else os.WNOHANG)
        if done == 0:
            return False
        self.status = status
        self.cpu = usage.ru_utime + usage.ru_stime
        return True

    def pump(self, timeout):
        if self.eof:
            time.sleep(timeout)
            return
        ready, _, _ = select.select([self.fd], [], [], timeout)
        if ready:
            try:
                data = os.read(self.fd, 65536)
            except OSError:
                data = b""
            if data:
                self.buf += data
            elif self.reap(False):
                self.eof = True
            return
        if self.reap(False):
            ready, _, _ = select.select([self.fd], [], [], 0.2)
            if not ready:
                self.eof = True

    def wait_for(self, condition, timeout=WAIT):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            if condition(self.buf):
                return True
            if self.eof:
                return condition(self.buf)
            self.pump(0.05)
        return condition(self.buf)

    def quiet_for(self, seconds):
        mark = len(self.buf)
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            self.pump(0.05)
        return len(self.buf) - mark

    def finish(self, timeout=WAIT):
        self.wait_for(lambda _: self.eof, timeout)
        if self.status is None:
            os.kill(self.pid, signal.SIGKILL)
            self.reap(True)
            self.eof = True
        return self.status

    def describe(self):
        if self.status is None:
            return "running"
        if os.WIFSIGNALED(self.status):
            return "killed by signal %d" % os.WTERMSIG(self.status)
        return "exit %d" % os.WEXITSTATUS(self.status)

    def settled(self):
        reached = self.wait_for(lambda buf: any(value == 100 for value, _ in meters(buf)))
        end = time.monotonic() + SETTLE
        mark = len(self.buf)
        while time.monotonic() < end:
            self.pump(0.05)
            if len(self.buf) != mark:
                mark = len(self.buf)
                end = time.monotonic() + SETTLE
        return reached

    def close(self):
        if self.status is None:
            os.kill(self.pid, signal.SIGKILL)
            self.reap(True)
        os.close(self.fd)
        os.close(self.slave)


def frames(buf):
    found = []
    at = 0
    while True:
        begin = buf.find(SYNC_BEGIN, at)
        if begin < 0:
            return found
        end = buf.find(SYNC_END, begin + len(SYNC_BEGIN))
        if end < 0:
            return found
        found.append(buf[begin + len(SYNC_BEGIN):end])
        at = end + len(SYNC_END)


def meters(buf):
    return [(int(m.group(1)), int(m.group(2))) for m in (METER.search(f) for f in frames(buf)) if m]


def check_animation(app):
    run = Session(app, "hold")
    try:
        settled = run.settled()
        echo = run.echo_on()
        shown = meters(run.buf)
        values = [value for value, _ in shown]
        stamps = [stamp for _, stamp in shown]
        gaps = [b - a for a, b in zip(stamps, stamps[1:])]
        report("animation starts on the alternate screen", run.buf.startswith(ENTER) and not echo,
               "first bytes %r, echo %s" % (run.buf[:len(ENTER)], "on" if echo else "off"))
        report("animation reaches its target", settled and values[-1:] == [100], "%d frames, last meter %s" % (len(values), values[-1:]))
        report("animation moves forward on every frame", len(values) >= 12 and all(b > a or b == a == 100 for a, b in zip(values, values[1:])),
               "meter %s" % values)
        report("animation frames keep the 16 ms cap", bool(gaps) and min(gaps) >= MIN_FRAME_GAP_MS,
               "gaps ms min %s median %s max %s" % (min(gaps, default=None), sorted(gaps)[len(gaps) // 2] if gaps else None, max(gaps, default=None)))
        report("every frame is one synchronized write", run.buf.count(SYNC_BEGIN) == run.buf.count(SYNC_END), "%d begins, %d ends" % (run.buf.count(SYNC_BEGIN), run.buf.count(SYNC_END)))

        silent = run.quiet_for(IDLE)
        report("idle app writes no byte", silent == 0, "%d bytes in %.1f s after the last frame" % (silent, IDLE))

        os.kill(run.pid, signal.SIGINT)
        run.finish()
        report("idle app uses no cpu", run.cpu is not None and run.cpu < MAX_IDLE_CPU,
               "%.3f s cpu over the animation plus %.1f s idle" % (run.cpu or -1, IDLE))
    finally:
        run.close()


def check_resize(app):
    run = Session(app, "hold", 80, 24)
    try:
        run.settled()
        run.quiet_for(0.3)
        before = len(frames(run.buf))
        run.set_size(100, 30)
        got = run.wait_for(lambda buf: len(frames(buf)) > before)
        grown = frames(run.buf)[before:] if got else []
        report("resize repaints in full at the new width",
               len(grown) == 1 and CLEAR_SCREEN in grown[0] and ("─" * 100).encode() in grown[0] and ("─" * 101).encode() not in grown[0],
               "%d frames, clears screen %s, 100 cells rule %s" % (
                   len(grown), bool(grown) and CLEAR_SCREEN in grown[0], bool(grown) and ("─" * 100).encode() in grown[0]))
        again = len(frames(run.buf))
        run.set_size(40, 10)
        got = run.wait_for(lambda buf: len(frames(buf)) > again)
        shrunk = frames(run.buf)[again:] if got else []
        report("resize to a narrower terminal repaints at that width",
               len(shrunk) == 1 and CLEAR_SCREEN in shrunk[0] and ("─" * 40).encode() in shrunk[0] and ("─" * 41).encode() not in shrunk[0],
               "%d frames, 40 cells rule %s" % (len(shrunk), bool(shrunk) and ("─" * 40).encode() in shrunk[0]))
        extra = run.quiet_for(0.5)
        report("resize leaves the app idle afterwards", extra == 0, "%d bytes after the repaints" % extra)
    finally:
        os.kill(run.pid, signal.SIGKILL)
        run.close()


def check_signal(app, sig, name):
    run = Session(app, "hold")
    try:
        run.settled()
        run.quiet_for(0.3)
        os.kill(run.pid, sig)
        status = run.finish()
        tail = run.buf[-len(RESTORE):]
        report("%s restores the terminal" % name, tail == RESTORE, "last bytes %r" % tail)
        report("%s ends the process by that signal" % name, os.WIFSIGNALED(status) and os.WTERMSIG(status) == sig, run.describe())
        report("%s restores echo" % name, run.echo_on(), "echo %s" % ("on" if run.echo_on() else "off"))
    finally:
        run.close()


def check_stop(app):
    run = Session(app, "stop")
    try:
        status = run.finish()
        tail = run.buf[-len(RESTORE):]
        report("a stop restores the terminal and the app ends by itself", os.WIFEXITED(status) and os.WEXITSTATUS(status) == 0 and tail == RESTORE,
               "%s, last bytes %r" % (run.describe(), tail))
        report("a stop restores echo", run.echo_on(), "echo %s" % ("on" if run.echo_on() else "off"))
        values = [value for value, _ in meters(run.buf)]
        report("a stop comes at the end of the animation", len(values) >= 20 and values[-1] >= 95, "%d frames, last meter %s" % (len(values), values[-1:]))
    finally:
        run.close()


def check_exit(app):
    run = Session(app, "exit")
    try:
        status = run.finish()
        tail = run.buf[-len(RESTORE):]
        report("an exit call restores the terminal", os.WIFEXITED(status) and os.WEXITSTATUS(status) == 3 and tail == RESTORE,
               "%s, last bytes %r" % (run.describe(), tail))
        report("an exit call restores echo", run.echo_on(), "echo %s" % ("on" if run.echo_on() else "off"))
    finally:
        run.close()


def check_crash(app):
    run = Session(app, "crash")
    try:
        status = run.finish()
        restore_at = run.buf.rfind(RESTORE)
        message_at = run.buf.find(b"terminal: unhandled error:")
        report("an error in a frame restores the terminal before it reports",
               restore_at >= 0 and message_at > restore_at and b"the app failed after its animation" in run.buf[message_at:],
               "restore at %d, message at %d" % (restore_at, message_at))
        report("an error in a frame ends the process with exit 1", os.WIFEXITED(status) and os.WEXITSTATUS(status) == 1, run.describe())
        report("an error in a frame restores echo", run.echo_on(), "echo %s" % ("on" if run.echo_on() else "off"))
    finally:
        run.close()


def check_pipe(app):
    done = subprocess.run([app, "hold"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL, timeout=WAIT)
    report("a pipe is refused by name and gets no escape", done.returncode == 1 and b"standard output is not a terminal" in done.stderr and b"\x1b" not in done.stdout,
           "exit %d, stderr %r, %d stdout bytes" % (done.returncode, done.stderr[-80:], len(done.stdout)))


def main():
    app = os.path.abspath(sys.argv[1])
    check_animation(app)
    check_resize(app)
    check_signal(app, signal.SIGINT, "SIGINT")
    check_signal(app, signal.SIGTERM, "SIGTERM")
    check_stop(app)
    check_exit(app)
    check_crash(app)
    check_pipe(app)
    print("%d check(s) failed" % len(failures) if failures else "all checks passed", flush=True)
    sys.exit(1 if failures else 0)


main()
