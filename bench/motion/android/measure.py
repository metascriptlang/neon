import re, statistics, subprocess, sys, time

results, pkg = sys.argv[1], sys.argv[2]
TICK_MS = 1000 / int(subprocess.run(["adb", "shell", "getconf", "CLK_TCK"], capture_output=True, text=True).stdout)
JANK_MS = 1000 / 60
POLLS = 10
POLL_GAP = 0.4


class AppGone(Exception):
    pass


def adb(*args):
    return subprocess.run(["adb", *args], capture_output=True, text=True).stdout


def pid():
    return adb("shell", "pidof", pkg).strip()


def cpu(p):
    out = adb("shell", f"cat /proc/{p}/task/*/stat")
    threads = {}
    for line in out.splitlines():
        tid = line.split()[0]
        name = line[line.index("(") + 1:line.rindex(")")]
        rest = line[line.rindex(")") + 2:].split()
        threads[(name, tid)] = (int(rest[11]) + int(rest[12])) * TICK_MS
    return threads


def thread_ms(threads, p, match):
    return sum(v for (name, tid), v in threads.items() if (tid == p if match == "main" else name == match))


def framestats(p):
    text = adb("shell", "dumpsys", "gfxinfo", pkg, "framestats")
    if "---PROFILEDATA---" not in text:
        raise AppGone(adb("logcat", "-d", "-b", "crash")[-1500:])
    block = text.split("---PROFILEDATA---")[1]
    lines = [l for l in block.strip().splitlines() if l.strip()]
    header = lines[0].rstrip(",").split(",")
    rows = []
    for l in lines[1:]:
        cells = l.rstrip(",").split(",")
        if len(cells) == len(header):
            rows.append(dict(zip(header, map(int, cells))))
    return rows


def pct(values, p):
    s = sorted(values)
    if not s:
        return float("nan")
    return s[min(len(s) - 1, int(len(s) * p))]


def temperature():
    battery = re.search(r"temperature: (\d+)", adb("shell", "dumpsys", "battery"))
    return int(battery.group(1)) / 10, 0


def measure(label):
    p = pid()
    adb("shell", "dumpsys", "gfxinfo", pkg, "reset")
    c0, t0 = cpu(p), time.time()
    layer = re.search(r"requestedFrameRate: \{[^}]*FrameRateCategory::(\w+)", adb("shell", "dumpsys", "SurfaceFlinger"))
    seen = {}
    for _ in range(POLLS):
        time.sleep(POLL_GAP)
        for row in framestats(p):
            seen[row["IntendedVsync"]] = row
    c1, t1 = cpu(p), time.time()
    battery, _ = temperature()
    clean = [r for _, r in sorted(seen.items()) if r["Flags"] == 0 and r["FrameCompleted"] < (1 << 62)]
    vsyncs = [r["IntendedVsync"] for r in clean]
    steps = [(b - a) / 1e6 for a, b in zip(vsyncs, vsyncs[1:]) if b - a < 50e6]
    span = (vsyncs[-1] - vsyncs[0]) / 1e9 if len(vsyncs) > 1 else float("nan")
    duration = [(r["FrameCompleted"] - r["IntendedVsync"]) / 1e6 for r in clean]
    slow = sum(1 for d in duration if d > JANK_MS)
    main = thread_ms(c1, p, "main") - thread_ms(c0, p, "main")
    render = thread_ms(c1, p, "RenderThread") - thread_ms(c0, p, "RenderThread")
    seconds = t1 - t0
    frames = len(clean)
    return {
        "label": label, "category": layer.group(1) if layer else "?", "frames": frames, "fps": (frames - 1) / span, "slowPct": 100 * slow / frames,
        "p50": pct(duration, 0.5), "p90": pct(duration, 0.9), "p99": pct(duration, 0.99),
        "period": pct(steps, 0.5), "battery": battery,
        "uiPerFrame": main / (seconds * (frames - 1) / span) if frames > 1 else float("nan"),
        "rtPerFrame": render / (seconds * (frames - 1) / span) if frames > 1 else float("nan"),
        "uiPct": main / (seconds * 1000) * 100,
    }


subprocess.run(["adb", "logcat", "-c"])
log = open(f"{results}/logcat.txt", "w")
logcat = subprocess.Popen(["adb", "logcat", "-v", "epoch", "-s", "NeonBench:I"], stdout=subprocess.PIPE, text=True)
subprocess.run(["adb", "shell", "am", "start", "-W", "-n", f"{pkg}/dev.metascript.app.MainActivity"], capture_output=True)
runs = []
died = ""
deadline = time.time() + 12 * 5 * 12 + 180
for line in logcat.stdout:
    log.write(line)
    log.flush()
    m = re.search(r"BENCH window (\S+) (\d+) round (\d+)", line)
    if m:
        try:
            row = measure(f"{m.group(1)} {m.group(2)}")
        except AppGone as gone:
            died = f"the app died during {m.group(1)} {m.group(2)} round {m.group(3)}:\n{gone}"
            break
        row["round"] = int(m.group(3))
        runs.append(row)
        print(f"round {row['round']} {row['label']}: frames {row['frames']} fps {row['fps']:.1f} over {JANK_MS:.1f} ms {row['slowPct']:.1f}% p50/p90/p99 {row['p50']:.2f}/{row['p90']:.2f}/{row['p99']:.2f} ms ui {row['uiPerFrame']:.2f} ms/frame rt {row['rtPerFrame']:.2f} period {row['period']:.2f} category {row['category']} battery {row['battery']}C", flush=True)
    left = re.search(r"BENCH left (\d+) fields after (.*)", line)
    if left and int(left.group(1)) != 0:
        sys.exit(f"FAIL {left.group(2)}: {left.group(1)} fields still attached after teardown")
    if "BENCH done" in line or time.time() > deadline:
        break
logcat.terminate()

print()
print("| views | mode | rounds | frames | fps | frames over 16.7 ms % | p50 ms | p90 ms | p99 ms | UI ms/frame | UI % of one core | RT ms/frame | vsync period ms | battery C |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for label in dict.fromkeys(r["label"] for r in sorted(runs, key=lambda r: (int(r["label"].split()[1]), r["label"].split()[0]))):
    rows = [r for r in runs if r["label"] == label]
    med = lambda k: statistics.median(r[k] for r in rows)
    mode, n = label.split()
    print(f"| {n} | {mode} | {len(rows)} | {med('frames'):.0f} | {med('fps'):.1f} | {med('slowPct'):.1f} | {med('p50'):.2f} | {med('p90'):.2f} | {med('p99'):.2f} | {med('uiPerFrame'):.2f} | {med('uiPct'):.1f} | {med('rtPerFrame'):.2f} | {med('period'):.2f} | {med('battery'):.1f} |")

if died:
    print()
    print("FAIL " + died)
    sys.exit(1)
if "BENCH done" not in open(f"{results}/logcat.txt").read():
    sys.exit("FAIL the app did not finish")
