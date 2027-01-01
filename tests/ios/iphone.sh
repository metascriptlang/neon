#!/bin/bash
# The iPhone lane: each class:example pair is generated with Ion, built signed for iphoneos, $JOBS at a time, and then
# its XCUITest class of tests/ios/counterUITests.swift runs on the phone (unlocked, Developer Mode on), one after
# another. Without arguments it runs every class. Each app is uninstalled first, so a run starts from clean app data.
#   IOS_DEVICE=<udid> [HOST=swiftui] [ION_HOME=<home of an installed ion>] [DEVELOPMENT_TEAM=<team>] tests/ios/iphone.sh [class:example ...]
set -u
export TEST_RUNNER_HOST=${HOST:-uikit} # xcodebuild hands it to the tests as HOST
cd "$(dirname "$0")/../.."
: "${IOS_DEVICE:?set IOS_DEVICE to the UDID of the phone (xcrun xctrace list devices)}"
r=$(mktemp -d /private/tmp/neon-iphone.XXXXXX); echo "results=$r"
sign=(CODE_SIGNING_ALLOWED=YES CODE_SIGN_STYLE=Automatic "DEVELOPMENT_TEAM=${DEVELOPMENT_TEAM:-4R7EAZY462}" "CODE_SIGN_IDENTITY=Apple Development")
plist=("INFOPLIST_KEY_NSLocationWhenInUseUsageDescription=Neon reads your position for the device demo."
	"INFOPLIST_KEY_NSCameraUsageDescription=Neon uses the camera in the demo."
	"INFOPLIST_KEY_NSMicrophoneUsageDescription=Neon uses the microphone in the demo."
	"INFOPLIST_KEY_NSPhotoLibraryUsageDescription=Neon picks a photo in the demo.")
lanes=${*:-"CounterUITests:ios ListUITests:list FlatListUITests:flatlist ScrollMatrixUITests:scrollmatrix CatalogUITests:catalog SettingsUITests:settings ApisUITests:apis GalleryUITests:gallery MotionUITests:motion FlutterListsUITests:flutterlists ControlsUITests:controls NavigationUITests:navigation WidgetsUITests:widgets DeviceUITests:device MediaUITests:media SvgUITests:svg CaptureUITests:capture RootTouchUITests:rootTouch InputAccessoryUITests:inputAccessory"}
export ION_HOME=${ION_HOME:-$r/ion-home}
[ -x "$ION_HOME/.metascript/bin/ion" ] || { mkdir -p "$ION_HOME"; HOME=$ION_HOME msc install -g "@metascript/ion@file:${ION:-$PWD/../ion}" > "$r/ion.log" 2>&1; } || { echo "FAIL ion"; tail -20 "$r/ion.log"; exit 1; }
built() {
	local ex=$1 d=$r/$1 manifest proj app urls
	manifest=examples/$ex/ios/project.ms; [ -f "$manifest" ] || manifest=examples/$ex/project.ms
	bash tests/ios/generate.sh "$manifest" "$d" > "$r/$ex.generate.log" 2>&1 || { echo "$ex FAIL generate"; return 1; }
	proj=$(ls -d "$d"/*.xcodeproj | head -1); app=$(basename "$proj" .xcodeproj)
	urls=(); [ "$ex" = navigation ] && urls=("INFOPLIST_FILE=$PWD/tests/ios/navigationUrl.plist")
	xcodebuild -project "$proj" -target "$app" -configuration Debug -sdk iphoneos -jobs 2 ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
		SYMROOT="$r/products" OBJROOT="$r/objects-$ex" "${sign[@]}" "${plist[@]}" ${urls[@]+"${urls[@]}"} build > "$r/$ex.build.log" 2>&1 || { echo "$ex FAIL build"; grep -E "error" "$r/$ex.build.log" | head -5; return 1; }
	echo "$app" > "$r/$ex.app"
}
status=0
for lane in $lanes; do
	while [ "$(jobs -rp | wc -l)" -ge "${JOBS:-3}" ]; do sleep 1; done
	built "${lane#*:}" &
done
wait
for lane in $lanes; do
	cls=${lane%%:*}; ex=${lane#*:}
	app=$(cat "$r/$ex.app" 2> /dev/null) || { status=1; continue; }
	bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$r/products/Debug-iphoneos/$app.app/Info.plist")
	xcrun devicectl device uninstall app --device "$IOS_DEVICE" "$bundle" > "$r/$ex.uninstall.log" 2>&1
	xcrun devicectl device install app --device "$IOS_DEVICE" "$r/products/Debug-iphoneos/$app.app" > "$r/$ex.install.log" 2>&1 || { echo "$cls FAIL install"; tail -5 "$r/$ex.install.log"; status=1; continue; }
	xcodebuild test -project tests/ios/counter.xcodeproj -scheme CounterUITests -only-testing:CounterUITests/$cls \
		-destination "id=$IOS_DEVICE" -derivedDataPath "$r/derived" -resultBundlePath "$r/$cls.xcresult" "${sign[@]}" > "$r/$cls.test.log" 2>&1
	st=$?
	echo "$cls exit=$st $(grep -E "Executed [0-9]+ test" "$r/$cls.test.log" | tail -1)"
	if [ $st -ne 0 ]; then status=1; grep -E "error:" "$r/$cls.test.log" | head -4 | cut -c1-400; fi
done
exit $status
