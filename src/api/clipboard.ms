import { clipboardServices } from "./clipboardServices";

when (js && !server) {
	import { browserClipboardServices as platform } from "../platform/browser/clipboard";
} else when (!raiser && ((ios && !neonSwiftUI) || android)) {
	import { nativeClipboardServices as platform } from "../platform/native/clipboard";
} else when (!raiser && !js && (macos || windows || linux)) {
	import { ionClipboardServices as platform } from "../platform/ion/clipboard";
} else when (emcc) {
	import { pageClipboardServices as platform } from "../platform/sokol/pageClipboard";
} else {
	import type { ClipboardServices } from "./clipboardServices";
	const platform: ClipboardServices | null = null;
}

export class Clipboard {
	static async getString(): Promise<string> {
		return await clipboardServices(platform, "Clipboard.getString").getClipboard();
	}

	static setString(content: string): void {
		clipboardServices(platform, "Clipboard.setString").setClipboard(content);
	}

	static async hasString(): Promise<boolean> {
		const text = await clipboardServices(platform, "Clipboard.hasString").getClipboard();
		return text !== "";
	}
}
