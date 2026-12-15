import { LinkingServices, installLinkingServices, urlEvent } from "../../api/linkingServices";
import { AppCommand, AppEvent, appCall, onNativeAppEvent } from "./appBridge";
import { niLinkingCommand } from "./commands.h";
import "../android/library";

when (ios) {
	@compile("../ios/linking.m", "-fobjc-arc");
	@compile("../ios/wire.m", "-fobjc-arc");
} else when (android) {
	@compile("../android/app.c");
}

when (ios || android) {
	function command(name: string, arg: string): string {
		return niLinkingCommand(name, arg) as string;
	}
} else {
	const command: AppCommand = appCall;
}

export const nativeLinkingServices: LinkingServices = {
	openURL: async (url: string): Promise<boolean> => { return command("linking.open", url) === "1"; },
	canOpenURL: async (url: string): Promise<boolean> => { return command("linking.canOpen", url) === "1"; },
	initialURL: async (): Promise<string> => { return command("linking.initial", ""); },
	openSettings: async (): Promise<boolean> => { return command("linking.settings", "") === "1"; },
};

installLinkingServices(nativeLinkingServices);
onNativeAppEvent(AppEvent.Url, urlEvent);
