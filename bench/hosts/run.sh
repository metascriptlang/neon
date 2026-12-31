# [APP=cube] bash bench/hosts/run.sh build|run [uikit] [swiftui] [appkit] [swiftui-mac]
# The same app (phone.ms: a hundred rows) on the UIKit and the SwiftUI host, on an iPhone simulator of this Mac without its window; appkit
# and swiftui-mac are mac.ms in a window on this Mac, over the others and without the focus. A run
# takes 20 s a host and prints driver.m's lines. The device $SIM ("neon-hosts") is made on first use and stays.
# PHONE=<udid> takes an unlocked iPhone in place of the simulator, for the build and for the run.
set -eu
cd "$(dirname "$0")/../.."
what=$1 app=${APP:-phone}; shift
hosts=${*:-uikit swiftui}
phone=${PHONE:-} platform=iphonesimulator target=arm64-apple-ios18.0-simulator
[ -z "$phone" ] || platform=iphoneos target=arm64-apple-ios18.0
sdk=$(xcrun -sdk $platform --show-sdk-path)
# Signs $1 with the first profile of this Mac that takes any bundle identifier and knows the phone.
signed() {
	local app=$1 list=$1.plist rights=$1.rights file
	for file in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.mobileprovision; do
		security cms -D -i "$file" > "$list" 2> /dev/null
		case $(plutil -extract Entitlements.application-identifier raw "$list") in *'.*') ;; *) continue ;; esac
		grep -q "$phone" "$list" || continue
		cp "$file" "$app/embedded.mobileprovision"
		plutil -extract Entitlements xml1 -o "$rights" "$list"
		plutil -replace application-identifier -string "$(plutil -extract TeamIdentifier.0 raw "$list").$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" "$rights"
		codesign --force --entitlements "$rights" --sign "$(plutil -extract DeveloperCertificates.0 raw "$list" | base64 -d | shasum | cut -c1-40 | tr a-f A-F)" "$app"
		return
	done
	echo "no profile of this Mac signs any app for $phone" >&2
	return 1
}
one() {
	local host=$1 b=out/hosts/$app-$1 flags=
	mkdir -p "$b/Hosts.app"
	if [ "$host" = appkit ] || [ "$host" = swiftui-mac ]; then
		[ "$host" = appkit ] || flags=-d:neonSwiftUI
		MAC_ONLY=1 msc build bench/hosts/mac.ms --release --lto=off $flags --cache-dir="$b/cache" --output="$b/hosts" > "$b/build.log" 2>&1 || { grep -A6 "error" "$b/build.log" | head -40; return 1; }
		echo "$host built"
		return
	fi
	[ "$host" = uikit ] || flags=-d:neonSwiftUI
	xcrun -sdk $platform clang -target $target -c tools/simulatorMain.c -o "$b/main.o"
	PLATFORM_NAME=$platform msc build bench/hosts/$app.ms --release --lto=off --os=ios --cpu=arm64 $flags --cache-dir="$b/cache" "--cc=$(xcrun --find clang)" \
		"--passC=-target $target -isysroot \"$sdk\"" "--link=$b/main.o" --output="$b/Hosts.app/Hosts" > "$b/build.log" 2>&1 || { grep -A6 "error" "$b/build.log" | head -40; return 1; }
	plutil -create xml1 "$b/Hosts.app/Info.plist"
	for pair in CFBundleExecutable=Hosts CFBundleIdentifier=dev.neon.hosts.$host CFBundleName=$host CFBundlePackageType=APPL CFBundleShortVersionString=1.0 CFBundleVersion=1 MinimumOSVersion=18.0; do
		plutil -insert "${pair%%=*}" -string "${pair#*=}" "$b/Hosts.app/Info.plist"
	done
	plutil -insert UILaunchScreen -dictionary "$b/Hosts.app/Info.plist"
	plutil -insert CADisableMinimumFrameDurationOnPhone -bool true "$b/Hosts.app/Info.plist"
	if [ -n "$phone" ]; then signed "$b/Hosts.app"; else codesign --force --sign - "$b/Hosts.app" 2> /dev/null; fi
	echo "$host built"
}
if [ "$what" = build ]; then
	pids=; for host in $hosts; do one "$host" & pids="$pids $!"; done
	for p in $pids; do wait "$p" || exit 1; done
	exit
fi
[ -n "$phone" ] || case $hosts in *uikit* | *swiftui | *"swiftui "*)
	name=${SIM:-neon-hosts}
	id=$(xcrun simctl list devices | sed -n 's/^ *'"$name"' (\([0-9A-F-]*\)) .*/\1/p' | head -1)
	[ -n "$id" ] || id=$(xcrun simctl create "$name" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
	xcrun simctl bootstatus "$id" -b > /dev/null
esac
for host in $hosts; do
	log=$PWD/out/hosts/$app-$host/run.log; rm -f "$log"
	if [ -x "out/hosts/$app-$host/hosts" ]; then
		"out/hosts/$app-$host/hosts" 2> "$log" & pid=$!
		for _ in $(seq 1 30); do grep -q '^end' "$log" 2> /dev/null && break; sleep 1; done
		kill $pid
		echo "## $host"; grep -v '^end' "$log" | cut -c1-190
		continue
	fi
	if [ -n "$phone" ]; then
		xcrun devicectl device install app --device "$phone" "out/hosts/$app-$host/Hosts.app" > "$log.install" 2>&1 || { cat "$log.install"; exit 1; }
		xcrun devicectl device process launch --console --terminate-existing --device "$phone" "dev.neon.hosts.$host" > "$log" 2>&1 & pid=$!
		for _ in $(seq 1 40); do grep -q '^end' "$log" 2> /dev/null && break; sleep 1; done
		kill $pid 2> /dev/null || true
		echo "## $host"; grep -v '^end' "$log" | cut -c1-230
		continue
	fi
	xcrun simctl install "$id" "out/hosts/$app-$host/Hosts.app"
	xcrun simctl launch --terminate-running-process --stderr="$log" "$id" "dev.neon.hosts.$host" > /dev/null
	sleep 5; xcrun simctl io "$id" screenshot "out/hosts/$app-$host/start.png" > /dev/null 2>&1
	for _ in $(seq 1 25); do grep -q '^end' "$log" 2> /dev/null && break; sleep 1; done
	echo "## $host"; grep -v '^end' "$log" | cut -c1-190
	xcrun simctl terminate "$id" "dev.neon.hosts.$host" 2> /dev/null || true
done
uptime | sed 's/.*load/load/'
