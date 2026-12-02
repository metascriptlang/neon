#!/bin/sh
# Pulse's conformance suite on Neon's Android host: generates examples/layerMotion/androidConformance with
# Ion, builds Debug, installs it on the emulator or physical device named by ANDROID_SERIAL and reads the
# adapter's table from logcat tag NeonConformance. The app needs no touch and is uninstalled on exit.
# Android installs no layer engine, so every track runs on the evaluator and each value is read back from
# the real android.view.View. Exits with the app's failure count. Logs stay in the printed results directory.
set -eu
cd "$(dirname "$0")/../.."
neon=$PWD
ION=${ION:-$neon/../ion}
PACKAGE=dev.neon.NeonAndroidConformance
if [ -z "${ANDROID_SERIAL:-}" ]; then
	echo "FAIL: android conformance needs ANDROID_SERIAL=<emulator-port or device serial>" >&2
	exit 1
fi
case "$ANDROID_SERIAL" in
emulator-*) kind=emulator ;;
*) kind=device ;;
esac
results=$(mktemp -d /private/tmp/neon-android-conformance.XXXXXX)
echo "== android conformance results=$results serial=$ANDROID_SERIAL ($kind)"

step() {
	name=$1
	shift
	if ! "$@" > "$results/$name.log" 2>&1; then
		echo "FAIL: android conformance $name; log $results/$name.log" >&2
		tail -20 "$results/$name.log" >&2
		exit 1
	fi
}

mkdir -p "$results/home"
step install-ion env HOME="$results/home" msc install -g "@metascript/ion@file:$ION"
ion() { HOME="$results/home" "$results/home/.metascript/bin/ion" "$@"; }

step generate ion generate examples/layerMotion/androidConformance/project.ms "$results/gradle"
step build sh -c "cd '$results/gradle' && ./gradlew assembleDebug --console=plain"
step boot sh -c 'until [ "$(adb shell getprop sys.boot_completed | tr -d "\r")" = 1 ]; do sleep 2; done'
adb uninstall "$PACKAGE" > /dev/null 2>&1 || true
trap 'adb uninstall "$PACKAGE" > /dev/null 2>&1' EXIT INT TERM
step install adb install "$results/gradle/app/build/outputs/apk/debug/app-debug.apk"
step logcat-clear adb logcat -c
step launch adb shell am start -W -n "$PACKAGE/dev.metascript.app.MainActivity"

waited=0
until adb logcat -d -s NeonConformance:I | grep -q "NEON_CONFORMANCE failures="; do
	if [ "$waited" -ge 120 ]; then
		adb logcat -d > "$results/logcat.log" 2>&1 || true
		echo "FAIL: android conformance printed no result in 120 s; log $results/logcat.log" >&2
		exit 1
	fi
	sleep 2
	waited=$((waited + 2))
done
adb logcat -d -s NeonConformance:I > "$results/conformance.log" 2>&1
adb logcat -d > "$results/logcat.log" 2>&1 || true
cat "$results/conformance.log"
count=$(sed -n 's/.*NEON_CONFORMANCE failures=\(-*[0-9]*\).*/\1/p' "$results/conformance.log" | tail -1)
if [ "$count" != 0 ]; then
	echo "FAIL: android conformance failures=$count; log $results/logcat.log" >&2
	exit "$(( count > 0 && count < 126 ? count : 1 ))"
fi
echo "PASS: android conformance on the evaluator, read from real views, $ANDROID_SERIAL ($kind)"
