import { flush } from "../../src/core/runtime";
import { createRoot } from "../../src/core/owner";
import { createEffect } from "../../src/core/effect";
import { Cleanup } from "../../src/core/types";
import { publishWindow, publishKeyboard, publishColorScheme } from "../../src/render/environment";
import { ALERT_DISMISSED } from "../../src/api/services";
import { installVibrationServices } from "../../src/api/vibrationServices";
import { Dimensions, DimensionsChange, publishScale, publishScreen } from "../../src/api/dimensions";
import { PixelRatio } from "../../src/api/pixelRatio";
import { Appearance, AppearancePreferences } from "../../src/api/appearance";
import { Keyboard, KeyboardEvent } from "../../src/api/keyboard";
import { AppState, AppStateStatus, useAppState, publishAppState } from "../../src/api/appState";
import { BackHandler, dispatchHardwareBackPress } from "../../src/api/backHandler";
import { Alert } from "../../src/api/alert";
import { Linking, LinkingUrlEvent, publishUrl } from "../../src/api/linking";
import { Share, ShareAction } from "../../src/api/share";
import { Vibration } from "../../src/api/vibration";
import { Platform, Clipboard } from "../../src/index";
import {
	AccessibilityInfo, AccessibilityAnnouncementFinishedEvent, publishAccessibilityFlag, publishAnnouncementFinished,
	useScreenReaderEnabled,
} from "../../src/api/accessibilityInfo";
import { screenReaderEvent } from "../../src/api/accessibilityServices";
import { Platform } from "../../src/api/platform";
import { FakeServices } from "./fakeServices";

test "Platform names the compile-time OS and selects its entry, then native, then default" {
	when (js) {
		assert Platform.OS === "web", "js is web";
		assert Platform.select({ web: "w", native: "n", default: "d" }) === "w";
		assert Platform.select({ ios: "i", native: "n", default: "d" }) === "d", "web is not native";
	} else {
		when (windows) {
			assert Platform.OS === "windows", "a desktop test build on Windows is windows";
			assert Platform.select({ windows: "m", default: "d" }) === "m";
			assert Platform.select({ ios: "i", native: "n", default: "d" }) === "n", "windows is native";
		} else when (macos) {
			assert Platform.OS === "macos", "a desktop test build on macOS is macos";
			assert Platform.select({ macos: "m", default: "d" }) === "m";
			assert Platform.select({ ios: "i", native: "n", default: "d" }) === "n", "macos is native";
		} else {
			assert Platform.OS === "native", "a desktop test build on another OS is native, as RN names an OS it has no entry for";
			assert Platform.select({ macos: "m", native: "n", default: "d" }) === "n";
		}
		assert Platform.select({ ios: "i", default: "d" }) === "d";
	}
	assert Platform.select({ android: 1, ios: 2, macos: 3, windows: 3, web: 3, native: 3, default: 4 }) === 3;
}

test "Platform.select with no matching entry and no default throws, naming the OS" {
	let message = "";
	try {
		Platform.select({ android: "a" });
	} catch (e) {
		message = (e as Error).message;
	}
	assert message.startsWith("Platform.select: no entry for "), message;
}

test "Dimensions and PixelRatio read the host's published window, screen and scale" {
	publishWindow(390, 844);
	flush();
	publishScale(3, 1.5);
	flush();
	publishScreen(0, 0);
	flush();
	const window = Dimensions.get("window");
	assert window.width === 390 && window.height === 844, "window";
	assert window.scale === 3 && window.fontScale === 1.5, "scale";
	const screen = Dimensions.get("screen");
	assert screen.width === 390 && screen.height === 844, "an unknown screen reports the window";
	publishScreen(400, 900);
	flush();
	assert Dimensions.get("screen").height === 900, "the published screen";
	assert PixelRatio.get() === 3;
	assert PixelRatio.getFontScale() === 1.5;
	assert PixelRatio.getPixelSizeForLayoutSize(10.2) === 31, "round(10.2 * 3)";
	assert PixelRatio.roundToNearestPixel(8.4) === 25.0 / 3.0, "round(8.4 * 3) / 3";
}

