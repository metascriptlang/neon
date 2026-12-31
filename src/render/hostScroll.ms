import { Host, HostNode } from "./hostTypes";
when (js && !server) {
	import { domScrollTo } from "../platform/browser/domScrollTo";
}

export function scrollToOf(host: Host): ((node: HostNode, x: number, y: number, animated: boolean) => void) | null {
	const own = host.features.scrollTo;
	when (js && !server) { if (own === null && host.features.page !== null) { return domScrollTo; } }
	return own;
}
