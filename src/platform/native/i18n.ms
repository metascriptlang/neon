import { I18nServices, I18nState } from "../../api/i18nServices";
import { decodeI18n } from "../../api/hostCodec";
import { niLocaleCommand } from "./commands.h";
import { androidLibrary } from "../../../../ion/src/android";
import "../android/library";

when (ios && !neonSwiftUI) {
	@compile("../ios/device.m", "-fobjc-arc");
	@compile("../ios/wire.m", "-fobjc-arc");
} else when (android) {
	androidLibrary("../android/device");
	@compile("../android/app.c");
}

function state(): I18nState {
	const reply: string = niLocaleCommand("i18n.info", "") as string;
	return decodeI18n(reply);
}

function setPref(name: string, value: boolean): void {
	niLocaleCommand("i18n." + name, value ? "1" : "0");
}

export const nativeI18nServices: I18nServices = { state, setPref };
