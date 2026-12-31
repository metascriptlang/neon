import { Host, HostNode, lacks } from "./hostTypes";
import { NeonEvent } from "./event";
when (js && !server) {
	import { domAddTouch } from "../platform/browser/domTouch";
}

export function addTouch(host: Host, node: HostNode, name: string, handler: (e: NeonEvent) => void): void {
	const own = host.features.addEvent;
	when (js && !server) {
		if (own === null) {
			if (host.features.page === null) { throw lacks("addEvent"); }
			domAddTouch(node, name, handler);
			return;
		}
	}
	own(node, name, handler);
}