test "Dimensions change listeners fire on a change only, until removed" {
	publishWindow(390, 844);
	flush();
	const seen: string[] = [];
	const subscription = Dimensions.addEventListener("change", (change: DimensionsChange): void => {
		seen.push(change.window.width.toString() + "x" + change.window.height.toString());
	});
	assert seen.length === 0, "no call with the current value";
	publishWindow(844, 390);
	flush();
	assert seen.join(",") === "844x390", seen.join(",");
	subscription.remove();
	publishWindow(390, 844);
	flush();
	assert seen.length === 1, "removed";
}

test "Appearance reads and follows the published color scheme" {
	publishColorScheme("light");
	flush();
	assert Appearance.getColorScheme() === "light";
	const seen: string[] = [];
	const subscription = Appearance.addChangeListener((p: AppearancePreferences): void => { seen.push(p.colorScheme as string); });
	publishColorScheme("dark");
	flush();
	assert Appearance.getColorScheme() === "dark";
	publishColorScheme("dark");
	flush();
	publishColorScheme("light");
	flush();
	subscription.remove();
	assert seen.join(",") === "dark,light", seen.join(",");
}

test "a host that publishes a change and its reverse before a drain ends on what it published last" {
	publishColorScheme("light");
	publishAppState("active");
	flush();
	publishColorScheme("dark");
	publishColorScheme("light");
	publishAppState("background");
	publishAppState("active");
	flush();
	assert Appearance.getColorScheme() === "light", "color scheme: " + (Appearance.getColorScheme() as string);
	assert (useAppState()() as string) === "active", "app state: " + (useAppState()() as string);
}

test "Keyboard show and hide listeners follow the published height; dismiss goes to the host" {
	const fake = new FakeServices();
	fake.install();
	publishWindow(400, 800);
	flush();
	publishKeyboard(0);
	flush();
	const shows: string[] = [];
	const hides: string[] = [];
	const frameHeights: string[] = [];
	const shown = Keyboard.addListener("keyboardDidShow", (e: KeyboardEvent): void => {
		shows.push(e.endCoordinates.height.toString() + "@" + e.endCoordinates.screenY.toString());
	});
	const hidden = Keyboard.addListener("keyboardWillHide", (e: KeyboardEvent): void => { hides.push(e.endCoordinates.height.toString()); });
	const frames = Keyboard.addListener("keyboardDidChangeFrame", (e: KeyboardEvent): void => {
		frameHeights.push(e.endCoordinates.height.toString());
	});
	publishKeyboard(300);
	flush();
	assert Keyboard.isVisible();
	const metrics = Keyboard.metrics();
	assert metrics !== null && metrics.height === 300, "metrics";
	publishKeyboard(320);
	flush();
	publishKeyboard(0);
	flush();
	assert !Keyboard.isVisible();
	assert Keyboard.metrics() === null;
	assert shows.join(",") === "300@500", shows.join(",");
	assert hides.join(",") === "0", hides.join(",");
	assert frameHeights.join(",") === "300,320,0", frameHeights.join(",");
	shown.remove();
	hidden.remove();
	frames.remove();
	Keyboard.dismiss();
	assert fake.joined() === "dismissKeyboard", fake.joined();
}

test "AppState follows the published state for currentState, the accessor and change listeners" {
	publishAppState("active");
	flush();
	const state = useAppState();
	const changes: string[] = [];
	const blurs: string[] = [];
	const change = AppState.addEventListener("change", (s: AppStateStatus): void => { changes.push(s as string); });
	const blur = AppState.addEventListener("blur", (s: AppStateStatus): void => { blurs.push(s as string); });
	let tracked = "";
	const dispose = createRoot((d: () => void): () => void => {
		createEffect<string>(
			(p: string | null): string => state() as string,
			(value: string, p: string | null): Cleanup | null => { tracked += value + ";"; return null; },
		);
		return d;
	});
	flush();
	publishAppState("inactive");
	flush();
	assert AppState.currentState === "inactive";
	publishAppState("background");
	flush();
	publishAppState("background");
	flush();
	publishAppState("active");
	flush();
	change.remove();
	blur.remove();
	dispose();
	publishAppState("background");
	flush();
	assert changes.join(",") === "inactive,background,active", changes.join(",");
	assert blurs.join(",") === "inactive,background", blurs.join(",");
	assert tracked === "active;inactive;background;active;", tracked;
	assert AppState.currentState === "background";
	publishAppState("active");
	flush();
}

