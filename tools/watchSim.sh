#!/usr/bin/env bash
# Builds an app for the SwiftUI host and runs it on an Apple Watch simulator:
#   bash tools/watchSim.sh examples/watch/app.ms      saves out/watch/<name>.png
# `swift` after the app keeps the program of the last build and compiles the Swift files alone.
# WATCH_HOST is the ssh name of the Mac with the simulator, m1m when unset; the device "void-watch 46mm" is made on
# first use. msc has no watchOS target, so the program is built as iOS code against the watch's SDK.
set -eu
cd "$(dirname "$0")/.."
entry=${1:?an app} host=${WATCH_HOST:-m1m} device="void-watch 46mm"
name=$(basename "$entry" .ms) h=src/platform/swiftui target=arm64-apple-watchos11.0-simulator
b=out/watch/$name app=out/watch/$name/$name.app
mkdir -p "$app"
[ "${2:-}" = swift ] || msc build "$entry" --release --lto=off --os=ios --cpu=arm64 --app=staticlib -d:neonSwiftUI --cache-dir="$b/cache" "--cc=$(xcrun --find clang)" \
	"--passC=-target $target -isysroot \"$(xcrun -sdk watchsimulator --show-sdk-path)\"" --output="$b/program.a" > "$b/build.log" 2>&1 \
	|| { grep -A6 error "$b/build.log" | head -40; exit 1; }
xcrun -sdk watchsimulator swiftc -swift-version 5 -target $target -O -parse-as-library -import-objc-header $h/glue.h $h/neonHost.swift $h/app.swift \
	"$b/program.a" -framework CoreText -framework CoreLocation -framework Network -framework UserNotifications -framework WatchKit -framework AVFoundation -lc++ -o "$app/$name"
plutil -create xml1 "$app/Info.plist"
for pair in "CFBundleExecutable=$name" "CFBundleIdentifier=dev.neon.watch.$name" "CFBundleName=$name" CFBundlePackageType=APPL CFBundleShortVersionString=1.0 CFBundleVersion=1 MinimumOSVersion=11.0; do
	plutil -insert "${pair%%=*}" -string "${pair#*=}" "$app/Info.plist"
done
plutil -insert UIDeviceFamily -json '[4]' "$app/Info.plist"
plutil -insert WKApplication -bool true "$app/Info.plist"
plutil -insert WKWatchOnly -bool true "$app/Info.plist"
codesign --force --sign - "$app" 2> /dev/null
id=$(ssh "$host" xcrun simctl list devices | sed -n "s/^ *$device (\([0-9A-F-]*\)) .*/\1/p" | head -1)
[ -n "$id" ] || id=$(ssh "$host" "xcrun simctl create '$device' com.apple.CoreSimulator.SimDeviceType.Apple-Watch-Series-11-46mm")
ssh "$host" "mkdir -p neon-watch; xcrun simctl bootstatus $id -b > /dev/null"
rsync -a --delete "$app" "$host:neon-watch/"
ssh "$host" "cd neon-watch; xcrun simctl install $id $name.app; xcrun simctl launch --terminate-running-process --stderr=\$HOME/neon-watch/err.txt $id dev.neon.watch.$name > /dev/null; sleep 4
	xcrun simctl io $id screenshot --mask=ignored shot.png > /dev/null 2>&1; cat err.txt"
rsync "$host:neon-watch/shot.png" "out/watch/$name.png"
echo "out/watch/$name.png"
