#!/bin/sh
# Programs, not test blocks: every file here is built and RUN the way a user's app
# is, then its stdout is compared. A test block declares its signals inside itself,
# so nothing else in the suite covers module-level state.
MSC=${MSC:-msc}
cd "$(dirname "$0")/../.."
fail=0
golden='<app><div>count=0</div></app>
<app><div>count=1</div></app>'

expect_output() {
	for target in "" "--target=js"; do
		out=$(NO_COLOR=1 "$MSC" run $target "$1" 2>&1 | grep '^<app>')
		if [ "$out" = "$golden" ]; then
			echo "ok   ${target:-native} $1"
		else
			echo "FAIL ${target:-native} $1: got"
			echo "$out" | head -4
			fail=1
		fi
	done
}

# Red until the named issue is fixed. Flips the lane red the day it passes, so the
# case gets promoted to expect_output instead of quietly guarding nothing.
expect_known_red() {
	out=$(NO_COLOR=1 "$MSC" run "$1" 2>&1 | grep '^<app>')
	if [ "$out" = "$golden" ]; then
		echo "FAIL native $1: passes now — $2 is fixed, promote this to expect_output"
		fail=1
	else
		echo "red  native $1: known, $2"
	fi
	out=$(NO_COLOR=1 "$MSC" run --target=js "$1" 2>&1 | grep '^<app>')
	if [ "$out" = "$golden" ]; then
		echo "ok   js $1"
	else
		echo "FAIL js $1: got"
		echo "$out" | head -4
		fail=1
	fi
}

listWarnings='initialScrollIndex "15" is not valid (list has 10 items)
initialScrollIndex "-1" is not valid (list has 3 items)
FlatList: Both ListItemComponent and renderItem props are present. ListItemComponent will take precedence over renderItem.'

navWarnings='The action '"'"'NAVIGATE'"'"' with payload {"name":"Nowhere"} was not handled by any navigator.
Do you have a route named '"'"'Nowhere'"'"'?
The action '"'"'GO_BACK'"'"' was not handled by any navigator.
Is there any screen to go back to?
The action '"'"'OPEN_DRAWER'"'"' was not handled by any navigator.
Is your screen inside a Drawer navigator?'

expect_warnings() {
	for target in "" "--target=js"; do
		out=$(NO_COLOR=1 "$MSC" run $target "$1" 2>&1 >/dev/null | grep -E "$2")
		if [ "$out" = "$3" ]; then
			echo "ok   ${target:-native} $1"
		else
			echo "FAIL ${target:-native} $1: stderr warnings were"
			echo "$out" | head -4
			fail=1
		fi
	done
}

bundles=$(mktemp -d)
trap 'rm -rf "$bundles"' EXIT

expect_bundle() {
	bad=0
	NO_COLOR=1 "$MSC" build --target=js --output="$bundles/$1.js" "tests/apps/$1.ms" >/dev/null 2>&1
	for m in $2; do
		grep -q "^// --- Module: \(.*/\)\{0,1\}src/$m ---\$" "$bundles/$1.js" 2>/dev/null || { echo "FAIL bundle $1: missing $m"; bad=1; }
	done
	for m in $3; do
		grep -q "^// --- Module: \(.*/\)\{0,1\}src/$m ---\$" "$bundles/$1.js" 2>/dev/null && { echo "FAIL bundle $1: carries $m"; bad=1; }
	done
	[ $bad = 0 ] && echo "ok   bundle $1" || fail=1
}

expect_no_void() {
	found=$(grep -E '^// --- Module: (.*/void/src/|(.*/)?src/(platform/(void|sokol|raiser)/|render/(void|graphics)|components/(scene[23]d|areaPrimitives)))' "$bundles/$1.js" 2>/dev/null)
	if [ ! -s "$bundles/$1.js" ]; then echo "FAIL no-void $1: no bundle"; fail=1
	elif [ -n "$found" ]; then echo "FAIL no-void $1: carries $found"; fail=1
	else echo "ok   no-void $1"; fi
}

