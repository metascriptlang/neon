import { registerNativeElement } from "./elements";
import { androidLibrary } from "../../../../ion/src/android";
import { niVideoCreate } from "./components.h";
import { foreignView } from "./foreign";
import "../android/library";

when (ios) {
	@compile("../ios/video.m", "-fobjc-arc");
	@compile("../ios/layerTracks.m", "-fobjc-arc");
	@passL("-framework AVFoundation");
	@passL("-framework AVKit");
	@passL("-framework CoreMedia");
} else when (android) {
	androidLibrary("../android/video");
	@compile("../android/widgets.c");
} else when (macos && !testBuild) {
	import "../macos/library";
	@compile("../macos/video.m", "-fobjc-arc");
	@passL("-framework AVFoundation");
	@passL("-framework AVKit");
	@passL("-framework CoreMedia");
}

registerNativeElement("video", { create: (): Ptr<void> | null => foreignView(niVideoCreate()), sizesItself: false });
