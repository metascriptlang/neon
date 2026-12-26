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
echo "== refresh native -d:hcr hooks.ms"
"$MSC" test -d:hcr hooks.ms --tests-in-dir || fail=1
echo "== refresh check -d:hcr largeModule.ms"
"$MSC" check -d:hcr largeModule.ms || fail=1
exit $fail
