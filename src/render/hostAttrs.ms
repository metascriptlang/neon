import { Host, HostNode, lacks } from "./hostTypes";
when (js && !server) {
	import { domSetAttr, domRemoveAttr } from "../platform/browser/domAttrs";
}

export function setAttr(host: Host, node: HostNode, name: string, value: string): void {
	const own = host.features.setAttr;
	when (js && !server) {
		if (own === null) {
			if (host.features.page === null) { throw lacks("setAttr"); }
			domSetAttr(node, name, value);
			return;
		}
	}
	own(node, name, value);
}

export function removeAttr(host: Host, node: HostNode, name: string): void {
	const own = host.features.removeAttr;
	when (js && !server) {
		if (own === null) {
			if (host.features.page === null) { throw lacks("removeAttr"); }
			domRemoveAttr(node, name);
			return;
		}
	}
	own(node, name);
}
