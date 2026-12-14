import { registerNativeElement } from "./elements";
import { androidLibrary } from "../../../../ion/src/android";
import { niModalCreate } from "./components.h";

when (ios) {
	@compile("../ios/modal.m", "-fobjc-arc");
} else when (android) {
	androidLibrary("../android/modal");
} else when (macos && !testBuild) {
	import "../macos/library";
	@compile("../macos/modal.m", "-fobjc-arc");
} else when (windows && !testBuild) {
	import "../windows/library";
}

registerNativeElement("modal", { create: (): Ptr<void> | null => niModalCreate(), sizesItself: false });
