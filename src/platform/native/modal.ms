import { registerNativeElement } from "./elements";
import { androidLibrary } from "../../../../ion/src/android";
import { niModalCreate } from "./components.h";
import "../android/library";

when (ios && !neonSwiftUI) {
	@compile("../ios/modal.m", "-fobjc-arc");
} else when (android) {
	androidLibrary("../android/modal");
	@compile("../android/widgets.c");
} else when (macos && !testBuild && !neonSwiftUI) {
	import "../macos/library";
	@compile("../macos/modal.m", "-fobjc-arc");
} else when (windows && !testBuild) {
	import "../windows/library";
}

registerNativeElement("modal", { create: (): Ptr<void> | null => niModalCreate(), sizesItself: false });
