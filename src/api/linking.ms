import { EventSubscription, Listeners } from "./subscription";
import { linkingServices, listenUrls } from "./linkingServices";

when (js && !server) {
	import { browserLinkingServices as platform } from "../platform/browser/linking";
} else when (!raiser && ((ios && !neonSwiftUI) || android)) {
	import { nativeLinkingServices as platform } from "../platform/native/linking";
} else when (!raiser && !js && (macos || windows || linux)) {
	import { ionLinkingServices as platform } from "../platform/ion/linking";
} else {
	import type { LinkingServices } from "./linkingServices";
	const platform: LinkingServices | null = null;
}

export interface LinkingUrlEvent {
	url: string;
}

const urls = new Listeners<LinkingUrlEvent>();

export class Linking {
	static async openURL(url: string): Promise<void> {
		const opened = await linkingServices(platform, "Linking.openURL").openURL(url);
		if (!opened) { throw new Error("Unable to open URL: " + url); }
	}

	static async canOpenURL(url: string): Promise<boolean> {
		return await linkingServices(platform, "Linking.canOpenURL").canOpenURL(url);
	}

	static async getInitialURL(): Promise<string | null> {
		const url = await linkingServices(platform, "Linking.getInitialURL").initialURL();
		return url === "" ? null : url;
	}

	static async openSettings(): Promise<void> {
		const opened = await linkingServices(platform, "Linking.openSettings").openSettings();
		if (!opened) { throw new Error("Unable to open the app's settings"); }
	}

	static addEventListener(
		type: "url",
		handler: (event: LinkingUrlEvent) => void,
	): EventSubscription {
		listenUrls(publishUrl);
		return urls.add(handler);
	}
}

export function publishUrl(url: string): void {
	urls.emit({ url });
}
