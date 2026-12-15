// Flutter's TargetPlatform, as a scroll's behaviour reads it (foundation/platform.dart @f101991): the build's OS on a
// native target, and in a browser the OS Flutter's web engine reads from navigator (ui_web/browser_detection.dart:150),
// with an unknown one taken as Android (foundation/_platform_web.dart:58).
when (js) {
	import { navigatorFacts } from "../platform/browser/navigatorFacts";
} else when (emcc) {
	@compile("../platform/sokol/navigatorFacts.c");
	import { neonNavigatorFacts } from "../platform/sokol/navigatorFacts.h";
}

export enum TargetPlatform {
	Android,
	IOS,
	Linux,
	MacOS,
	Windows,
}

export function browserPlatform(platform: string, maxTouchPoints: number, userAgent: string): TargetPlatform {
	if (platform.startsWith("Mac")) { return maxTouchPoints > 2 ? TargetPlatform.IOS : TargetPlatform.MacOS; }
	const lower = platform.toLowerCase();
	if (lower.includes("iphone") || lower.includes("ipad") || lower.includes("ipod")) { return TargetPlatform.IOS; }
	if (userAgent.includes("Android")) { return TargetPlatform.Android; }
	if (platform.startsWith("Linux")) { return TargetPlatform.Linux; }
	if (platform.startsWith("Win")) { return TargetPlatform.Windows; }
	return TargetPlatform.Android;
}

let browserOs: TargetPlatform | null = null;

function fromFacts(facts: string): TargetPlatform {
	const parts = facts.split(String.fromCharCode(31));
	if (parts.length !== 3) { throw new Error(`targetPlatform: navigator gave ${parts.length} fields, not platform, maxTouchPoints and userAgent`); }
	return browserPlatform(parts[0], parseFloat(parts[1]), parts[2]);
}

export function targetPlatform(): TargetPlatform {
	when (js) {
		if (browserOs === null) { browserOs = fromFacts(navigatorFacts()); }
		return browserOs as TargetPlatform;
	} else when (emcc) {
		if (browserOs === null) { browserOs = fromFacts(neonNavigatorFacts() as string); }
		return browserOs as TargetPlatform;
	} else when (ios) {
		return TargetPlatform.IOS;
	} else when (macos) {
		return TargetPlatform.MacOS;
	} else when (android) {
		return TargetPlatform.Android;
	} else when (windows) {
		return TargetPlatform.Windows;
	} else {
		return TargetPlatform.Linux;
	}
}
