#!/bin/sh
# The SwiftUI host on a Mac (docs/SWIFTUI.md): programs of examples/macosNative that check themselves, three at a time.
# An iPhone's classes run by hand: HOST=swiftui tests/ios/class.sh <Class>.
cd "$(dirname "$0")/.."
[ "$(uname -s)" = Darwin ] || { echo "tests/swiftui.sh: needs macOS; run it through run-remote.sh --mac-away" >&2; exit 2; }
export MSC="${MSC:-msc}" out=out/swiftui
mkdir -p $out
printf '%s\n' ${SWIFTUI_PROGRAMS:-ionInput ionTyping ionScroll ionScrollNested ionMotion ionAccessibility ionTextFit ionModal} | xargs -P 3 -n 1 sh -c '
	{ "$MSC" build "examples/macosNative/$0.ms" -d:neonSwiftUI --cache-dir="$out/$0.cache" --output="$out/$0" && "$out/$0" --check; } > "$out/$0.log" 2>&1 && echo "ok   $0" && exit
	echo "FAIL $0"; grep -vE "^ok|warning" "$out/$0.log" | tail -20; exit 1'
