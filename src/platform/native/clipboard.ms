import { ClipboardServices } from "../../api/clipboardServices";
import { AppCommand, appCall } from "./appBridge";
import { niClipboardCommand } from "./commands.h";

import "../android/library";

when (ios && !neonSwiftUI) {
	@compile("../ios/clipboard.m", "-fobjc-arc");
	@compile("../ios/wire.m", "-fobjc-arc");
} else when (android) {
	@compile("../android/app.c");
}

when ((ios && !neonSwiftUI) || android) {
	function command(name: string, arg: string): string {
		return niClipboardCommand(name, arg) as string;
	}
} else {
	const command: AppCommand = appCall;
}

export const nativeClipboardServices: ClipboardServices = {
	getClipboard: async (): Promise<string> => { return command("clipboard.get", ""); },
	setClipboard: (text: string): void => { command("clipboard.set", text); },
};
