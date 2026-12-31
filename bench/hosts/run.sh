# [APP=cube] bash bench/hosts/run.sh build|run [uikit] [swiftui]
# The same app (rows.ms: a hundred rows) on the UIKit and the SwiftUI host, on an iPhone simulator of this Mac without its window. A run
# takes 20 s a host and prints driver.m's lines. The device "neon-hosts" is made on first use and stays.
set -eu
cd "$(dirname "$0")/../.."
what=$1 app=${APP:-rows}; shift
hosts=${*:-uikit swiftui}
target=arm64-apple-ios18.0-simulator sdk=$(xcrun -sdk iphonesimulator --show-sdk-path)
one() {
	local host=$1 b=out/hosts/$app-$1 flags=
	mkdir -p "$b/Hosts.app"
	[ "$host" = uikit ] || flags=-d:neonSwiftUI
	xcrun -sdk iphonesimulator clang -target $target -c tools/simulatorMain.c -o "$b/main.o"
	PLATFORM_NAME=iphonesimulator msc build bench/hosts/$app.ms --release --lto=off --os=ios --cpu=arm64 $flags --cache-dir="$b/cache" "--cc=$(xcrun --find clang)" \
		"--passC=-target $target -isysroot \"$sdk\"" "--link=$b/main.o" --output="$b/Hosts.app/Hosts" > "$b/build.log" 2>&1 || { grep -A6 "error" "$b/build.log" | head -40; return 1; }
	plutil -create xml1 "$b/Hosts.app/Info.plist"
	for pair in CFBundleExecutable=Hosts CFBundleIdentifier=dev.neon.hosts.$host CFBundleName=$host CFBundlePackageType=APPL CFBundleShortVersionString=1.0 CFBundleVersion=1 MinimumOSVersion=18.0; do
		plutil -insert "${pair%%=*}" -string "${pair#*=}" "$b/Hosts.app/Info.plist"
	done
	plutil -insert UILaunchScreen -dictionary "$b/Hosts.app/Info.plist"
	plutil -insert CADisableMinimumFrameDurationOnPhone -bool true "$b/Hosts.app/Info.plist"
	codesign --force --sign - "$b/Hosts.app" 2> /dev/null
	echo "$host built"
}
if [ "$what" = build ]; then
	pids=; for host in $hosts; do one "$host" & pids="$pids $!"; done
	for p in $pids; do wait "$p" || exit 1; done
	exit
fi
id=$(xcrun simctl list devices | sed -n 's/^ *neon-hosts (\([0-9A-F-]*\)) .*/\1/p' | head -1)
[ -n "$id" ] || id=$(xcrun simctl create neon-hosts com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
xcrun simctl bootstatus "$id" -b > /dev/null
for host in $hosts; do
	xcrun simctl install "$id" "out/hosts/$app-$host/Hosts.app"
	log=$PWD/out/hosts/$app-$host/run.log; rm -f "$log"
	xcrun simctl launch --terminate-running-process --stderr="$log" "$id" "dev.neon.hosts.$host" > /dev/null
	sleep 5; xcrun simctl io "$id" screenshot "out/hosts/$app-$host/start.png" > /dev/null 2>&1
	for _ in $(seq 1 25); do grep -q '^end' "$log" 2> /dev/null && break; sleep 1; done
	echo "## $host"; grep -v '^end' "$log" | cut -c1-190
	xcrun simctl terminate "$id" "dev.neon.hosts.$host" 2> /dev/null || true
done
uptime | sed 's/.*load/load/'
