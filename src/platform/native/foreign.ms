when (neonSwiftUI && !voidWatch && !testBuild) {
	import { neonForeign, neonForeignView } from "./components.h";
}

// A component view of UIKit's or AppKit's as the running host's node: the view itself on those two.
export function foreignView(view: Ptr<void>): Ptr<void> {
	when (neonSwiftUI && !voidWatch && !testBuild) {
		return neonForeign(view);
	} else {
		return view;
	}
}

// The view behind a node foreignView made.
export function platformView(node: Ptr<void>): Ptr<void> {
	when (neonSwiftUI && !voidWatch && !testBuild) {
		return neonForeignView(node);
	} else {
		return node;
	}
}
