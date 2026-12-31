when (js && !server) {
	import { installMultiline } from "../platform/browser/domMultiline";
}

export function multilineTag(): string {
	when (js && !server) { installMultiline(); }
	return "multilinetextinput";
}
