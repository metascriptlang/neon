when (js && !server) {
	import { installScrollView } from "../platform/browser/domScroll";
}

export function scrollViewTag(): string {
	when (js && !server) { installScrollView(); }
	return "scrollview";
}
