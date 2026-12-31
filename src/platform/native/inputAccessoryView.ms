import { registerNativeElement } from "./elements";
import { niInputAccessoryViewCreate } from "./components.h";

when (ios) {
	@compile("../ios/inputAccessoryView.m", "-fobjc-arc");
	@compile("../ios/css.m", "-fobjc-arc");
}
when (neonSwiftUI && !testBuild) {
	import { neonAccessory } from "./components.h";
}

registerNativeElement("inputaccessoryview", {
	create: (): Ptr<void> | null => {
		when (neonSwiftUI && !testBuild) {
			return neonAccessory(niInputAccessoryViewCreate());
		} else {
			return niInputAccessoryViewCreate();
		}
	},
	sizesItself: false,
});
