#!/bin/sh
# The SwiftUI host on a Mac (docs/SWIFTUI.md): programs of examples/macosNative that check themselves.
# An iPhone's classes run by hand: HOST=swiftui tests/ios/class.sh <Class>.
cd "$(dirname "$0")/.."
[ "$(uname -s)" = Darwin ] || { echo "tests/swiftui.sh: needs macOS; run it through run-remote.sh --mac-away" >&2; exit 2; }
export MSC="${MSC:-msc}" out=out/swiftui
mkdir -p $out
programs=${SWIFTUI_PROGRAMS:-ionInput ionTyping ionScroll ionScrollNested ionHiddenRows ionGradient ionMotion ionAccessibility ionTextFit ionModal}
# shellcheck disable=SC2086
printf '%s\n' $programs | xargs -P 3 -n 1 sh -c '
	"$MSC" build "examples/macosNative/$0.ms" -d:neonSwiftUI --cache-dir="$out/$0.cache" --output="$out/$0" > "$out/$0.log" 2>&1 || rm -f "$out/$0"'
# One window at a time: a covered one is given no frames.
fail=0
for name in $programs; do
	if [ -x "$out/$name" ] && "$out/$name" --check >> "$out/$name.log" 2>&1; then echo "ok   $name"; continue; fi
	echo "FAIL $name"; grep -vE "^ok|warning" "$out/$name.log" | tail -20; fail=1
done
exit $fail
