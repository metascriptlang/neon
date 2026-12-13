#!/bin/sh
# Neon test gate — every test file of tests/ and neon-ui/tests/ but the browser ones and the *Server.test.ms files runs
# native, then --target=js. The *Server.test.ms files run in the SSR lane under -d:server, the
# one build with a server renderer. Then the browser lane in real Chrome, then the edge lane in workerd.
# js-lane skips: tests/style/style.test.ms, tests/style/styleDirectionVoid.test.ms, tests/platform/void.test.ms, tests/platform/voidPark.test.ms,
# tests/platform/voidInput.test.ms, voidFont.test.ms, canvasFont.test.ms, voidActivation.test.ms, windowHost.test.ms and sokolInput.test.ms import the Void platform
# host, a C-only sibling repo; tests/platform/ionAudio.test.ms and ionAppServices.test.ms import Ion's runtime, C-only;
# tests/platform/native<Name>.test.ms files link the native host against a C mock bridge.
# tests/platform/raiserBridge.test.ms embeds the compiler to run a Raiser guest: C-only, and --tests-in-dir keeps the compiler's own tests out.
# tests/browser is bound to a real DOM: it has no C lowering and no `document`
# under node, so it runs only through tests/browser/run.sh.
# The macOS window and GPU programs run apart in tests/darwin.sh, so this gate takes any host
# (run-remote.sh with no platform flag) and only that script takes a Mac (run-remote.sh --mac).
MSC=${MSC:-msc}
cd "$(dirname "$0")/.."
for d in tests/browser tests/edge; do
	[ -d "$d/node_modules" ] || npm install --prefix "$d" || { echo "npm install --prefix $d failed; the lane in $d cannot run" >&2; exit 2; }
done
files=$(find tests neon-ui/tests -name "*.test.ms" -not -name "*Server.test.ms" -not -path "tests/browser/*" | sort)
fail=0
# The native lane builds its files as indexes of LANE_CHUNK files, as void's src/test/index.ms, and runs each index
# with --tests-isolated: one link, then one process per tested module, because neon's runtime state is process-global
# (a file that halts reactivity on purpose would fail every later file sharing its process). One index of all 377
# native files needed over 14 GB and was killed for memory on rtx. The JS lane runs one file per build, as
# --tests-isolated is C-only. A file named in APART runs alone: it does not build on main (BUGS.md §3), or needs its
# own define. An index that stops before its summary fails the gate; the compiler's error names the file.
APART="tests/render/flatList.test.ms tests/components/flutterListsApp.test.ms tests/platform/voidRetain.test.ms tests/render/scene2dLabelStyle.test.ms tests/render/scene3dDecal.test.ms tests/render/scene3dLine.test.ms tests/platform/sokolCanvas.test.ms"
# The JS lane's known reds that stop a whole JS index (BUGS.md §3): a module JS cannot resolve, or a module that throws as it loads.
JS_APART="tests/platform/ionStorage.test.ms tests/platform/windowsLayerCurve.test.ms tests/render/scene3dBorrow.test.ms"
alone() {
	case "$1" in
	*platform/sokolCanvas.test.ms) VOID_DUMMY_FRAMES=1 "$MSC" test -d:voidDummy "$1" --tests-in-dir ;;
	*) "$MSC" test $2 "$1" --tests-in-dir ;;
	esac
}
LANE_CHUNK=50
runIndex() {
	name=$1; flags=$2; index=$3; count=$4
	echo "== $name index $index ($count files, one process each)"
	log=$("$MSC" test $flags "$index" --tests-in-dir --tests-isolated 2>&1); rc=$?
	echo "$log"
	if ! echo "$log" | grep -q "Test Files"; then
		echo "== $name index $index stopped before its summary: a build error above names its file"
		fail=1
	elif [ $rc -ne 0 ]; then
		fail=1
	fi
	rm -f "$index"
}
lane() {
	name=$1; flags=$2; shift 2
	for dir in tests neon-ui/tests; do
		part=0; count=0; index=""
		for f in "$@"; do
			case "$f" in "$dir"/*) ;; *) continue ;; esac
			if [ $count -eq 0 ]; then part=$((part + 1)); index="$dir/.gate-$name-$part.ms"; : > "$index"; fi
			echo "import \"./${f#$dir/}\";" | sed 's/\.ms";$/";/' >> "$index"
			count=$((count + 1))
			if [ $count -eq $LANE_CHUNK ]; then runIndex "$name" "$flags" "$index" $count; count=0; fi
		done
		if [ $count -gt 0 ]; then runIndex "$name" "$flags" "$index" $count; fi
	done
}
native=""
for f in $files; do
	case " $APART " in *" $f "*) continue ;; esac
	native="$native $f"
done
lane native "" $native
for f in $APART; do echo "== native alone $f"; alone "$f" "" || fail=1; done
exit $fail
