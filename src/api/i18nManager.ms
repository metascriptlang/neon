import { i18nServices } from "./i18nServices";

when (js && !server) {
	import { browserI18nServices as platform } from "../platform/browser/i18n";
} else when (!raiser && ((ios && !neonSwiftUI) || android)) {
	import { nativeI18nServices as platform } from "../platform/native/i18n";
} else {
	import type { I18nServices } from "./i18nServices";
	const platform: I18nServices | null = null;
}

export interface I18nManagerConstants {
	isRTL: boolean;
	doLeftAndRightSwapInRTL: boolean;
	localeIdentifier: string | null;
}

export class I18nManager {
	static isRTL(): boolean {
		const s = i18nServices(platform).state();
		return s.supportsRtl && (s.forceRTL || (s.allowRTL && s.deviceRTL));
	}

	static doLeftAndRightSwapInRTL(): boolean {
		return i18nServices(platform).state().swapLeftAndRightInRTL;
	}

	static getConstants(): I18nManagerConstants {
		const id = i18nServices(platform).state().localeIdentifier;
		return { isRTL: I18nManager.isRTL(), doLeftAndRightSwapInRTL: I18nManager.doLeftAndRightSwapInRTL(), localeIdentifier: id === "" ? null : id };
	}

	static allowRTL(shouldAllow: boolean): void {
		i18nServices(platform).setPref("allowRTL", shouldAllow);
	}

	static forceRTL(shouldForce: boolean): void {
		i18nServices(platform).setPref("forceRTL", shouldForce);
	}

	static swapLeftAndRightInRTL(flipStyles: boolean): void {
		i18nServices(platform).setPref("swapLeftAndRightInRTL", flipStyles);
	}
}