test "BackHandler runs the newest handler first and stops at the first that consumes the press" {
	const order: string[] = [];
	const first = BackHandler.addEventListener("hardwareBackPress", (): boolean => {
		order.push("first");
		return true;
	});
	const second = BackHandler.addEventListener("hardwareBackPress", (): boolean => {
		order.push("second");
		return false;
	});
	assert dispatchHardwareBackPress(), "first consumes";
	assert order.join(",") === "second,first", order.join(",");
	first.remove();
	assert !dispatchHardwareBackPress(), "nobody consumes: the platform default runs";
	second.remove();
	assert !dispatchHardwareBackPress();
	const fake = new FakeServices();
	fake.install();
	BackHandler.exitApp();
	assert fake.joined() === "exitApp";
}

test "Alert hands the host its buttons and runs the chosen one's onPress, or onDismiss" {
	const fake = new FakeServices();
	fake.install();
	let chose = "";
	Alert.alert("Delete?", "It cannot be undone", [
		{ text: "Cancel", style: "cancel", onPress: (): void => { chose = "cancel"; } },
		{ text: "Delete", style: "destructive", onPress: (): void => { chose = "delete"; } },
	], { cancelable: true, onDismiss: (): void => { chose = "dismissed"; } });
	assert fake.alerts.length === 1;
	const request = fake.alerts[0];
	assert request.title === "Delete?" && request.message === "It cannot be undone";
	assert request.cancelable;
	assert request.buttons.length === 2;
	assert request.buttons[0].text === "Cancel" && request.buttons[0].style === "cancel";
	assert request.buttons[1].style === "destructive";
	request.done(1);
	assert chose === "delete", chose;
	request.done(ALERT_DISMISSED);
	assert chose === "dismissed", chose;

	Alert.alert("Saved");
	const plain = fake.alerts[1];
	assert plain.message === "" && !plain.cancelable;
	assert plain.buttons.length === 1 && plain.buttons[0].text === "OK" && plain.buttons[0].style === "default";
	plain.done(0);
}

test "a screen reader reported on before anyone listens is on for the first reader" {
	screenReaderEvent(true);
	assert useScreenReaderEnabled()();
	screenReaderEvent(false);
	assert !useScreenReaderEnabled()();
}

test "an API without installed services throws, naming the API" {
	installVibrationServices(null);
	let message = "";
	try {
		Vibration.vibrate();
	} catch (e) {
		message = (e as Error).message;
	}
	assert message === "Vibration.vibrate is not available on this host", message;
}

test "Vibration turns a duration into one pause-vibrate step and passes a pattern through" {
	const fake = new FakeServices();
	fake.install();
	Vibration.vibrate();
	Vibration.vibrate(250);
	Vibration.vibrate([0, 100, 50, 100], true);
	Vibration.cancel();
	assert fake.joined() === "vibrate 0 400;vibrate 0 250;vibrate 0 100 50 100 repeat;cancelVibration", fake.joined();
}

test "Vibration refuses a duration the host cannot hold, naming the field" {
	const fake = new FakeServices();
	fake.install();
	const refused: string[] = [];
	const tries: (number | number[])[] = [3000000000, -5, NaN, [0, 100, 1e12]];
	for (const pattern of tries) {
		try {
			Vibration.vibrate(pattern);
			refused.push("accepted");
		} catch (e) {
			refused.push((e as Error).message);
		}
	}
	assert refused[0].startsWith("Vibration.vibrate: pattern must be between 0 and"), refused[0];
	assert refused[1].startsWith("Vibration.vibrate: pattern must be between 0 and"), refused[1];
	assert refused[2] === "Vibration.vibrate: pattern must be a finite number, got NaN", refused[2];
	assert refused[3].startsWith("Vibration.vibrate: pattern[2] must be between 0 and"), refused[3];
	assert fake.joined() === "", fake.joined();
}

