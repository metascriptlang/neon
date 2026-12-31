#!/usr/bin/env python3
"""Names the parts of the gate a change reaches, as the environment tests/run.sh, tests/darwin.sh and tests/canvas.sh read.

    tools/reached.py [<base>]      what differs from <base> (main), the working tree included
    tools/reached.py --commit <c>  what one commit changed
    tools/reached.py --all         the full gate
    tools/reached.py --check       its own checks

A file reaches another by naming its path in quotes: an import, a @compile, a C #include, a fixture a test opens, and a
header by the source of its name beside it. The branches of every `when` count, so a change under one platform reaches
the programs of all.
"""
import collections, os, re, subprocess, sys

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
QUOTED = re.compile(r'"([^"\s]+)"')
ENDINGS = ("", ".ms", ".jms", ".cms", "/index.ms")
READ = (".ms", ".jms", ".cms", ".mjs", ".js", ".sh", ".c", ".cpp", ".m", ".mm", ".h", ".java", ".json", ".capnp", ".html")
TESTS = ("tests/", "neon-ui/tests/")
CORE = ("tests/core/", "tests/render/emit.test.ms", "tests/render/element.test.ms")
LANES = {
    "macros": ("tests/macros/",), "layers": ("tests/navigation/layers.sh", "tests/navigation/rejects.sh"), "apps": ("tests/apps/",),
    "refresh": ("tests/refresh/",), "windows": ("examples/windowsNative/", "examples/desktopAudio.ms", "tests/platform/windows"),
    "terminal": ("tests/terminal/",), "ssrParity": ("tests/ssrParity/",), "edge": ("tests/edge/",),
}
CANVAS = ("tests/canvas.sh", "tests/browser/voidField", "tests/browser/soundWasm", "tests/browser/soundTap.mjs", "tests/browser/pageStorage", "tests/browser/voidThrow")
# The files a Mac of the SwiftUI host is made of. Most changes reach them; only one in them runs its programs.
SWIFTUI = ("src/platform/swiftui/", "src/platform/macos/", "src/platform/native/", "src/platform/apple/", "tests/swiftui.sh")
DESKTOP = ("examples/macosNative/", "examples/scene3d.ms")
# What a change needs no program to answer for.
PROSE = re.compile(r"\.(md|txt)$|^(docs|\.claude|bench)/|^\.gitignore$")


def edges(name, text, known):
    here = os.path.dirname(name)
    for quoted in QUOTED.findall(text):
        for start in (here, "") if not quoted.startswith(".") else (here,):
            path = os.path.normpath(os.path.join(start, quoted))
            for ending in ENDINGS:
                if path + ending in known:
                    yield path + ending


def users_of(texts):
    known = set(texts)
    users = collections.defaultdict(set)
    for name, text in texts.items():
        for used in edges(name, text, known):
            users[used].add(name)
    for name in known:
        stem, ending = os.path.splitext(name)
        if ending in (".c", ".cpp", ".m") and stem + ".h" in known:
            users[name].add(stem + ".h")
    return users


def reach(changed, users):
    seen, left = set(), list(changed)
    while left:
        name = left.pop()
        if name not in seen:
            seen.add(name)
            left.extend(users.get(name, ()))
    return seen


def under(names, places):
    return sorted(n for n in names if n.startswith(places))


def parts(changed, texts):
    users = users_of(texts)
    seen = reach(changed, users)
    tests = [n for n in seen if n.endswith(".test.ms") and n in texts and n.startswith(TESTS) and not n.startswith("tests/browser/")]
    core = under((n for n in texts if n.endswith(".test.ms")), CORE)
    guests = under(tests, ("tests/platform/raiser",))
    server = [n for n in tests if n.endswith("Server.test.ms")]
    files = sorted(n for n in (set(tests) | set(core)) - set(guests) if not n.endswith("Server.test.ms"))
    lanes = [lane for lane, places in LANES.items() if under(seen, places) or (lane == "ssrParity" and server)]
    programs = re.search(r'^programs="(.*)"$', texts.get("tests/browser/run.sh", ""), re.M)
    runs = [f"tests/browser/{name}.mjs" for name in programs.group(1).split()] if programs else []
    pages = sorted(n for n in seen if re.fullmatch(r"tests/browser/\w+\.test\.ms", n) or n in runs)
    if any(n in seen for n in ("tests/browser/run.sh", "tests/browser/serveApps.ms")):
        pages = sorted(set(runs) | {n for n in texts if re.fullmatch(r"tests/browser/\w+\.test\.ms", n)})
    silent = sorted(c for c in changed if not PROSE.search(c) and not c.startswith(SWIFTUI) and not any(n.startswith((*TESTS, "examples/")) for n in reach([c], users)))
    return {
        "GATE_FILES": files, "GATE_GUESTS": guests, "GATE_LANES": lanes + (["browser"] if pages else []), "GATE_BROWSER": pages,
        "DEVICE_FILES": under((n for n in seen if n.endswith(".ms")), ("tests/device/",)),
        "DESKTOP": ["1"] if under(seen, DESKTOP) else [], "CANVAS": ["1"] if under(seen, CANVAS) else [],
        "SWIFTUI": ["1"] if under(changed, SWIFTUI) else [],
    }, silent