# Native counts the loaded segments: LINKEDIT shifts by a few bytes between identical builds.
expect_size() {
	if [ "$2" = js ]; then
		NO_COLOR=1 "$MSC" build --target=js --output="$bundles/$1.size.js" "tests/apps/$1.ms" >/dev/null 2>&1
		got=$(wc -c < "$bundles/$1.size.js" 2>/dev/null | tr -d ' ')
	else
		NO_COLOR=1 "$MSC" build --release --output="$bundles/$1.size" "tests/apps/$1.ms" >/dev/null 2>&1
		got=$(size -m "$bundles/$1.size" 2>/dev/null | awk '/^Segment __(TEXT|DATA_CONST|DATA):/ { n += $3 } END { print n + 0 }')
	fi
	if [ -z "$got" ] || [ "$got" = 0 ]; then
		echo "FAIL size $1 $2: did not build"
		fail=1
	elif [ "$got" -gt "$3" ]; then
		echo "FAIL size $1 $2: $got bytes, budget $3 (+$((got - $3))); raise the budget in the commit that grows it"
		fail=1
	elif [ $((got * 100)) -lt $(($3 * 98)) ]; then
		echo "ok   size $1 $2: $got bytes, $(($3 - got)) under budget $3; lower the budget"
	else
		echo "ok   size $1 $2: $got bytes"
	fi
}

mangled() {
	printf '%s' "$1" | perl -pe 's/([A-Z])/sprintf("U%X", ord($1))/ge; s#/#Z#g'
}

voidModules="platform/void/host platform/void/windowHost render/voidScope components/areaPrimitives void2d/node void2d/types host/gpu assets/image assets/imageFile"

expect_guest_free_of() {
	chunks="$bundles/$1.chunks"
	mkdir -p "$chunks"
	MSC_RAISER_CHUNKS_DUMP="$chunks" "$MSC" run --target=raiser --via-chunks "tests/apps/$1.ms" >/dev/null 2>&1
	carried=$(ls "$chunks" | grep -E "_($2)_src_" | head -5)
	if ! ls "$chunks" | grep -q platform_raiser_guest; then echo "FAIL guest $1: did not build"; fail=1
	elif [ -n "$carried" ]; then echo "FAIL guest $1: carries" $carried; fail=1
	else echo "ok   guest $1: $(cat "$chunks"/* | wc -c | tr -d ' ') bytes of bytecode"; fi
}

expect_native_modules() {
	NO_COLOR=1 "$MSC" build --release --output="$bundles/$1.syms" "tests/apps/$1.ms" >/dev/null 2>&1
	syms=$(nm --defined-only "$bundles/$1.syms" 2>/dev/null)
	bad=0
	[ -n "$syms" ] || { echo "FAIL modules $1: did not build"; fail=1; return; }
	for m in $2; do
		echo "$syms" | grep -q "[Z_]srcZ$(mangled "$m")O" || { echo "FAIL modules $1: missing $m"; bad=1; }
	done
	for m in $3; do
		echo "$syms" | grep -q "[Z_]srcZ$(mangled "$m")O" && { echo "FAIL modules $1: carries $m"; bad=1; }
	done
	[ $bad = 0 ] && echo "ok   modules $1" || fail=1
}

expect_macos_app() {
	NO_COLOR=1 "$MSC" build --release --output="$bundles/$1.app" "tests/apps/$1.ms" >/dev/null 2>&1
	syms=$(nm --defined-only "$bundles/$1.app" 2>/dev/null)
	bad=0
	[ -n "$syms" ] || { echo "FAIL macos $1: did not build"; fail=1; return; }
	for c in $2; do
		echo "$syms" | grep -q "_OBJC_CLASS_\\\$_$c\$" && { echo "FAIL macos $1: carries class $c"; bad=1; }
	done
	for f in $3; do
		echo "$syms" | grep -q " _$f\$" && { echo "FAIL macos $1: carries $f"; bad=1; }
	done
	for w in $4; do
		otool -L "$bundles/$1.app" | grep -q "/$w.framework/" && { echo "FAIL macos $1: links $w"; bad=1; }
	done
	[ $bad = 0 ] && echo "ok   macos $1" || fail=1
}

