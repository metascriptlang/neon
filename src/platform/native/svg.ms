import { registerNativeElement } from "./elements";
import { androidLibrary } from "../../../../ion/src/android";
import { niSvgCreate } from "./components.h";

when (ios) {
	@compile("../ios/svg.m", "-fobjc-arc");
	@compile("../ios/layerTracks.m", "-fobjc-arc");
} else when (android) {
	androidLibrary("../android/svg");
} else when (macos && !testBuild) {
	import "../macos/library";
	@compile("../macos/svg.m", "-fobjc-arc");
}

registerNativeElement("svg", { create: (): Ptr<void> | null => niSvgCreate(), sizesItself: false });
