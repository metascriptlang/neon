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

ENTER = b"\x1b[?1049h\x1b[?25l\x1b[?7l\x1b[?2004h\x1b[?1000h\x1b[?1006h"
RESTORE = b"\x1b[?2026l\x1b[0m\x1b[?1006l\x1b[?1000l\x1b[?2004l\x1b[?7h\x1b[?25h\x1b[?1049l"
INVERSE = b"\x1b[7m"
SYNC_BEGIN = b"\x1b[?2026h"
SYNC_END = b"\x1b[?2026l"
CLEAR_SCREEN = b"\x1b[2J"
WAIT = 30.0
IDLE = 1.5
SETTLE = 0.4
MIN_FRAME_GAP_MS = 16
MAX_IDLE_CPU = 0.6
METER = re.compile(rb"meter (\d+) @(\d+)")
PRESENT = re.compile(rb"\x1b\]2;present ([0-9.]+)\x07")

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
        self.slave = slave
        self.fd = master
        self.termios_before = self.termios_now()
        self.stty_before = self.stty_now()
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

    def termios_now(self):
        for fd in (self.slave, self.fd):
            try:
                return termios.tcgetattr(fd)
            except termios.error:
                pass
        raise RuntimeError("the pty's terminal settings are unreadable")

    def stty_now(self):
        for fd in (self.slave, self.fd):
            done = subprocess.run(["stty", "-a"], stdin=fd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            if done.returncode == 0:
                return done.stdout.decode()
        raise RuntimeError("stty -a cannot read the pty")

    def send(self, data):
        os.write(self.fd, data)

    def send_and_wait(self, data, needle, timeout=5.0):
        mark = len(self.buf)
        start = time.monotonic()
        self.send(data)
        seen = self.wait_for(lambda buf: needle in buf[mark:], timeout)
        return seen, time.monotonic() - start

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


def termios_restored(run, name):
    after = run.termios_now()
    report("%s restores termios and stty -a" % name, after == run.termios_before and run.stty_now() == run.stty_before,
           "lflag before %#x after %#x" % (run.termios_before[3], after[3]))


def check_animation(app):
    run = Session(app, "hold")
    try:
        settled = run.settled()
        echo = run.echo_on()
        shown = meters(run.buf)
        values = [value for value, _ in shown]
        stamps = [stamp for _, stamp in shown]
        presents = [float(m.group(1)) for m in PRESENT.finditer(run.buf)]
        gaps = [b - a for a, b in zip(presents, presents[1:])]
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
        termios_restored(run, name)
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
        termios_restored(run, "a stop")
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
        termios_restored(run, "an exit call")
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
        termios_restored(run, "an error in a frame")
    finally:
        run.close()


TYPED = re.compile(rb"typed \[([^\]]*)\]")


def typed(buf):
    found = TYPED.findall(buf)
    return found[-1].decode() if found else None


def check_input(app):
    run = Session(app, "input")
    try:
        started = run.wait_for(lambda buf: b"typed []" in buf)
        flags = termios.tcgetattr(run.slave)
        raw = not (flags[3] & (termios.ICANON | termios.ECHO | termios.ISIG))
        report("input app starts and puts the terminal in raw mode", started and raw, "typed line shown %s, lflag %#x (ICANON/ECHO/ISIG off: %s)" % (started, flags[3], raw))

        seen, _ = run.send_and_wait(b"\t", INVERSE)
        report("tab focuses the TextInput and marks it", seen, "reversed caret cell in the next frame: %s" % seen)

        seen, _ = run.send_and_wait(b"hello", b"typed [hello]")
        report("keys typed into a TextInput appear on screen", seen, "typed line %r" % typed(run.buf))

        run.send(b"\x1b")
        time.sleep(0.02)
        seen, _ = run.send_and_wait(b"[D", b"last key ArrowLeft")
        run.send_and_wait(b"X", b"typed [hellXo]")
        report("an arrow split across two reads still decodes", seen and typed(run.buf) == "hellXo", "last key seen %s, typed line %r" % (seen, typed(run.buf)))

        run.send(b"\x1b[H")
        run.send_and_wait(b"Z", b"typed [ZhellXo]")
        seen, _ = run.send_and_wait(b"\x7f", b"typed [hellXo]")
        report("home, insert and backspace edit in place", seen, "typed line %r" % typed(run.buf))

        seen, _ = run.send_and_wait("\u00e9".encode(), "typed [\u00e9hellXo]".encode())
        report("UTF-8 text is typed as one character", seen, "typed line %r" % typed(run.buf))

        seen, _ = run.send_and_wait(b"\x1b[200~<<paste & more>>\x1b[201~", "typed [\u00e9<<paste & more>>hellXo]".encode())
        report("a bracketed paste inserts verbatim", seen, "typed line %r" % typed(run.buf))

        seen, took = run.send_and_wait(b"\x1b", b"last key Escape")
        report("a lone escape decodes after the timeout", seen and 0.04 <= took <= 1.0, "decoded %s after %.0f ms" % (seen, took * 1000))

        seen, _ = run.send_and_wait(b"\t", INVERSE + b"press count 0")
        report("tab moves the focus mark to the Pressable", seen, "marked frame seen %s" % seen)
        seen, _ = run.send_and_wait(b"\r", b"press count 1")
        report("enter on a Pressable fires its onPress", seen, "count line seen %s" % seen)
        seen, _ = run.send_and_wait(b" ", b"press count 2")
        report("space on a Pressable fires its onPress", seen, "count line seen %s" % seen)

        run.send(b"\x1b[Z")
        seen, _ = run.send_and_wait(b"k", b"k")
        report("shift-tab goes back to the TextInput", "k" in (typed(run.buf) or ""), "typed line %r" % typed(run.buf))

        seen, _ = run.send_and_wait("\U0001F600".encode(), "\U0001F600".encode())
        report("a character outside the BMP is typed and painted as valid UTF-8", seen and "\U0001F600" in (typed(run.buf) or ""), "typed line %r" % typed(run.buf))

        run.send(b"\x03")
        status = run.finish()
        tail = run.buf[-len(RESTORE):]
        report("ctrl-c ends the app as a SIGINT with the terminal restored", os.WIFSIGNALED(status) and os.WTERMSIG(status) == signal.SIGINT and tail == RESTORE,
               "%s, last bytes %r" % (run.describe(), tail))
        after = run.termios_now()
        report("termios after ctrl-c equals termios before", after == run.termios_before, "lflag before %#x after %#x" % (run.termios_before[3], after[3]))
        report("stty -a after ctrl-c equals stty -a before", run.stty_now() == run.stty_before, "%d characters compared" % len(run.stty_before))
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
    check_input(app)
    check_pipe(app)
    print("%d check(s) failed" % len(failures) if failures else "all checks passed", flush=True)
    sys.exit(1 if failures else 0)


main()