def git(*args):
    return subprocess.run(["git", "-C", ROOT, *args], capture_output=True, text=True, check=True).stdout.split("\n")[:-1]


def tree():
    texts = {}
    for name in git("ls-files", "--cached", "--others", "--exclude-standard"):
        path = os.path.join(ROOT, name)
        if os.path.isfile(path):
            texts[name] = open(path, encoding="utf8", errors="replace").read() if name.endswith(READ) else ""
    return texts


def check():
    texts = {
        "src/a.ms": 'import { b } from "./b";', "src/b.ms": 'when (ios) { @compile("../native/b.m"); }', "native/b.m": '#include "b.h"',
        "native/b.h": "", "src/c.ms": 'import { c } from "./c.h";', "src/c.h": "", "src/c.c": "", "tests/c.test.ms": 'import "../src/c";',
        "probe/p.test.ms": 'import "../src/c";', "src/alone.ms": "", "tests/a.test.ms": 'import "../src/a";\nconst F = "tests/fixtures/one.wav";', "tests/fixtures/one.wav": "",
        "tests/core/c.test.ms": "", "tests/platform/raiserA.test.ms": 'const P = "tests/platform/raiser/a.ms";',
        "tests/platform/raiser/a.ms": 'import "../../../src/a";', "tests/device/d.ms": 'import "../../src/b";', "tests/render/xServer.test.ms": 'import "../../src/a";',
        "tests/apps/one.ms": 'import "../../src/a";', "docs/x.md": "",
        "tests/browser/run.sh": 'programs="tap other"', "tests/browser/tap.mjs": 'build("tests/browser/tap.ms")', "tests/browser/tap.ms": 'import "../../src/a";',
        "tests/browser/other.mjs": "", "tests/browser/one.test.ms": 'import "../../src/a";', "tests/core/cServer.test.ms": "",
    }
    found, silent = parts(["native/b.h"], texts)
    assert found["GATE_FILES"] == ["tests/a.test.ms", "tests/core/c.test.ms"], found
    assert found["GATE_GUESTS"] == ["tests/platform/raiserA.test.ms"] and found["DEVICE_FILES"] == ["tests/device/d.ms"], found
    assert found["GATE_LANES"] == ["apps", "ssrParity", "browser"] and not silent, (found, silent)
    assert found["GATE_BROWSER"] == ["tests/browser/one.test.ms", "tests/browser/tap.mjs"], found
    assert parts(["tests/fixtures/one.wav"], texts)[0]["GATE_FILES"] == ["tests/a.test.ms", "tests/core/c.test.ms"]
    assert parts(["src/c.c"], texts)[0]["GATE_FILES"] == ["tests/c.test.ms", "tests/core/c.test.ms"]
    assert parts(["src/platform/swiftui/a.swift"], texts)[0]["SWIFTUI"] and not found["SWIFTUI"]
    assert parts(["src/alone.ms", "docs/x.md"], texts)[1] == ["src/alone.ms"]
    print("reached.py: ok")


def main(args):
    if args == ["--check"]:
        return check()
    if args == ["--all"]:
        changed = git("ls-files")
    elif args[:1] == ["--commit"]:
        changed = git("show", "--format=", "--name-only", args[1])
    else:
        base = git("merge-base", args[0] if args else "main", "HEAD")[0]
        changed = git("diff", "--name-only", base) + git("ls-files", "--others", "--exclude-standard")
    found, silent = parts(changed, tree())
    for name, values in found.items():
        print(f"{name}='{' '.join(values)}'")
    counts = ", ".join(f"{len(v)} {k}" for k, v in found.items())
    print(f"reached: {len(changed)} changed, {counts}", file=sys.stderr)
    for name in [] if args == ["--all"] else silent:
        print(f"nothing in tests or examples reaches {name}", file=sys.stderr)


if __name__ == "__main__":
    main(sys.argv[1:])
