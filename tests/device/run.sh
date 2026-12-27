#!/bin/sh
# Metal device programs: each opens a Void window, checks its frames on the GPU and exits non-zero on a failed check.
# DEVICE_SHARD=k/n runs only the programs whose 0-based index is k modulo n, as GATE_SHARD does in tests/run.sh.
# DEVICE_FILES names the programs to run in place of all, an empty list for none.
MSC=${MSC:-msc}
cd "$(dirname "$0")/../.."
mkdir -p out/device
fail=0
shard=${DEVICE_SHARD:-0/1}
case "$shard" in
[0-9]*/[1-9]*) ;;
*) echo "DEVICE_SHARD=$shard is not k/n" >&2; exit 2 ;;
esac
for f in $(printf '%s\n' ${DEVICE_FILES-tests/device/*.ms} | LC_ALL=C sort | awk -v k="${shard%/*}" -v n="${shard#*/}" '(NR - 1) % n == k'); do
	name=$(basename "$f" .ms)
	echo "== device $f"
	{ "$MSC" build "$f" --output="out/device/$name" && "out/device/$name"; } || fail=1
done
exit $fail