test "Linking opens, checks and reports urls through the host, and rejects what it cannot open" {
	const fake = new FakeServices();
	fake.install();
	await Linking.openURL("https://example.com");
	assert await Linking.canOpenURL("tel:123");
	assert await Linking.getInitialURL() === null, "no launch url";
	fake.initial = "neon://start";
	assert await Linking.getInitialURL() === "neon://start";
	fake.openable = false;
	let message = "";
	try {
		await Linking.openURL("nope://x");
	} catch (e) {
		message = (e as Error).message;
	}
	assert message === "Unable to open URL: nope://x", message;
	assert !(await Linking.canOpenURL("nope://x"));
	const urls: string[] = [];
	const subscription = Linking.addEventListener("url", (e: LinkingUrlEvent): void => { urls.push(e.url); });
	publishUrl("neon://a");
	flush();
	subscription.remove();
	publishUrl("neon://b");
	flush();
	assert urls.join(",") === "neon://a", urls.join(",");
	assert fake.joined() === "openURL https://example.com;canOpenURL tel:123;openURL nope://x;canOpenURL nope://x", fake.joined();
}

test "Share resolves with the action the host reports" {
	const fake = new FakeServices();
	fake.install();
	const pending = Share.share({ message: "hello", url: "https://neon.dev" }, { dialogTitle: "Send" });
	assert fake.shares.length === 1;
	fake.shares[0].done("sharedAction", "com.apple.UIKit.activity.CopyToPasteboard");
	const result: ShareAction = await pending;
	assert result.action === Share.sharedAction, result.action;
	assert result.activityType === "com.apple.UIKit.activity.CopyToPasteboard";
	assert fake.joined() === "share Send|hello|https://neon.dev", fake.joined();

	const dismissed = Share.share({ title: "T", message: "m" });
	fake.shares[1].done("dismissedAction", "");
	const second = await dismissed;
	assert second.action === Share.dismissedAction && second.activityType === null;
	assert fake.log[1] === "share T|m|", fake.log[1];
}

test "Share without a message or url rejects" {
	const fake = new FakeServices();
	fake.install();
	let message = "";
	try {
		await Share.share({ title: "only a title" });
	} catch (e) {
		message = (e as Error).message;
	}
	assert message === "Share.share: at least one of message and url is required", message;
	assert fake.shares.length === 0;
}

test "Clipboard round-trips through the host" {
	const fake = new FakeServices();
	fake.install();
	assert !(await Clipboard.hasString());
	Clipboard.setString("copied");
	assert await Clipboard.getString() === "copied";
	assert await Clipboard.hasString();
}

test "AccessibilityInfo asks the host, follows the published screen reader and announces" {
	const fake = new FakeServices();
	fake.install();
	fake.screenReader = true;
	assert await AccessibilityInfo.isScreenReaderEnabled();
	assert !(await AccessibilityInfo.isReduceMotionEnabled());
	screenReaderEvent(false);
	flush();
	const seen: string[] = [];
	const subscription = AccessibilityInfo.addEventListener("screenReaderChanged", (on: boolean): void => {
		seen.push(on ? "on" : "off");
	});
	screenReaderEvent(true);
	flush();
	screenReaderEvent(false);
	flush();
	subscription.remove();
	screenReaderEvent(true);
	flush();
	assert seen.join(",") === "on,off", seen.join(",");
	AccessibilityInfo.announceForAccessibility("Saved");
	assert fake.joined() === "announce Saved", fake.joined();
	screenReaderEvent(false);
	flush();
}

