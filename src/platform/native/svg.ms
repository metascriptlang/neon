import { registerNativeElement } from "./elements";
import { androidLibrary } from "../../../../ion/src/android";
import { niSvgCreate } from "./components.h";
import "../android/library";

when (ios && !neonSwiftUI) {
	@compile("../apple/svg.m", "-fobjc-arc");
	@compile("../ios/svg.m", "-fobjc-arc");
	@compile("../ios/layerTracks.m", "-fobjc-arc");
} else when (android) {
	androidLibrary("../android/svg");
	@compile("../android/widgets.c");
} else when (macos && !testBuild && !neonSwiftUI) {
	import "../macos/library";
	@compile("../apple/svg.m", "-fobjc-arc");
	@compile("../macos/svg.m", "-fobjc-arc");
}

registerNativeElement("svg", { create: (): Ptr<void> | null => niSvgCreate(), sizesItself: false });