if [ "$1" != macos ]; then
expect_output tests/apps/localSignalApp.ms
expect_output tests/apps/moduleSignalApp.ms
expect_warnings tests/apps/listWarnApp.ms '^(initialScrollIndex|FlatList: Both)' "$listWarnings"
expect_warnings tests/apps/navWarnApp.ms '^(The action|Do you have|Is there|Is your screen)' "$navWarnings"
expect_bundle bundlePlainApp "platform/browser/dom" "void2d/types gpu/door render/spanHost platform/browser/pointerLock platform/browser/media motion/layoutAnimation platform/browser/layoutAnimation platform/browser/camera platform/browser/captureServices platform/browser/svg components/svg/markup components/svg/scene platform/browser/notifications api/notifications platform/browser/geolocation api/geolocation platform/browser/netInfo api/netInfo platform/browser/asyncStorage api/asyncStorage platform/browser/haptics api/haptics platform/browser/deviceInfo api/deviceInfo platform/browser/localization api/localization platform/browser/permissions api/permissions platform/browser/clipboard api/clipboard platform/browser/linking api/linking platform/browser/vibration api/vibration platform/browser/accessibilityInfo api/accessibilityInfo platform/browser/appServices platform/browser/environment api/dimensions api/appState api/pageScroll api/platform"
expect_bundle bundleLowercaseApp "platform/browser/dom" "platform/browser/domEvents platform/browser/domLayout platform/browser/domPress platform/browser/domMeasure platform/browser/domFocus platform/browser/domModal platform/browser/domMultiline platform/browser/domHead platform/browser/domClaim"
expect_bundle bundleSvgApp "platform/browser/svg components/svg/markup" "platform/browser/media platform/browser/camera platform/browser/captureServices"
uncalledApis="platform/browser/pointerLock platform/browser/vibration platform/browser/clipboard platform/browser/asyncStorage platform/browser/netInfo platform/browser/permissions platform/browser/geolocation platform/browser/haptics platform/browser/deviceInfo platform/browser/localization platform/browser/notifications platform/browser/captureServices platform/browser/appServices platform/browser/accessibilityInfo api/pageScroll"
expect_bundle bundleIndexApp "platform/browser/dom" "components/svg/markup platform/browser/media $uncalledApis"
expect_bundle bundleCollapsibleApp "components/collapsible motion/neon" "motion/wake player"
expect_guest_free_of guestPlainApp "void|pulse"
expect_no_void bundlePlainApp
expect_no_void bundleSvgApp
expect_no_void bundleIndexApp
expect_size bundleLowercaseApp js 181000
expect_size bundlePlainApp js 277000
expect_size bundleIndexApp js 380000
fi
expect_native_modules bundleTerminalApp "platform/terminal/host" "render/spanHost components/svg/scene platform/native/host platform/browser/dom $voidModules"
if [ "$(uname)" = Darwin ]; then
	expect_size bundleTerminalApp native 655360
	expect_macos_app bundleMacosApp "NeonSwitch NeonSwitchControl NeonIndicator NeonModal NeonWebView NeonWebKitView NeonScriptProxy NeonVideo NeonCamera NeonPhotoCapture NeonSvgView NeonSvgCanvas" "niSwitchCreate niIndicatorCreate niModalCreate niWebViewCreate niVideoCreate niCameraCreate niSvgCreate" "AVKit CoreMedia"
	expect_native_modules bundleMacosApp "platform/native/host" "$voidModules platform/ion/audio"
	expect_size bundleMacosApp native 1916928
	NO_COLOR=1 "$MSC" build --output="$bundles/throwing" tests/apps/throwingMacosApp.ms >/dev/null 2>&1
	said=$("$bundles/throwing" 2>&1); code=$?
	case "$code:$said" in
	1:*"threw while it mounted: no storage on this host"*) echo "ok   an app that throws while it mounts says so and ends" ;;
	*) echo "FAIL an app that throws while it mounts: exit $code, said: $(echo "$said" | head -c 300)"; fail=1 ;;
	esac
fi
exit $fail
