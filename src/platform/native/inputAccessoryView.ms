import { registerNativeElement } from "./elements";
import { niInputAccessoryViewCreate } from "./components.h";

when (ios && !neonSwiftUI) {
	@compile("../ios/inputAccessoryView.m", "-fobjc-arc");
	@compile("../ios/css.m", "-fobjc-arc");
}

registerNativeElement("inputaccessoryview", { create: (): Ptr<void> | null => niInputAccessoryViewCreate(), sizesItself: false });
