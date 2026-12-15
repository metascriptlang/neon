// Flutter's browser OS detection (ui_web/browser_detection.dart:150 @f101991) and its unknown-to-Android mapping
// (foundation/_platform_web.dart:58), on the navigator fields a browser reports.
import { TargetPlatform, browserPlatform, targetPlatform } from "../../src/scroll/platform";

const SAFARI_MAC = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15";
const CHROME_ANDROID = "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36";

test "a Mac with a touch screen of more than two points is an iPad asking for the desktop site" {
	assert browserPlatform("MacIntel", 5, SAFARI_MAC) === TargetPlatform.IOS;
	assert browserPlatform("MacIntel", 0, SAFARI_MAC) === TargetPlatform.MacOS;
}

test "an iPhone, iPad or iPod platform is iOS, whatever its case" {
	assert browserPlatform("iPhone", 5, "") === TargetPlatform.IOS;
	assert browserPlatform("iPad", 5, "") === TargetPlatform.IOS;
	assert browserPlatform("iPod touch", 5, "") === TargetPlatform.IOS;
}

test "Android reports a Linux platform, so its user agent decides" {
	assert browserPlatform("Linux armv8l", 5, CHROME_ANDROID) === TargetPlatform.Android;
	assert browserPlatform("Linux x86_64", 0, "Mozilla/5.0 (X11; Linux x86_64)") === TargetPlatform.Linux;
}

test "Windows is Win*, and an OS nothing names is taken as Android" {
	assert browserPlatform("Win32", 0, "") === TargetPlatform.Windows;
	assert browserPlatform("FreeBSD amd64", 0, "") === TargetPlatform.Android;
}

test "a native build names the OS it was built for" {
	when (macos) {
		assert targetPlatform() === TargetPlatform.MacOS;
	} else when (windows) {
		assert targetPlatform() === TargetPlatform.Windows;
	} else when (linux) {
		assert targetPlatform() === TargetPlatform.Linux;
	}
}
