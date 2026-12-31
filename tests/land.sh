#!/bin/sh
# What a branch runs before it lands: the tests, lanes and programs its changes reach (tools/reached.py), each part one
# job. With --all it is the full gate, which tools/daily.sh runs on main once a day.
#     tests/land.sh <log dir> [<base> | --all]
# GATE_REMOTE names a runner that takes `<host flags> --job <label> -- <command>`, and the parts then run at the same
# time, each on a host of its own. Without it they run here, one after another. GATE_ONLY names the parts to run again.
cd "$(dirname "$0")/.."
logs=${1:?usage: tests/land.sh <log dir> [<base> | --all]}
mkdir -p "$logs"
picked=$(python3 tools/reached.py ${2:-}) || exit 2
eval "$picked"
tip=$(git rev-parse --short HEAD)
parts=""
# part <name> <host flags> <minutes> <command>
part() {
	case " ${GATE_ONLY-$1} " in *" $1 "*) ;; *) return 0 ;; esac
	parts="$parts $1"
	if [ -n "${GATE_REMOTE:-}" ]; then
		# shellcheck disable=SC2086
		{ "$GATE_REMOTE" $2 --job "${GATE_NAME:-land}: $1 @$tip, about $3 min" -- bash -c "$4" > "$logs/$1.log" 2>&1; echo $? > "$logs/$1.rc"; } &
		sleep 2
	else
		sh -c "$4" > "$logs/$1.log" 2>&1
		echo $? > "$logs/$1.rc"
	fi
}
# share <k> <n> <file>...: every n-th file from the k-th, so no command line carries the whole list; Windows takes 32 KB.
share() { k=$1 n=$2; shift 2; printf '%s\n' "$@" | awk -v k="$k" -v n="$n" '(NR - 1) % n == k' | tr '\n' ' '; }
shards=$((($(echo "$GATE_FILES" | wc -w) + 59) / 60))
i=0
while [ $i -lt $shards ]; do
	part "files$i" "--no-mac --cores 4" 5 "GATE_SHARD=0/1 GATE_FILES='$(share $i $shards $GATE_FILES)' sh tests/run.sh"
	i=$((i + 1))
done
[ -z "$GATE_GUESTS" ] || part guests "--no-mac --cores 4" 10 "GATE_SHARD=raiser GATE_GUESTS='$GATE_GUESTS' sh tests/run.sh"
for lane in $GATE_LANES; do
	part "$lane" "--no-mac --cores 3" 10 "GATE_SHARD=lanes GATE_LANES=$lane GATE_BROWSER='$GATE_BROWSER' sh tests/run.sh"
done
[ -z "$CANVAS" ] || part canvas "--linux-kernel emsdk --cores 3 --ram 6" 3 "sh tests/canvas.sh"
[ -z "$SWIFTUI" ] || part swiftui "--mac-away --cores 3" 3 "sh tests/swiftui.sh"
if [ -n "$DEVICE_FILES$DESKTOP" ]; then
	shards=$((($(echo "$DEVICE_FILES" | wc -w) + 19) / 20))
	[ $shards -gt 0 ] || shards=1
	i=0
	while [ $i -lt $shards ]; do
		part "darwin$i" "--mac-away --cores 2" 20 "DESKTOP='$([ $i != 0 ] || echo "$DESKTOP")' DEVICE_FILES='$(share $i $shards $DEVICE_FILES)' sh tests/darwin.sh"
		i=$((i + 1))
	done
fi
wait
fail=0
for name in $parts; do
	rc=$(cat "$logs/$name.rc" 2>/dev/null || echo "no result")
	echo "$name: $rc"
	[ "$rc" = 0 ] || fail=1
done
exit $fail
