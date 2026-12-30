import { registerNativeElement } from "./elements";
import { androidLibrary } from "../../../../ion/src/android";
import { niCameraCreate } from "./components.h";
import "../android/library";

when (ios && !neonSwiftUI) {
	@compile("../ios/camera.m", "-fobjc-arc");
	@compile("../ios/layerTracks.m", "-fobjc-arc");
	@passL("-framework AVFoundation");
} else when (android) {
	androidLibrary("../android/camera");
	@compile("../android/widgets.c");
} else when (macos && !testBuild) {
	import "../macos/library";
	@compile("../macos/camera.m", "-fobjc-arc");
	@passL("-framework AVFoundation");
}

registerNativeElement("camera", { create: (): Ptr<void> | null => niCameraCreate(), sizesItself: false });
