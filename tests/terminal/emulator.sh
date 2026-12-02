#!/usr/bin/env bash
set -uo pipefail
app=$1
sock=neon-terminal-$$
t() { tmux -L "$sock" "$@" 2>/dev/null; }
cleanup() { t kill-server 2>/dev/null || true; }
trap cleanup EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "PASS $1: $2"; else echo "FAIL $1: got '$2', wanted '$3'"; fail=1; fi; }
wait_for() {
	local want=$1 tries=0
	until t capture-pane -p -t run | grep -q "$want"; do
		sleep 0.1; tries=$((tries + 1))
		if [ $tries -gt 100 ]; then echo "FAIL timed out waiting for: $want"; fail=1; return 1; fi
	done
}
rule_width() { t capture-pane -p -t run | sed -n 2p | tr -d '\n' | wc -m | tr -d ' '; }
t new-session -d -s run -x 80 -y 24 "trap '' INT; $app hold; echo APP_EXIT=\$?; sleep 30"
wait_for "meter 100"
sleep 0.5
check "the emulator shows the app on its alternate screen" "$(t display -p -t run '#{alternate_on}')" 1
check "the emulator hides the cursor" "$(t display -p -t run '#{cursor_flag}')" 0
check "the emulator shows the meter on the first row" "$(t capture-pane -p -t run | sed -n 1p | grep -c '^meter 100 @[0-9]*$')" 1
check "the rule fills the 80 columns" "$(rule_width)" 80
t resize-window -t run -x 100 -y 30
until [ "$(rule_width)" = 100 ]; do sleep 0.1; tries=$((${tries:-0} + 1)); [ ${tries:-0} -gt 100 ] && break; done
check "the rule fills the 100 columns after a resize" "$(rule_width)" 100
check "the meter survives the resize" "$(t capture-pane -p -t run | sed -n 1p | grep -c '^meter 100 @[0-9]*$')" 1
t send-keys -t run C-c
wait_for "APP_EXIT"
check "a ctrl-c ends the app as a SIGINT" "$(t capture-pane -p -t run | grep -o 'APP_EXIT=[0-9]*')" "APP_EXIT=130"
check "the emulator is back on the main screen" "$(t display -p -t run '#{alternate_on}')" 0
check "the emulator shows the cursor again" "$(t display -p -t run '#{cursor_flag}')" 1
check "no meter is left on the main screen" "$(t capture-pane -p -t run | grep -c 'meter')" 0
exit $fail
