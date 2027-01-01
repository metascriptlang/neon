#!/bin/sh
# One test class of tests/ios/counterUITests.swift on the app it drives, so that a run stays under two minutes:
#   HOST=swiftui tests/ios/class.sh WidgetsUITests [results dir]
# SIM names a booted simulator to use,
# else one is made for the run and deleted.
set -eu
export TEST_RUNNER_HOST=${HOST:-uikit} # xcodebuild hands it to the tests as HOST
cd "$(dirname "$0")/../.."
class=$1 r=${2:-$(mktemp -d /private/tmp/neon-class.XXXXXX)}
case $class in
CounterUITests) example=ios/project.ms ;;
FlatListUITests | ListUITests | ScrollMatrixUITests | CatalogUITests | SettingsUITests | ApisUITests | GalleryUITests | MotionUITests | FlutterListsUITests | \
	ControlsUITests | NavigationUITests | WidgetsUITests | MediaUITests | SvgUITests | InputAccessoryUITests | DeviceUITests | CaptureUITests)
	example=$(echo "${class%UITests}" | tr '[:upper:]' '[:lower:]' | sed 's/inputaccessory/inputAccessory/')/ios/project.ms ;;
*) echo "class.sh: no example is named for $class" >&2; exit 1 ;;
esac
mkdir -p "$r"
echo "results=$r"
sh tests/ios/generate.sh "examples/$example" "$r/xcode" > "$r/generate.log" 2>&1 || { echo FAIL generate; tail -20 "$r/generate.log"; exit 1; }
name=$(basename "$r"/xcode/*.xcodeproj .xcodeproj)
xcodebuild -project "$r/xcode/$name.xcodeproj" -target "$name" -configuration Debug -sdk iphonesimulator ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
	SYMROOT="$r/products" OBJROOT="$r/objects" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- \
	"INFOPLIST_KEY_NSLocationWhenInUseUsageDescription=Neon reads your position for the device demo." \
	"INFOPLIST_KEY_NSCameraUsageDescription=Neon shows the camera in the capture demo." \
	"INFOPLIST_KEY_NSMicrophoneUsageDescription=Neon records audio in the capture demo." build > "$r/build.log" 2>&1 || { echo FAIL build; grep error "$r/build.log" | head -30; exit 1; }
device=${SIM:-}
if [ -z "$device" ]; then
	device=$(xcrun simctl create "Neon $class" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
	trap 'xcrun simctl shutdown "$device" > /dev/null 2>&1; xcrun simctl delete "$device" > /dev/null 2>&1' EXIT
fi
xcrun simctl bootstatus "$device" -b > "$r/boot.log" 2>&1
xcrun simctl location "$device" set 10.7769,106.7009
xcrun simctl uninstall "$device" "dev.neon.$name" # with the permissions it was given
xcrun simctl install "$device" "$r/products/Debug-iphonesimulator/$name.app"
status=0
rm -rf "$r/result.xcresult"
xcodebuild test -project tests/ios/counter.xcodeproj -scheme CounterUITests "-only-testing:CounterUITests/$class" -destination "id=$device" \
	-derivedDataPath "${DERIVED:-$r/derived}" -resultBundlePath "$r/result.xcresult" > "$r/test.log" 2>&1 || status=$?
rm -rf "$r/shots"
xcrun xcresulttool export attachments --path "$r/result.xcresult" --output-path "$r/shots" > /dev/null 2>&1 || true
grep -aE "NEON_IOS|error:|Test Case .*(passed|failed)" "$r/test.log" | cut -c1-400 | head -40
echo "exit=$status"
exit $status
