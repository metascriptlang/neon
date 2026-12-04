#!/usr/bin/env bash
# Where the evaluator route spends the UI thread: builds bench/motion/android/profile.ms Release with its symbols kept and
# the app profileable, runs simpleperf on the device while Neon animates 100, 500 and 1000 views, and prints each
# run's hottest symbols. The generated project is patched here; the Ion generator is untouched.
# Usage: bench/motion/android/profile.sh <label>   (from the Neon checkout; ANDROID_SERIAL names the device)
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
step generate env HOME="$r/home" "$r/home/.metascript/bin/ion" generate bench/motion/android/profileProject.ms "$r/gradle"
sed -i.bak "s/command += \['--release', '--strip'\]/command += ['--release']/; s/'--passL=-landroid'\]/'--passL=-landroid', '--passL=-Wl,--build-id=sha1']/" "$r/gradle/app/build.gradle"
python3 - "$r/gradle/app/src/main/AndroidManifest.xml" <<'PY'
import sys
p = sys.argv[1]
t = open(p).read()
open(p, "w").write(t.replace("</application>", '\t<profileable android:shell="true" />\n\t</application>'))
PY
step keystore keytool -genkeypair -keystore "$r/bench.jks" -storepass neonbench -keypass neonbench \
	-alias bench -keyalg RSA -keysize 2048 -validity 1 -dname CN=neon-bench
export ION_ANDROID_STORE_FILE="$r/bench.jks" ION_ANDROID_STORE_PASSWORD=neonbench ION_ANDROID_KEY_ALIAS=bench ION_ANDROID_KEY_PASSWORD=neonbench
step build sh -c "cd '$r/gradle' && ./gradlew assembleRelease --console=plain"
lib=$(find "$r/gradle/app/build/generated/jniLibs" -name libmetascript.so | head -1)
pkg=dev.neon.NeonMotionProfile
adb uninstall "$pkg" > /dev/null 2>&1 || true
trap 'adb shell am force-stop "$pkg" > /dev/null 2>&1; adb uninstall "$pkg" > /dev/null 2>&1; adb shell rm -f /data/local/tmp/neon-perf.data' EXIT INT TERM
step install adb install "$r/gradle/app/build/outputs/apk/release/app-release.apk"
if [ "$(adb shell dumpsys power | grep -c 'mWakefulness=Awake')" != 1 ] || adb shell dumpsys window | grep -q 'isKeyguardShowing=true'; then
	echo "FAIL the device is asleep or locked"; exit 1
fi
adb logcat -c
adb logcat -b main,crash,events -s NeonBench:I AndroidRuntime:E libc:F DEBUG:I am_proc_died am_kill am_crash > "$r/logcat.txt" &
logger=$!
trap 'kill $logger 2> /dev/null; adb shell am force-stop "$pkg" > /dev/null 2>&1; adb uninstall "$pkg" > /dev/null 2>&1; adb shell rm -f /data/local/tmp/neon-perf.data' EXIT INT TERM
adb shell am start -W -n "$pkg/dev.metascript.app.MainActivity" > /dev/null
simpleperf=$(ls "$ANDROID_HOME"/ndk/*/simpleperf/bin/darwin/x86_64/simpleperf | tail -1)
for n in 100 500 1000; do
	until grep -q "PROFILE neon $n\$" "$r/logcat.txt"; do sleep 0.3; done
	sleep 3
	adb shell simpleperf record --app "$pkg" -f 2000 --duration 8 -e cpu-clock --call-graph fp -o /data/local/tmp/neon-perf.data > "$r/record-$n.log" 2>&1
	adb pull /data/local/tmp/neon-perf.data "$r/perf-$n.data" > /dev/null
done
until grep -q "PROFILE done" "$r/logcat.txt"; do sleep 0.5; done
for n in 100 500 1000; do
	"$simpleperf" report -i "$r/perf-$n.data" --symdir "$(dirname "$lib")" --sort comm,dso,symbol --percent-limit 0.5 -n > "$r/report-$n.txt" 2>&1 || true
	echo "== $n views: $r/report-$n.txt"
done
echo "results: $r"
