#!/usr/bin/env bash
# Evaluator-route cost on Android: build bench/motion Release, install on $ANDROID_SERIAL, run it without touching the
# device, and measure each window it announces (Neon's evaluator, ObjectAnimator, View.animate(), at 1/100/500/1000 views).
# The device must be awake and unlocked; the app keeps the screen on while it runs and is uninstalled afterwards.
# BUILD_ONLY=1 stops after the build and prints its directory.
# Usage: bench/motion/android/run.sh <label>   (from the Neon checkout; ION defaults to ../ion)
set -eu
cd "$(dirname "$0")/../../.."
label=$1
: "${ANDROID_SERIAL:?set ANDROID_SERIAL to the device}"
ION=${ION:-$PWD/../ion}
export ANDROID_HOME=${ANDROID_HOME:-$HOME/Library/Android/sdk} JAVA_HOME=${JAVA_HOME:-$(/usr/libexec/java_home -v 17)}
r=/private/tmp/neon-bench-motion/$label-$(date +%H%M%S)
mkdir -p "$r/home"
step() { n=$1; shift; if ! "$@" > "$r/$n.log" 2>&1; then echo "FAIL $n: $r/$n.log"; tail -15 "$r/$n.log"; exit 1; fi; }
step install-ion env HOME="$r/home" msc install -g "@metascript/ion@file:$ION"
step generate env HOME="$r/home" "$r/home/.metascript/bin/ion" generate bench/motion/android/project.ms "$r/gradle"
step keystore keytool -genkeypair -keystore "$r/bench.jks" -storepass neonbench -keypass neonbench \
	-alias bench -keyalg RSA -keysize 2048 -validity 1 -dname CN=neon-bench
export ION_ANDROID_STORE_FILE="$r/bench.jks" ION_ANDROID_STORE_PASSWORD=neonbench ION_ANDROID_KEY_ALIAS=bench ION_ANDROID_KEY_PASSWORD=neonbench
step build sh -c "cd '$r/gradle' && ./gradlew assembleRelease --console=plain"
if [ -n "${BUILD_ONLY:-}" ]; then echo "built: $r"; exit 0; fi
pkg=dev.neon.NeonMotionBench
if [ "$(adb shell dumpsys power | grep -c 'mWakefulness=Awake')" != 1 ] || adb shell dumpsys window | grep -q 'isKeyguardShowing=true'; then
	echo "FAIL the device is asleep or locked; wake and unlock it first"
	exit 1
fi
adb uninstall "$pkg" > /dev/null 2>&1 || true
trap 'adb shell am force-stop "$pkg" > /dev/null 2>&1; adb uninstall "$pkg" > /dev/null 2>&1' EXIT INT TERM
step install adb install "$r/gradle/app/build/outputs/apk/release/app-release.apk"
python3 bench/motion/android/measure.py "$r" "$pkg"
echo "results: $r"
