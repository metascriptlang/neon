import { registerNativeElement } from "./elements";
import { androidLibrary } from "../../../../ion/src/android";
import { niSwitchCreate } from "./components.h";
import "../android/library";

when (ios && !neonSwiftUI) {
	@compile("../ios/switch.m", "-fobjc-arc");
	@compile("../ios/css.m", "-fobjc-arc");
	@compile("../ios/layerTracks.m", "-fobjc-arc");
} else when (android) {
	androidLibrary("../android/switch");
	@compile("../android/widgets.c");
} else when (macos && !testBuild && !neonSwiftUI) {
	import "../macos/library";
	@compile("../macos/switch.m", "-fobjc-arc");
} else when (windows && !testBuild) {
	import "../windows/library";
}

registerNativeElement("switch", { create: (): Ptr<void> | null => niSwitchCreate(), sizesItself: true });
