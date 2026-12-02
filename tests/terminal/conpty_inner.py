import ctypes
import json
import subprocess
import sys
from ctypes import wintypes

k32 = ctypes.WinDLL("kernel32", use_last_error=True)
k32.GetStdHandle.restype = wintypes.HANDLE
k32.GetProcessTimes.argtypes = [wintypes.HANDLE, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]


def console_state():
    state = {}
    for name, std in (("input_mode", -10), ("output_mode", -11)):
        mode = wintypes.DWORD()
        ok = k32.GetConsoleMode(k32.GetStdHandle(std), ctypes.byref(mode))
        state[name] = mode.value if ok else None
    state["input_cp"] = k32.GetConsoleCP()
    state["output_cp"] = k32.GetConsoleOutputCP()
    return state


def cpu_seconds(handle):
    times = [ctypes.c_ulonglong() for _ in range(4)]
    k32.GetProcessTimes(int(handle), *[ctypes.byref(t) for t in times])
    return (times[2].value + times[3].value) / 1e7


def main():
    result_path, app, mode = sys.argv[1], sys.argv[2], sys.argv[3]
    before = console_state()
    child = subprocess.Popen([app, mode])
    code = child.wait()
    result = {"before": before, "after": console_state(), "code": code & 0xFFFFFFFF, "cpu": cpu_seconds(child._handle)}
    with open(result_path, "w") as out:
        json.dump(result, out)


main()
