when (neonSwiftUI && !testBuild) {
	import { neonForeign } from "./components.h";
}

// A component view of UIKit's or AppKit's as the running host's node: the view itself on those two.
export function foreignView(view: Ptr<void>): Ptr<void> {
	when (neonSwiftUI && !testBuild) {
		return neonForeign(view);
	} else {
		return view;
	}
}
