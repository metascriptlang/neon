import { Accessor, createSignal } from "../core/signal";
import { flush } from "../core/runtime";

export type AccessibilityFlag =
	"boldText" | "grayscale" | "invertColors" | "reduceTransparency" | "highTextContrast" |
	"darkerSystemColors" | "crossFade" | "accessibilityService";

export interface AccessibilityServices {
	screenReaderEnabled: () => Promise<boolean>;
	reduceMotionEnabled: () => Promise<boolean>;
	flag: (name: AccessibilityFlag) => Promise<boolean>;
	recommendedTimeoutMillis: (original: int32) => Promise<int32>;
	announceWithQueue: (text: string, queue: boolean) => void;
}

let installed: AccessibilityServices | null = null;
let replaced = false;

let flagListener: (name: string, enabled: boolean) => void = (name: string, enabled: boolean): void => {};
let announcementListener: (text: string, success: boolean) => void = (text: string, success: boolean): void => {};

export function installAccessibilityServices(services: AccessibilityServices | null): void {
	installed = services;
	replaced = true;
}

export function accessibilityServices(platform: AccessibilityServices | null, api: string): AccessibilityServices {
	const services = replaced ? installed : platform;
	if (services === null) { throw new Error(`${api} is not available on this host`); }
	return services;
}

const [screenReader, setScreenReader] = createSignal<boolean>(false);
const [reduceMotion, setReduceMotion] = createSignal<boolean>(false, { ownedWrite: true });

export function screenReaderState(): Accessor<boolean> {
	return screenReader;
}

export function reduceMotionState(): Accessor<boolean> {
	return reduceMotion;
}

export function screenReaderEvent(enabled: boolean): void {
	flush((): void => {
		if (screenReader() !== enabled) { setScreenReader(enabled); }
	});
}

export function reduceMotionEvent(enabled: boolean): void {
	flush((): void => {
		if (reduceMotion() !== enabled) { setReduceMotion(enabled); }
	});
}

export function listenAccessibilityFlags(flag: (name: string, enabled: boolean) => void, announcement: (text: string, success: boolean) => void): void {
	flagListener = flag;
	announcementListener = announcement;
}

export function accessibilityFlagEvent(name: string, enabled: boolean): void {
	flagListener(name, enabled);
}

export function announcementFinishedEvent(text: string, success: boolean): void {
	announcementListener(text, success);
}
