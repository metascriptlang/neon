#!/usr/bin/env bash
# A URL that opens a running Void canvas app reaches Linking's url listeners, on a simulator made for the run. The app
# opens its own URL, because iOS asks before another program may (simctl openurl waits on that prompt), so a launch
# by URL is not driven here: bash tests/ios/canvasUrls.sh
set -eu
cd "$(dirname "$0")/../.."
id=dev.neon.canvasurls
app=out/ios/canvasUrls.app
rm -rf "$app"
mkdir -p "$app"
sdk=$(xcrun -sdk iphonesimulator --show-sdk-path)
clang=$(xcrun --find clang)
target=arm64-apple-ios16.0-simulator
msc build tests/ios/canvasUrls/app.ms --os=ios --cpu=arm64 --cc="$clang" \
	"--passC=-target $target -isysroot \"$sdk\"" "--passL=-target $target -isysroot \"$sdk\"" \
	--output="$app/canvasUrls" > out/ios/canvasUrls.build.log 2>&1 \
	|| { echo "FAIL tests/ios/canvasUrls/app.ms does not build: see out/ios/canvasUrls.build.log"; exit 1; }
mkdir -p "$app/assets"
cp tests/ios/voidArea/assets/font.ttf "$app/assets/"
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleExecutable</key><string>canvasUrls</string>
<key>CFBundleName</key><string>canvasUrls</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>MinimumOSVersion</key><string>16.0</string>
<key>UILaunchScreen</key><dict/>
<key>LSApplicationQueriesSchemes</key><array><string>neoncanvas</string></array>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>$id</string>
<key>CFBundleURLSchemes</key><array><string>neoncanvas</string></array>
</dict></array>
</dict></plist>
PLIST
codesign -s - -f "$app" 2> /dev/null

type=$(xcrun simctl list devicetypes | sed -n 's/^iPhone.*(\(com.apple[^)]*\))$/\1/p' | head -1)
sim=$(xcrun simctl create neon-canvas-urls "$type")
trap 'kill %1 2> /dev/null || true; xcrun simctl shutdown "$sim" > /dev/null 2>&1 || true; xcrun simctl delete "$sim"' EXIT
xcrun simctl bootstatus "$sim" -b > /dev/null
xcrun simctl install "$sim" "$app"
log="$(xcrun simctl get_app_container "$sim" "$id" data)/Documents/urls.log"
wait_for() {
	for _ in $(seq 1 20); do
		grep -qxF "$1" "$log" 2> /dev/null && return 0
		sleep 1
	done
	echo "FAIL the app never noted '$1'; it noted:"; cat "$log" 2> /dev/null || true
	echo "its console:"; tail -20 out/ios/canvasUrls.console 2> /dev/null || true
	exit 1
}

xcrun simctl launch --console-pty "$sim" "$id" > out/ios/canvasUrls.console 2>&1 &
wait_for "url neoncanvas://running/1"
grep -qxF "initial " "$log" || { echo "FAIL a plain launch has an initial URL:"; cat "$log"; exit 1; }
echo "PASS a running Void canvas app hears a URL that opens it, and a plain launch has no initial URL"
