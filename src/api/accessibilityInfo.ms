import { Accessor } from "../core/signal";
import { flush } from "../core/runtime";
import { EventSubscription, Listeners, onChange } from "./subscription";
import { appServices } from "./appServices";
import { Platform } from "./platform";
import { INT32_MAX, checkedInt32 } from "./hostCodec";
import { ElementHandle } from "../render/measure";
import {
	AccessibilityFlag, accessibilityServices, listenAccessibilityFlags, reduceMotionState, screenReaderState,
} from "./accessibilityServices";

when (js && !server) {
	import { browserAccessibilityServices as platform, watchReduceMotion } from "../platform/browser/accessibilityInfo";
} else when (!raiser && (ios || android || (macos && neonSwiftUI && !testBuild))) {
	import { nativeAccessibilityServices as platform } from "../platform/native/accessibilityInfo";
} else {
	import type { AccessibilityServices } from "./accessibilityServices";
	const platform: AccessibilityServices | null = null;
}

export type AccessibilityChangeEventName =
	"screenReaderChanged" | "reduceMotionChanged" | "boldTextChanged" | "grayscaleChanged" |
	"invertColorsChanged" | "reduceTransparencyChanged" | "darkerSystemColorsChanged" |
	"highTextContrastChanged" | "accessibilityServiceChanged";

export interface AccessibilityAnnouncementFinishedEvent {
	announcement: string;
	success: boolean;
}

interface FlagEvent {
	name: string;
	enabled: boolean;
}

const flagEvents = new Listeners<FlagEvent>();
const announcements = new Listeners<AccessibilityAnnouncementFinishedEvent>();

const IOS_ONLY_EVENTS: string[] = ["boldTextChanged", "reduceTransparencyChanged", "darkerSystemColorsChanged"];
const ANDROID_ONLY_EVENTS: string[] = ["highTextContrastChanged", "accessibilityServiceChanged"];

function onAndroid(): boolean {
	return Platform.OS === "android";
}

async function platformFlag(api: string, name: AccessibilityFlag, android: boolean, other: boolean): Promise<boolean> {
	if (onAndroid() ? !android : !other) { return false; }
	return await accessibilityServices(platform, api).flag(name);
}

function supported(eventName: string): boolean {
	return !(onAndroid() ? IOS_ONLY_EVENTS : ANDROID_ONLY_EVENTS).includes(eventName);
}

export class AccessibilityInfo {
	static async isScreenReaderEnabled(): Promise<boolean> {
		return await accessibilityServices(platform, "AccessibilityInfo.isScreenReaderEnabled").screenReaderEnabled();
	}

	static async isReduceMotionEnabled(): Promise<boolean> {
		return await accessibilityServices(platform, "AccessibilityInfo.isReduceMotionEnabled").reduceMotionEnabled();
	}

	static async isBoldTextEnabled(): Promise<boolean> {
		return await platformFlag("AccessibilityInfo.isBoldTextEnabled", "boldText", false, true);
	}

	static async isGrayscaleEnabled(): Promise<boolean> {
		return await platformFlag("AccessibilityInfo.isGrayscaleEnabled", "grayscale", true, true);
	}

	static async isInvertColorsEnabled(): Promise<boolean> {
		return await platformFlag("AccessibilityInfo.isInvertColorsEnabled", "invertColors", true, true);
	}

	static async isReduceTransparencyEnabled(): Promise<boolean> {
		return await platformFlag("AccessibilityInfo.isReduceTransparencyEnabled", "reduceTransparency", false, true);
	}

	static async isHighTextContrastEnabled(): Promise<boolean> {
		return await platformFlag("AccessibilityInfo.isHighTextContrastEnabled", "highTextContrast", true, false);
	}

	static async isDarkerSystemColorsEnabled(): Promise<boolean> {
		return await platformFlag("AccessibilityInfo.isDarkerSystemColorsEnabled", "darkerSystemColors", false, true);
	}

	static async prefersCrossFadeTransitions(): Promise<boolean> {
		return await platformFlag("AccessibilityInfo.prefersCrossFadeTransitions", "crossFade", false, true);
	}

	static async isAccessibilityServiceEnabled(): Promise<boolean> {
		if (!onAndroid()) { throw new Error("isAccessibilityServiceEnabled is only available on Android"); }
		return await accessibilityServices(platform, "AccessibilityInfo.isAccessibilityServiceEnabled").flag("accessibilityService");
	}

	static async getRecommendedTimeoutMillis(originalTimeout: number): Promise<number> {
		if (!onAndroid()) { return originalTimeout; }
		const services = accessibilityServices(platform, "AccessibilityInfo.getRecommendedTimeoutMillis");
		const millis = checkedInt32(
			"AccessibilityInfo.getRecommendedTimeoutMillis", "originalTimeout", Math.round(originalTimeout), 0, INT32_MAX,
		);
		return await services.recommendedTimeoutMillis(millis);
	}

	// RN spells this addEventListener("announcementFinished", …); parked on ~/metascript/.inbox/compiler/2026-10-16-class-overload-signature-without-a-body-parses-as-an-empty-method.md
	static addAnnouncementFinishedListener(
		handler: (event: AccessibilityAnnouncementFinishedEvent) => void,
	): EventSubscription {
		if (onAndroid()) { return { remove: (): void => {} }; }
		listenAccessibilityFlags(publishAccessibilityFlag, publishAnnouncementFinished);
		return announcements.add(handler);
	}

	static addEventListener(
		eventName: AccessibilityChangeEventName,
		handler: (enabled: boolean) => void,
	): EventSubscription {
		if (!supported(eventName)) { return { remove: (): void => {} }; }
		if (eventName !== "screenReaderChanged" && eventName !== "reduceMotionChanged") {
			listenAccessibilityFlags(publishAccessibilityFlag, publishAnnouncementFinished);
			return flagEvents.add((event: FlagEvent): void => {
				if (event.name === eventName) { handler(event.enabled); }
			});
		}
		const name: string = eventName;
		when (js && !server) {
			if (name === "reduceMotionChanged") { watchReduceMotion(); }
		}
		const source: Accessor<boolean> = name === "reduceMotionChanged" ?
			reduceMotionState() :
			screenReaderState();
		return onChange(source, handler);
	}

	static setAccessibilityFocus(element: ElementHandle): void {
		element.accessibilityFocus();
	}

	static announceForAccessibility(announcement: string): void {
		appServices("AccessibilityInfo.announceForAccessibility").announce(announcement);
	}

	static announceForAccessibilityWithOptions(announcement: string, options: { queue?: boolean }): void {
		const queue = options.queue;
		if (onAndroid() || queue === undefined) {
			appServices("AccessibilityInfo.announceForAccessibilityWithOptions").announce(announcement);
			return;
		}
		accessibilityServices(platform, "AccessibilityInfo.announceForAccessibilityWithOptions").announceWithQueue(announcement, queue);
	}
}

export function useScreenReaderEnabled(): Accessor<boolean> {
	return screenReaderState();
}

export function publishAccessibilityFlag(name: string, enabled: boolean): void {
	flush((): void => { flagEvents.emit({ name, enabled }); });
}

export function publishAnnouncementFinished(announcement: string, success: boolean): void {
	flush((): void => { announcements.emit({ announcement, success }); });
}
