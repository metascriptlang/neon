#!/bin/sh
# One layer-motion app on real Core Animation on iOS: Conformance (Pulse's table), Release (release.ms: the wall and
# the stepped clock, wall behind, clock earlier, a detached view) or Motion (check.ms: a handed track keeps moving
# while the main thread is blocked 300 ms). Generates examples/layerMotion/ios<App> with Ion, then runs it on a
# throwaway iPhone 17 Pro simulator, or, with IOS_DEVICE=<udid> (and DEVELOPMENT_TEAM, default the one tests/ios/iphone.sh
# uses), signed on that unlocked phone through devicectl, uninstalling the app afterwards. The app exits with its failure
# count; the summary line is read from its console. Usage: [MAC_ONLY=1] examples/layerMotion/iosApp.sh Conformance|Release|Motion
set -eu
cd "$(dirname "$0")/../.."
neon=$PWD
App=${1:?usage: iosApp.sh Conformance|Release|Motion}
ION=${ION:-$neon/../ion}
results=$(mktemp -d /private/tmp/neon-ios-$App.XXXXXX)
echo "== ios $App results=$results"

step() {
	name=$1
	shift
	if ! "$@" > "$results/$name.log" 2>&1; then
		echo "FAIL: ios $App $name; log $results/$name.log" >&2
		tail -20 "$results/$name.log" >&2
		exit 1
	fi
}

mkdir -p "$results/home"
step install-ion env HOME="$results/home" msc install -g "@metascript/ion@file:$ION"
ion() { HOME="$results/home" "$results/home/.metascript/bin/ion" "$@"; }
target=NeonLayer$App
step generate ion generate examples/layerMotion/ios$App/project.ms "$results/xcode"

if [ -n "${IOS_DEVICE:-}" ]; then
	step build xcodebuild -project "$results/xcode/$target.xcodeproj" -target "$target" -configuration Debug -sdk iphoneos -jobs 1 \
		ARCHS=arm64 ONLY_ACTIVE_ARCH=YES SYMROOT="$results/products" OBJROOT="$results/objects" CODE_SIGNING_ALLOWED=YES \
		CODE_SIGN_STYLE=Automatic "DEVELOPMENT_TEAM=${DEVELOPMENT_TEAM:-4R7EAZY462}" "CODE_SIGN_IDENTITY=Apple Development" build
	app="$results/products/Debug-iphoneos/$target.app"
	bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")
	trap 'xcrun devicectl device uninstall app --device "$IOS_DEVICE" "$bundle" >/dev/null 2>&1' EXIT INT TERM
	xcrun devicectl device uninstall app --device "$IOS_DEVICE" "$bundle" > "$results/uninstall.log" 2>&1 || true
	step install xcrun devicectl device install app --device "$IOS_DEVICE" "$app"
	xcrun devicectl device process launch --device "$IOS_DEVICE" --console --terminate-existing "$bundle" > "$results/console.log" 2>&1 || true
else
	step build xcodebuild -project "$results/xcode/$target.xcodeproj" -target "$target" -configuration Debug -sdk iphonesimulator -jobs 1 \
		ARCHS=arm64 ONLY_ACTIVE_ARCH=YES SYMROOT="$results/products" OBJROOT="$results/objects" \
		CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- build
	app="$results/products/Debug-iphonesimulator/$target.app"
	bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")
	runtime=$(xcrun simctl list runtimes available | sed -n 's/^iOS .* - \(com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9-]*\)$/\1/p' | tail -1)
	if [ -z "$runtime" ]; then
		echo "FAIL: ios $App needs an installed iOS simulator runtime" >&2
		exit 1
	fi
	device=$(xcrun simctl create "Neon iOS $App" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro "$runtime")
	trap 'xcrun simctl shutdown "$device" >/dev/null 2>&1; xcrun simctl delete "$device" >/dev/null 2>&1' EXIT INT TERM
	step boot xcrun simctl bootstatus "$device" -b
	step install xcrun simctl install "$device" "$app"
	xcrun simctl launch --console-pty --terminate-running-process "$device" "$bundle" > "$results/console.log" 2>&1 || true
fi

grep -E "^FAIL|^checks|^failures|conformance:|mid-clip|released at|blocked|presented" "$results/console.log" || true
if ! grep -qE "^checks |^failures |conformance:" "$results/console.log"; then
	echo "FAIL: ios $App printed no summary line; log $results/console.log" >&2
	exit 1
fi
if grep -qE "^FAIL|failures [1-9]" "$results/console.log"; then
	echo "FAIL: ios $App; log $results/console.log" >&2
	exit 1
fi
echo "PASS: ios $App on real Core Animation"
