#!/bin/sh
# The Neon gate's macOS part: the programs that need a macOS window, Metal or AppKit. tests/run.sh runs the rest on
# any host; run this one alone on a Mac: run-remote.sh --mac -- sh tests/darwin.sh. DEVICE_SHARD=k/n splits it over
# n jobs (tests/device/run.sh); the desktop examples go with shard 0, and DESKTOP= (empty) leaves them out.
MSC=${MSC:-msc}
cd "$(dirname "$0")/.."
case "$(uname -s)" in
Darwin) ;;
*) echo "tests/darwin.sh: needs macOS (a window, Metal, AppKit); run it through run-remote.sh --mac" >&2; exit 2 ;;
esac
fail=0
case "${DESKTOP-1}:${DEVICE_SHARD:-0/1}" in
1:0/*)
	echo "== desktop examples/macosNative/ionVoid.ms --check"
	{ "$MSC" build examples/macosNative/ionVoid.ms --output=out/macosIonVoid && out/macosIonVoid --check; } || fail=1
	echo "== desktop examples/scene3d.ms --frames=60"
	{ "$MSC" build examples/scene3d.ms --output=out/scene3dExample && out/scene3dExample --frames=60; } || fail=1
	echo "== apps what a macOS and a terminal app carry"
	sh tests/apps/run.sh macos || fail=1
	;;
esac
tests/device/run.sh || fail=1
exit $fail
