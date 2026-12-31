import { Host, HostNode } from "./hostTypes";
when (js && !server) {
	import { domFocus } from "../platform/browser/domFocus";
}

export function focusOf(host: Host): ((node: HostNode, focused: boolean) => void) | null {
	const own = host.features.focus;
	when (js && !server) { if (own === null && host.features.page !== null) { return domFocus; } }
	return own;
}
