#!/bin/bash
# The full gate on main once a day, because a land runs only what it reaches (tests/land.sh). gate-queue calls this every
# pass; it answers at once when nothing is due. Due from 01:00: the hosts are freest until 03:00, when recompiler's daily
# gate starts (merge-train, 2026-12-27). A red that neither the run before nor tests/knownReds.txt has becomes a note in
# .inbox/neon with the lands between. NEON_DAILY_DRY=1 prints the decision and starts nothing.
set -uo pipefail
export LC_ALL=C
W=${NEON_DAILY_ROOT:-$HOME/metascript}
G=$W/.gate-host REPO=$W/neon TREE=$W/neon-wt-daily
D=${NEON_DAILY_STATE:-$G/neon-daily}
mkdir -p "$D"
no() { [ -z "${NEON_DAILY_DRY:-}" ] || echo "no: $1"; exit 0; }

day=$(date +%F)
[ "$(date +%H)" != 00 ] || no "due from 01:00"
[ "$(cat "$D/day" 2>/dev/null)" != "$day" ] || no "main was gated today: $(cat "$D/verdict" 2>/dev/null)"
[ ! -e "$G/queue/main-daily.lock" ] || no "recompiler's daily gate runs"
[ ! -s "$D/pid" ] || ! ps -p "$(cat "$D/pid")" -o command= 2>/dev/null | grep -q daily.sh || no "a run is in flight"
tip=$(git -C "$REPO" rev-parse --short main)
moved="neon $tip"
for sibling in void yoga pulse ion; do moved="$moved, $sibling $(git -C "$W/$sibling" rev-parse --short HEAD)"; done
moved="$moved, msc $(awk '$1 == "binary" { print $2 }' "$HOME/.metascript/BUILD")"
before=$(cat "$D/moved" 2>/dev/null)
[ "$moved" != "$before" ] || no "nothing moved since $before"
if [ -n "${NEON_DAILY_DRY:-}" ]; then echo "yes: $moved; before: ${before:-nothing}"; exit 0; fi
echo $$ > "$D/pid"
trap 'rm -f "$D/pid"' EXIT

if [ ! -e "$TREE/.git" ]; then
	git -C "$REPO" worktree add -q --detach "$TREE" main && mkdir -p "$TREE/deps" && ln -s ../../yoga/deps/yoga "$TREE/deps/yoga" || exit 2
fi
[ -z "$(git -C "$TREE" status --porcelain --untracked-files=no)" ] && git -C "$TREE" checkout -q --detach "$tip" || { echo "neon-daily: $TREE cannot move to $tip"; exit 2; }
logs=$D/$day
rm -rf "$logs"
gate() { (cd "$TREE" && GATE_REMOTE=$G/run-remote.sh GATE_NAME=neon-daily tests/land.sh "$logs" --all); }
began=$(date +%s)
gate > "$D/parts"
# A part whose log has no exit line was cut or lost its host: no answer, so it runs once more.
cut=$(grep -L '^run-remote: rc=' "$logs"/*.log | sed -E 's#.*/##; s#\.log$##' | tr '\n' ' ')
[ -z "$cut" ] || GATE_ONLY="$cut" gate > /dev/null
silent=$(grep -L '^run-remote: rc=' "$logs"/*.log | sed -E 's#.*/##; s#\.log$##' | tr '\n' ' ')

# reds <log>: what the log names, without what changes from run to run: colours, paths, times and measured values.
reds() {
	sed -E $'s/\x1b\\[[0-9;]*m//g' "$1" | grep -aE '^ +× |^ ?FAIL |^ld\.lld: error' |
		sed -E 's#[^ ]*/rr-[a-z]+-[0-9a-f]+(-[0-9]+)?/##g; s/^ *//; s/^(FAIL +[^:]*):.*/\1/; s/ [0-9]+ms$//' | sort -u
}
for log in "$logs"/*.log; do
	part=$(basename "$log" .log)
	[ "$(cat "$logs/$part.rc" 2>/dev/null)" != 0 ] && grep -q '^run-remote: rc=' "$log" || continue
	named=$(reds "$log")
	host=$(sed -nE 's/^run-remote: msc .* on ([a-z0-9]+).*/\1/p' "$log" | head -1)
	echo "${named:-part $part failed and names no test}" | sed "s/\$/	$part on $host/"
done | sort -u > "$D/reds.new"
sed 's/ > .*//' "$TREE/tests/knownReds.txt" | grep '[^ ]' > "$D/known"
touch "$D/reds"
fresh=$(awk -F'\t' 'FILENAME == ARGV[1] { had[$1] = 1; next } !($1 in had)' "$D/reds" "$D/reds.new" | grep -vE -f "$D/known")
count=$(printf '%s' "$fresh" | grep -c .)
if [ "$count" -gt 0 ] || [ -n "$silent" ]; then
	{
		echo "# The daily gate of main found $count new red(s)"
		echo
		echo "State: open. From tools/daily.sh, $day, main $tip. Logs: $logs."
		echo
		[ "$count" = 0 ] || printf '%s\n' "$fresh" | sed 's/	/: /; s/^/- /' | head -15
		[ "$count" -le 15 ] || echo "- and $((count - 15)) more, in $D/reds"
		[ -z "$silent" ] || echo "- no answer after two tries: $silent"
		echo
		echo "It ran: $moved. The run before: ${before:-none}."
		last=$(sed -nE 's/^neon ([0-9a-f]+).*/\1/p' <<< "$before")
		[ -z "$last" ] || { echo "Lands between:"; git -C "$REPO" log --format='- %h %s' "$last..$tip"; }
	} > "$W/.inbox/neon/$day-the-daily-gate-has-new-reds.md"
fi
mv "$D/reds.new" "$D/reds"
echo "$moved" > "$D/moved"
echo "$day" > "$D/day"
echo "$(wc -l < "$D/reds" | tr -d ' ') red, $count new, no answer: ${silent:-none}, $((($(date +%s) - began) / 60)) min" > "$D/verdict"
echo "neon-daily: main $tip, $(cat "$D/verdict")"
