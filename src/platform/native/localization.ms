import { LocaleSnapshot, LocalizationServices, installLocalizationServices } from "../../api/localizationServices";
import { decodeLocalization } from "../../api/hostCodec";
import { niLocaleCommand } from "./commands.h";
import { AppCommand, appCall } from "./appBridge";
import { androidLibrary } from "../../../../ion/src/android";
import "../android/library";

when (ios) {
	@compile("../ios/device.m", "-fobjc-arc");
	@compile("../ios/wire.m", "-fobjc-arc");
} else when (android) {
	androidLibrary("../android/device");
	@compile("../android/app.c");
}

when (ios || android) {
	function command(name: string, arg: string): string {
		return niLocaleCommand(name, arg) as string;
	}
} else {
	const command: AppCommand = appCall;
}

function localization(): LocaleSnapshot {
	return decodeLocalization(command("locale.info", ""));
}

export const nativeLocalizationServices: LocalizationServices = { localization };

installLocalizationServices(nativeLocalizationServices);
