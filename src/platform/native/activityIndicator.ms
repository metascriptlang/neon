import { registerNativeElement } from "./elements";
import { androidLibrary } from "../../../../ion/src/android";
import { niIndicatorCreate } from "./components.h";
import "../android/library";

when (ios && !neonSwiftUI) {
	@compile("../ios/activityIndicator.m", "-fobjc-arc");
	@compile("../ios/css.m", "-fobjc-arc");
	@compile("../ios/layerTracks.m", "-fobjc-arc");
} else when (android) {
	androidLibrary("../android/activityIndicator");
	@compile("../android/widgets.c");
} else when (macos && !testBuild && !neonSwiftUI) {
	import "../macos/library";
	@compile("../macos/activityIndicator.m", "-fobjc-arc");
} else when (windows && !testBuild) {
	import "../windows/library";
}

registerNativeElement("activityindicator", { create: (): Ptr<void> | null => niIndicatorCreate(), sizesItself: false });
