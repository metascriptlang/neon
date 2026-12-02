import codecs
import ctypes
import json
import os
import queue
import re
import subprocess
import sys
import tempfile
import threading
import time
import unicodedata
from ctypes import wintypes

k32 = ctypes.WinDLL("kernel32", use_last_error=True)
HPCON = ctypes.c_void_p
EXTENDED_STARTUPINFO_PRESENT = 0x80000
STARTF_USESTDHANDLES = 0x100
PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE = 0x20016
STATUS_CONTROL_C_EXIT = 0xC000013A
WAIT = 30.0
IDLE = 1.5
MAX_IDLE_CPU = 0.6
INNER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "conpty_inner.py")

failures = []


def report(name, ok, detail):
    print(("PASS " if ok else "FAIL ") + name + ": " + detail, flush=True)
    if not ok:
        failures.append(name)


class COORD(ctypes.Structure):
    _fields_ = [("X", ctypes.c_short), ("Y", ctypes.c_short)]


class STARTUPINFOW(ctypes.Structure):
    _fields_ = [("cb", wintypes.DWORD), ("lpReserved", wintypes.LPWSTR), ("lpDesktop", wintypes.LPWSTR),
                ("lpTitle", wintypes.LPWSTR), ("dwX", wintypes.DWORD), ("dwY", wintypes.DWORD),
                ("dwXSize", wintypes.DWORD), ("dwYSize", wintypes.DWORD), ("dwXCountChars", wintypes.DWORD),
                ("dwYCountChars", wintypes.DWORD), ("dwFillAttribute", wintypes.DWORD), ("dwFlags", wintypes.DWORD),
                ("wShowWindow", wintypes.WORD), ("cbReserved2", wintypes.WORD), ("lpReserved2", ctypes.c_void_p),
                ("hStdInput", wintypes.HANDLE), ("hStdOutput", wintypes.HANDLE), ("hStdError", wintypes.HANDLE)]


class STARTUPINFOEXW(ctypes.Structure):
    _fields_ = [("StartupInfo", STARTUPINFOW), ("lpAttributeList", ctypes.c_void_p)]


class PROCESS_INFORMATION(ctypes.Structure):
    _fields_ = [("hProcess", wintypes.HANDLE), ("hThread", wintypes.HANDLE), ("dwProcessId", wintypes.DWORD),
                ("dwThreadId", wintypes.DWORD)]


k32.CreatePipe.argtypes = [ctypes.POINTER(wintypes.HANDLE), ctypes.POINTER(wintypes.HANDLE), ctypes.c_void_p, wintypes.DWORD]
k32.CreatePseudoConsole.argtypes = [COORD, wintypes.HANDLE, wintypes.HANDLE, wintypes.DWORD, ctypes.POINTER(HPCON)]
k32.CreatePseudoConsole.restype = ctypes.c_long
k32.ResizePseudoConsole.argtypes = [HPCON, COORD]
k32.ResizePseudoConsole.restype = ctypes.c_long
k32.ClosePseudoConsole.argtypes = [HPCON]
k32.InitializeProcThreadAttributeList.argtypes = [ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD, ctypes.POINTER(ctypes.c_size_t)]
k32.UpdateProcThreadAttribute.argtypes = [ctypes.c_void_p, wintypes.DWORD, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_void_p]
k32.CreateProcessW.argtypes = [wintypes.LPCWSTR, wintypes.LPWSTR, ctypes.c_void_p, ctypes.c_void_p, wintypes.BOOL, wintypes.DWORD,
                               ctypes.c_void_p, wintypes.LPCWSTR, ctypes.POINTER(STARTUPINFOEXW), ctypes.POINTER(PROCESS_INFORMATION)]
k32.ReadFile.argtypes = [wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p]
k32.WriteFile.argtypes = [wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD), ctypes.c_void_p]
k32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
k32.GetExitCodeProcess.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
k32.TerminateProcess.argtypes = [wintypes.HANDLE, wintypes.UINT]
k32.CloseHandle.argtypes = [wintypes.HANDLE]


def coord(columns, rows):
    return COORD(columns, rows)


def check_hr(hr, what):
    if hr != 0:
        raise RuntimeError("%s failed: HRESULT %#x" % (what, hr & 0xFFFFFFFF))


def width_of(ch):
    if unicodedata.combining(ch):
        return 0
    return 2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1


