#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$(mktemp -d "${TMPDIR:-/tmp}/neon-terminal.XXXXXX")"
trap 'rm -rf "$out"' EXIT
msc build tests/terminal/app.ms --output="$out/app"
python3 -I tests/terminal/pty.py "$out/app"
