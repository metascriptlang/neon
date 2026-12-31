#!/bin/sh
# Compiles the Swift files of this directory for the system an app is built for, and prints what its linker needs. library.ms
# runs it while msc compiles; Xcode's build phase sets the variables read here, and without them it is this Mac.
# An object is kept under the hash of what made it.
set -eu
cd "$(dirname "$0")"
sdk=${PLATFORM_NAME:-macosx} cpu=${ARCHS:-$(uname -m)}
case $sdk in
macosx) system=macosx${MACOSX_DEPLOYMENT_TARGET:-15.0} ;;
iphoneos) system=ios${IPHONEOS_DEPLOYMENT_TARGET:-18.0} ;;
iphonesimulator) system=ios${IPHONEOS_DEPLOYMENT_TARGET:-18.0}-simulator ;;
watchos) system=watchos${WATCHOS_DEPLOYMENT_TARGET:-11.0} ;;
watchsimulator) system=watchos${WATCHOS_DEPLOYMENT_TARGET:-11.0}-simulator ;;
*) echo "neon swiftui host: no such system: $sdk" >&2; exit 1 ;;
esac
unset SDKROOT TOOLCHAINS
root=$(xcrun -sdk "$sdk" --show-sdk-path) swift=$(xcrun -sdk "$sdk" --find swiftc)
key=$({ echo "$root" "$swift" "$cpu" "$system"; stat -f %m "$swift"; cat build.sh ./*.swift ./*.h ../apple/fontFace.h ../macos/view.h ../macos/input.h ../ios/component.h ../ios/input.h; } | shasum | cut -c1-20)
object=$HOME/.metascript/cache/neon-swiftui/$key.o
if [ ! -f "$object" ]; then
	mkdir -p "$(dirname "$object")"
	"$swift" -sdk "$root" -target "$cpu-apple-$system" -swift-version 5 -O -wmo -parse-as-library -module-name NeonSwiftUI \
		-import-objc-header glue.h -emit-object ./*.swift -o "$object.$$" >&2
	mv "$object.$$" "$object"
fi
# msc names an older macOS than SwiftUI's calls here need; the last of these wins.
minimum=
[ "$sdk" != macosx ] || minimum=" -Wl,-platform_version,macos,${system#macosx},$(xcrun -sdk "$sdk" --show-sdk-version)"
echo "'$object' -F'$root/System/Library/SubFrameworks' -L'$root/usr/lib/swift' -L'$(dirname "$swift")/../lib/swift/$sdk'$minimum"