test "AccessibilityInfo answers each query from the host on the platform that has it and false on the other" {
	const fake = new FakeServices();
	fake.install();
	fake.flags = ["boldText", "grayscale", "invertColors", "reduceTransparency", "highTextContrast", "darkerSystemColors", "crossFade", "accessibilityService"];
	fake.timeoutScale = 3;
	const os = Platform.OS;
	Platform.OS = "ios";
	assert await AccessibilityInfo.isBoldTextEnabled();
	assert await AccessibilityInfo.isGrayscaleEnabled();
	assert await AccessibilityInfo.isInvertColorsEnabled();
	assert await AccessibilityInfo.isReduceTransparencyEnabled();
	assert await AccessibilityInfo.isDarkerSystemColorsEnabled();
	assert await AccessibilityInfo.prefersCrossFadeTransitions();
	assert !(await AccessibilityInfo.isHighTextContrastEnabled());
	assert await AccessibilityInfo.getRecommendedTimeoutMillis(4000) === 4000;
	let message = "";
	try {
		await AccessibilityInfo.isAccessibilityServiceEnabled();
	} catch (e) {
		message = (e as Error).message;
	}
	assert message === "isAccessibilityServiceEnabled is only available on Android", message;
	Platform.OS = "android";
	assert !(await AccessibilityInfo.isBoldTextEnabled());
	assert await AccessibilityInfo.isGrayscaleEnabled();
	assert await AccessibilityInfo.isInvertColorsEnabled();
	assert !(await AccessibilityInfo.isReduceTransparencyEnabled());
	assert !(await AccessibilityInfo.isDarkerSystemColorsEnabled());
	assert !(await AccessibilityInfo.prefersCrossFadeTransitions());
	assert await AccessibilityInfo.isHighTextContrastEnabled();
	assert await AccessibilityInfo.isAccessibilityServiceEnabled();
	assert await AccessibilityInfo.getRecommendedTimeoutMillis(4000) === 12000;
	Platform.OS = os;
}

test "AccessibilityInfo change events reach their own listeners, and only on the platform that emits them" {
	const fake = new FakeServices();
	fake.install();
	const os = Platform.OS;
	const seen: string[] = [];
	Platform.OS = "ios";
	const bold = AccessibilityInfo.addEventListener("boldTextChanged", (on: boolean): void => { seen.push("bold " + on.toString()); });
	const invert = AccessibilityInfo.addEventListener("invertColorsChanged", (on: boolean): void => { seen.push("invert " + on.toString()); });
	const contrast = AccessibilityInfo.addEventListener("highTextContrastChanged", (on: boolean): void => { seen.push("contrast"); });
	const finished = AccessibilityInfo.addAnnouncementFinishedListener((e: AccessibilityAnnouncementFinishedEvent): void => {
		seen.push("finished " + e.announcement + " " + e.success.toString());
	});
	publishAccessibilityFlag("boldTextChanged", true);
	publishAccessibilityFlag("invertColorsChanged", true);
	publishAccessibilityFlag("highTextContrastChanged", true);
	publishAnnouncementFinished("Saved", true);
	bold.remove();
	publishAccessibilityFlag("boldTextChanged", false);
	assert seen.join(",") === "bold true,invert true,finished Saved true", seen.join(",");
	invert.remove();
	finished.remove();
	contrast.remove();
	Platform.OS = "android";
	const service = AccessibilityInfo.addEventListener("accessibilityServiceChanged", (on: boolean): void => { seen.push("service " + on.toString()); });
	const iosOnly = AccessibilityInfo.addEventListener("boldTextChanged", (on: boolean): void => { seen.push("never"); });
	const announce = AccessibilityInfo.addAnnouncementFinishedListener((e: AccessibilityAnnouncementFinishedEvent): void => { seen.push("never"); });
	publishAccessibilityFlag("accessibilityServiceChanged", true);
	publishAccessibilityFlag("boldTextChanged", true);
	publishAnnouncementFinished("Saved", true);
	service.remove();
	iosOnly.remove();
	announce.remove();
	assert seen.join(",") === "bold true,invert true,finished Saved true,service true", seen.join(",");
	Platform.OS = os;
}

test "announceForAccessibilityWithOptions queues on iOS and plain-announces without a queue option or on Android" {
	const fake = new FakeServices();
	fake.install();
	const os = Platform.OS;
	Platform.OS = "ios";
	AccessibilityInfo.announceForAccessibilityWithOptions("One", { queue: true });
	AccessibilityInfo.announceForAccessibilityWithOptions("Two", { queue: false });
	AccessibilityInfo.announceForAccessibilityWithOptions("Three", {});
	Platform.OS = "android";
	AccessibilityInfo.announceForAccessibilityWithOptions("Four", { queue: true });
	Platform.OS = os;
	assert fake.joined() === "announce One queued;announce Two unqueued;announce Three;announce Four", fake.joined();
}
