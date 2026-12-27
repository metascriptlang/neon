#!/bin/sh
# Neon Refresh transform: the fixture's own build.ms names the module pass, so
# every program here runs from this directory, under -d:refresh, on both targets.
# largeModule.ms sends Void's 4100-line shader module through the pass, within the default loop budget of a macro.
MSC=${MSC:-msc}
cd "$(dirname "$0")"
fail=0
for file in boundary.ms state.ms navigation.ms strictRead.ms; do
	for target in "" "--target=js"; do
		echo "== refresh ${target:-native} $file"
		"$MSC" test $target -d:refresh $file --tests-in-dir || fail=1
	done
	echo "== refresh native -d:hcr $file"
	"$MSC" test -d:hcr $file --tests-in-dir || fail=1
done
for file in hooks.ms chain.ms; do
	echo "== refresh native -d:hcr $file"
	"$MSC" test -d:hcr $file --tests-in-dir || fail=1
done
echo "== refresh check -d:hcr largeModule.ms"
"$MSC" check -d:hcr largeModule.ms || fail=1
# The same sources in two folders give the same bytes, so a program saved in one is refreshed in place in the other.
echo "== refresh the same program from two folders"
neon=$(cd ../.. && pwd -P)
if command -v cygpath >/dev/null; then neon=$(cygpath -m "$neon"); fi
folders=$(mktemp -d)
for at in first second; do
	mkdir -p "$folders/$at/app"
	cp -R carried/. "$folders/$at/app"
	for f in $(cd carried && find . -name "*.ms"); do sed "s#\"[./]*/src/#\"$neon/src/#" "carried/$f" > "$folders/$at/app/$f"; done
	sed "s#\"../../src/#\"$neon/src/#; s#file:../../../pulse#file:$neon/../pulse#" build.ms > "$folders/$at/app/build.ms"
	(cd "$folders/$at/app" && "$MSC" build --target=js -d:refresh app.ms --output="../$at.js" >/dev/null 2>&1) || true
done
if [ ! -s "$folders/first/first.js" ] || [ ! -s "$folders/second/second.js" ]; then echo "FAIL the program did not build"; fail=1
elif ! node "$folders/first/first.js" | grep -q kept0; then echo "FAIL the program does not show its row"; fail=1
elif cmp -s "$folders/first/first.js" "$folders/second/second.js"; then echo "ok   both folders give the same bytes"
else echo "FAIL the program names the folder it was compiled in:"; diff "$folders/first/first.js" "$folders/second/second.js" | grep '^[<>]' | cut -c1-160 | head -6; fail=1; fi
rm -rf "$folders"
exit $fail