class Screen:
    def __init__(self, columns, rows):
        self.resize(columns, rows)
        self.alternate = False
        self.cursor_visible = True
        self.decoder = codecs.getincrementaldecoder("utf-8")("replace")
        self.pending = ""

    def resize(self, columns, rows):
        self.columns, self.rows = columns, rows
        self.cells = [[" "] * columns for _ in range(rows)]
        self.inverse = [[False] * columns for _ in range(rows)]
        self.x = self.y = 0
        self.wrap_pending = False
        self.reverse = False

    def text(self, row):
        return "".join(c for c in self.cells[row]).rstrip()

    def all_text(self):
        return "\n".join(self.text(r) for r in range(self.rows))

    def _scroll(self):
        self.cells.pop(0)
        self.cells.append([" "] * self.columns)
        self.inverse.pop(0)
        self.inverse.append([False] * self.columns)

    def _newline(self):
        if self.y + 1 >= self.rows:
            self._scroll()
        else:
            self.y += 1

    def _put(self, ch):
        w = width_of(ch)
        if w == 0:
            return
        if self.wrap_pending or self.x + w > self.columns:
            self.x = 0
            self._newline()
            self.wrap_pending = False
        self.cells[self.y][self.x] = ch
        self.inverse[self.y][self.x] = self.reverse
        for k in range(1, w):
            self.cells[self.y][self.x + k] = ""
            self.inverse[self.y][self.x + k] = self.reverse
        self.x += w
        if self.x >= self.columns:
            self.x = self.columns - 1
            self.wrap_pending = True

    def _erase(self, row, a, b):
        for c in range(max(a, 0), min(b, self.columns)):
            self.cells[row][c] = " "
            self.inverse[row][c] = False

    def _csi(self, params, inter, final):
        private = params.startswith("?")
        nums = [int(p) if p.isdigit() else 0 for p in params.lstrip("?<>=").split(";")] if params.lstrip("?<>=") else []
        n = lambda i, d: (nums[i] if i < len(nums) and nums[i] > 0 else d)
        if private and final in "hl":
            for mode in nums:
                if mode == 1049:
                    self.alternate = final == "h"
                    if final == "h":
                        self._erase_all()
                elif mode == 25:
                    self.cursor_visible = final == "h"
            return
        if private or inter:
            return
        self.wrap_pending = False if final in "HfABCDEFGd" else self.wrap_pending
        if final in "Hf":
            self.y = min(n(0, 1), self.rows) - 1
            self.x = min(n(1, 1), self.columns) - 1
        elif final == "A":
            self.y = max(self.y - n(0, 1), 0)
        elif final == "B":
            self.y = min(self.y + n(0, 1), self.rows - 1)
        elif final == "C":
            self.x = min(self.x + n(0, 1), self.columns - 1)
        elif final == "D":
            self.x = max(self.x - n(0, 1), 0)
        elif final == "E":
            self.y = min(self.y + n(0, 1), self.rows - 1)
            self.x = 0
        elif final == "F":
            self.y = max(self.y - n(0, 1), 0)
            self.x = 0
        elif final == "G":
            self.x = min(n(0, 1), self.columns) - 1
        elif final == "d":
            self.y = min(n(0, 1), self.rows) - 1
        elif final == "J":
            mode = nums[0] if nums else 0
            if mode == 0:
                self._erase(self.y, self.x, self.columns)
                for r in range(self.y + 1, self.rows):
                    self._erase(r, 0, self.columns)
            elif mode == 1:
                self._erase(self.y, 0, self.x + 1)
                for r in range(0, self.y):
                    self._erase(r, 0, self.columns)
            else:
                self._erase_all()
        elif final == "K":
            mode = nums[0] if nums else 0
            if mode == 0:
                self._erase(self.y, self.x, self.columns)
            elif mode == 1:
                self._erase(self.y, 0, self.x + 1)
            else:
                self._erase(self.y, 0, self.columns)
        elif final == "X":
            self._erase(self.y, self.x, self.x + n(0, 1))
        elif final == "P":
            count = n(0, 1)
            row = self.cells[self.y]
            del row[self.x:self.x + count]
            row.extend([" "] * (self.columns - len(row)))
        elif final == "m":
            for code in (nums or [0]):
                if code == 0 or code == 27:
                    self.reverse = False
                elif code == 7:
                    self.reverse = True

    def _erase_all(self):
        for r in range(self.rows):
            self._erase(r, 0, self.columns)

    def feed(self, data):
        text = self.pending + self.decoder.decode(data)
        self.pending = ""
        i = 0
        while i < len(text):
            ch = text[i]
            if ch == "\x1b":
                if i + 1 >= len(text):
                    self.pending = text[i:]
                    return
                nxt = text[i + 1]
                if nxt == "[":
                    j = i + 2
                    while j < len(text) and text[j] in "0123456789;?<>=":
                        j += 1
                    k = j
                    while k < len(text) and text[k] in " !\"#$%&'()*+,-./":
                        k += 1
                    if k >= len(text):
                        self.pending = text[i:]
                        return
                    self._csi(text[i + 2:j], text[j:k], text[k])
                    i = k + 1
                    continue
                if nxt == "]":
                    j = i + 2
                    while j < len(text) and text[j] != "\x07" and not (text[j] == "\x1b" and text[j + 1:j + 2] == "\\"):
                        j += 1
                    if j >= len(text):
                        self.pending = text[i:]
                        return
                    i = j + (2 if text[j] == "\x1b" else 1)
                    continue
                i += 3 if nxt in "()#" else 2
                continue
            if ch == "\r":
                self.x = 0
                self.wrap_pending = False
            elif ch == "\n":
                self._newline()
                self.wrap_pending = False
            elif ch == "\b":
                self.x = max(self.x - 1, 0)
                self.wrap_pending = False
            elif ch == "\t":
                self.x = min((self.x // 8 + 1) * 8, self.columns - 1)
            elif ch >= " " and ch != "\x7f":
                self._put(ch)
            i += 1


class Session:
    def __init__(self, app, mode, columns=80, rows=24, command=None):
        self.screen = Screen(columns, rows)
        self.chunks = queue.Queue()
        self.bytes_seen = 0
        self.log = b""
        self.result_path = tempfile.mktemp(suffix=".json")
        self.exited = None
        in_read, self.in_write = wintypes.HANDLE(), wintypes.HANDLE()
        self.out_read, out_write = wintypes.HANDLE(), wintypes.HANDLE()
        k32.CreatePipe(ctypes.byref(in_read), ctypes.byref(self.in_write), None, 0)
        k32.CreatePipe(ctypes.byref(self.out_read), ctypes.byref(out_write), None, 0)
        self.pc = HPCON()
        check_hr(k32.CreatePseudoConsole(coord(columns, rows), in_read, out_write, 0, ctypes.byref(self.pc)), "CreatePseudoConsole")
        k32.CloseHandle(in_read)
        k32.CloseHandle(out_write)
        size = ctypes.c_size_t()
        k32.InitializeProcThreadAttributeList(None, 1, 0, ctypes.byref(size))
        self.attributes = ctypes.create_string_buffer(size.value)
        if not k32.InitializeProcThreadAttributeList(self.attributes, 1, 0, ctypes.byref(size)):
            raise RuntimeError("InitializeProcThreadAttributeList failed")
        if not k32.UpdateProcThreadAttribute(self.attributes, 0, PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE, self.pc, ctypes.sizeof(HPCON), None, None):
            raise RuntimeError("UpdateProcThreadAttribute failed")
        startup = STARTUPINFOEXW()
        startup.StartupInfo.cb = ctypes.sizeof(STARTUPINFOEXW)
        startup.lpAttributeList = ctypes.cast(self.attributes, ctypes.c_void_p)
        startup.StartupInfo.dwFlags |= STARTF_USESTDHANDLES
        info = PROCESS_INFORMATION()
        command = ctypes.create_unicode_buffer(command or '"%s" -I "%s" "%s" "%s" "%s"' % (sys.executable, INNER, self.result_path, app, mode))
        if not k32.CreateProcessW(None, command, None, None, False, EXTENDED_STARTUPINFO_PRESENT, None, None, ctypes.byref(startup), ctypes.byref(info)):
            raise RuntimeError("CreateProcessW failed: %d" % ctypes.get_last_error())
        self.process = info.hProcess
        k32.CloseHandle(info.hThread)
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        buf = ctypes.create_string_buffer(65536)
        got = wintypes.DWORD()
        while k32.ReadFile(self.out_read, buf, 65536, ctypes.byref(got), None) and got.value:
            self.chunks.put((time.monotonic(), buf.raw[:got.value]))
        self.chunks.put(None)

    def send(self, data):
        wrote = wintypes.DWORD()
        k32.WriteFile(self.in_write, data, len(data), ctypes.byref(wrote), None)

    def pump(self, timeout):
        try:
            item = self.chunks.get(timeout=timeout)
        except queue.Empty:
            return
        while True:
            if item is None:
                self.chunks.put(None)
                time.sleep(timeout)
                return
            _, data = item
            self.bytes_seen += len(data)
            self.log += data
            if b"\x1b[6n" in data:
                self.send(b"\x1b[1;1R")
            self.screen.feed(data)
            try:
                item = self.chunks.get_nowait()
            except queue.Empty:
                return

    def wait_for(self, condition, timeout=WAIT):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            if condition():
                return True
            self.pump(0.05)
        return condition()

    def quiet_for(self, seconds):
        self.pump(0.05)
        mark = self.bytes_seen
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            self.pump(0.05)
        return self.bytes_seen - mark

    def send_and_wait(self, data, condition, timeout=5.0):
        start = time.monotonic()
        self.send(data)
        seen = self.wait_for(condition, timeout)
        return seen, time.monotonic() - start

    def finished(self):
        if self.exited is None and k32.WaitForSingleObject(self.process, 0) == 0:
            code = wintypes.DWORD()
            k32.GetExitCodeProcess(self.process, ctypes.byref(code))
            self.exited = code.value
        return self.exited is not None

    def finish(self, timeout=WAIT):
        self.wait_for(self.finished, timeout)
        self.quiet_for(0.5)
        result = None
        if os.path.exists(self.result_path):
            with open(self.result_path) as handle:
                result = json.load(handle)
        return result

    def resize(self, columns, rows):
        check_hr(k32.ResizePseudoConsole(self.pc, coord(columns, rows)), "ResizePseudoConsole")
        self.screen.resize(columns, rows)

    def close(self):
        if not self.finished():
            k32.TerminateProcess(self.process, 1)
        closer = threading.Thread(target=lambda: k32.ClosePseudoConsole(self.pc), daemon=True)
        closer.start()
        end = time.monotonic() + 3
        while closer.is_alive() and time.monotonic() < end:
            try:
                while True:
                    self.chunks.get_nowait()
            except queue.Empty:
                time.sleep(0.05)
        for handle in (self.in_write, self.out_read, self.process):
            k32.CloseHandle(handle)
        if os.path.exists(self.result_path):
            os.remove(self.result_path)


METER = re.compile(r"^meter (\d+) @(\d+)")


def meter(screen):
    m = METER.match(screen.text(0))
    return int(m.group(1)) if m else None


RUNTIME_CODE_PAGE = 65001


def modes_equal(result):
    if result is None:
        return False
    keep = ("input_mode", "output_mode")
    return all(result["before"][k] == result["after"][k] for k in keep) and result["after"]["input_cp"] == RUNTIME_CODE_PAGE and result["after"]["output_cp"] == RUNTIME_CODE_PAGE


def describe(result):
    if result is None:
        return "no result file"
    return "exit %#x, modes before %s after %s" % (result["code"], result["before"], result["after"])


def check_animation(app):
    run = Session(app, "hold")
    try:
        series = []
        def seen():
            value = meter(run.screen)
            if value is not None and (not series or series[-1] != value):
                series.append(value)
            return value == 100
        reached = run.wait_for(seen)
        run.pump(0.2)
        report("animation reaches its target on the alternate screen", reached and run.screen.alternate and not run.screen.cursor_visible,
               "%d distinct values %s, alternate %s, cursor hidden %s" % (len(series), series[-3:], run.screen.alternate, not run.screen.cursor_visible))
        report("animation moves forward", len(series) >= 8 and all(b > a for a, b in zip(series, series[1:])), "meter %s" % series)
        silent = run.quiet_for(IDLE)
        report("idle app writes no byte", silent == 0, "%d bytes in %.1f s after the last frame" % (silent, IDLE))
        run.send(b"\x03")
        result = run.finish()
        report("ctrl-c ends the app as an interrupt", result is not None and result["code"] == STATUS_CONTROL_C_EXIT, describe(result))
        report("ctrl-c gives the screen back", not run.screen.alternate and run.screen.cursor_visible, "alternate %s, cursor visible %s" % (run.screen.alternate, run.screen.cursor_visible))
        report("console modes equal those before and the code pages are the ones the runtime set before main", modes_equal(result), describe(result))
        report("idle app uses no cpu", result is not None and result["cpu"] < MAX_IDLE_CPU, "%.3f s cpu over the animation plus %.1f s idle" % (result["cpu"] if result else -1, IDLE))
    finally:
        run.close()


def check_resize(app):
    run = Session(app, "hold", 80, 24)
    try:
        run.wait_for(lambda: meter(run.screen) == 100)
        run.pump(0.3)
        run.resize(100, 30)
        grown = run.wait_for(lambda: run.screen.text(1) == "─" * 100)
        report("resize repaints at the new width", grown, "rule row has %d cells" % run.screen.text(1).count("─"))
        run.resize(40, 10)
        shrunk = run.wait_for(lambda: run.screen.text(1) == "─" * 40)
        report("resize to a narrower console repaints at that width", shrunk, "rule row has %d cells" % run.screen.text(1).count("─"))
        run.quiet_for(0.6)
        extra = run.quiet_for(0.5)
        report("resize leaves the app idle afterwards", extra == 0, "%d bytes after the repaints" % extra)
    finally:
        run.close()


def typed(screen):
    m = re.match(r"typed \[(.*)\]$", screen.text(2))
    return m.group(1) if m else None


def check_input(app):
    run = Session(app, "input")
    try:
        started = run.wait_for(lambda: typed(run.screen) == "")
        report("input app starts", started, "screen %r" % run.screen.text(2))
        seen, _ = run.send_and_wait(b"\t", lambda: any(run.screen.inverse[0]))
        report("tab focuses the TextInput and marks it", seen, "reversed cell on row 0: %s" % seen)
        seen, _ = run.send_and_wait(b"hello", lambda: typed(run.screen) == "hello")
        report("keys typed into a TextInput appear on screen", seen, "typed line %r" % typed(run.screen))
        run.send(b"\x1b")
        time.sleep(0.02)
        run.send(b"[D")
        run.send_and_wait(b"X", lambda: typed(run.screen) == "hellXo")
        report("an arrow sequence decodes", typed(run.screen) == "hellXo", "typed line %r" % typed(run.screen))
        run.send(b"\x1b[H")
        run.send_and_wait(b"Z", lambda: typed(run.screen) == "ZhellXo")
        seen, _ = run.send_and_wait(b"\x7f", lambda: typed(run.screen) == "hellXo")
        report("home, insert and backspace edit in place", seen, "typed line %r" % typed(run.screen))
        seen, _ = run.send_and_wait("é".encode(), lambda: typed(run.screen) == "éhellXo")
        report("UTF-8 text is typed as one character", seen, "typed line %r" % typed(run.screen))
        seen, _ = run.send_and_wait(b"\x1b[200~<<paste & more>>\x1b[201~", lambda: typed(run.screen) == "é<<paste & more>>hellXo")
        report("a bracketed paste inserts verbatim", seen, "typed line %r" % typed(run.screen))
        seen, took = run.send_and_wait(b"\x1b", lambda: run.screen.text(3) == "last key Escape")
        report("a lone escape decodes", seen, "decoded %s after %.0f ms" % (seen, took * 1000))
        seen, _ = run.send_and_wait(b"\t", lambda: any(run.screen.inverse[1]))
        report("tab moves the focus mark to the Pressable", seen, "reversed cell on row 1: %s" % seen)
        seen, _ = run.send_and_wait(b"\r", lambda: run.screen.text(1).startswith("press count 1"))
        report("enter on a Pressable fires its onPress", seen, "row 1 %r" % run.screen.text(1))
        seen, _ = run.send_and_wait(b" ", lambda: run.screen.text(1).startswith("press count 2"))
        report("space on a Pressable fires its onPress", seen, "row 1 %r" % run.screen.text(1))
        run.send(b"\x1b[Z")
        run.send_and_wait(b"k", lambda: "k" in (typed(run.screen) or ""))
        report("shift-tab goes back to the TextInput", "k" in (typed(run.screen) or ""), "typed line %r" % typed(run.screen))
        seen, _ = run.send_and_wait("\U0001F600".encode(), lambda: "\U0001F600" in (typed(run.screen) or ""))
        report("a character outside the BMP is typed", seen, "typed line %r, last key line %r" % (typed(run.screen), run.screen.text(3)))
        run.send(b"\x03")
        result = run.finish()
        report("ctrl-c ends the input app as an interrupt", result is not None and result["code"] == STATUS_CONTROL_C_EXIT, describe(result))
        report("console modes and code pages after the input app equal those before", modes_equal(result), describe(result))
    finally:
        run.close()


def check_exit(app, mode, wanted, label):
    run = Session(app, mode)
    try:
        result = run.finish()
        report("%s ends with its exit code" % label, result is not None and result["code"] == wanted, describe(result))
        report("%s gives the screen back" % label, not run.screen.alternate and run.screen.cursor_visible, "alternate %s, cursor visible %s" % (run.screen.alternate, run.screen.cursor_visible))
        report("%s restores console modes and code pages" % label, modes_equal(result), describe(result))
        if mode == "crash":
            report("an error in a frame reports itself after the restore", "terminal: unhandled error" in run.screen.all_text(), "message on the main screen: %s" % ("terminal: unhandled error" in run.screen.all_text()))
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
    check_input(app)
    check_exit(app, "stop", 0, "a stop")
    check_exit(app, "exit", 3, "an exit call")
    check_exit(app, "crash", 1, "an error in a frame")
    check_pipe(app)
    print("%d check(s) failed" % len(failures) if failures else "all checks passed", flush=True)
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
