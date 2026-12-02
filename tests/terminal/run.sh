#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
command -v python3 >/dev/null || { echo "tests/terminal needs python3 for its pty harness" >&2; exit 2; }
out="$(mktemp -d "${TMPDIR:-/tmp}/neon-terminal.XXXXXX")"
trap 'rm -rf "$out"' EXIT
case "$(uname -s)" in
MINGW* | MSYS* | CYGWIN*)
	msc build tests/terminal/app.ms --output="$out/app.exe"
	python3 -I tests/terminal/conpty.py "$out/app.exe"
	;;
*)
	msc build tests/terminal/app.ms --output="$out/app"
	python3 -I tests/terminal/pty.py "$out/app"
	if command -v tmux >/dev/null; then
		bash tests/terminal/emulator.sh "$out/app"
	else
		echo "SKIP the tmux emulator cross-check: tmux is not installed"
	fi
	;;
esac
