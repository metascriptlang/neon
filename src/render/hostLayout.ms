import { Host, HostNode, lacks } from "./hostTypes";
import { NeonEvent } from "./event";
when (js && !server) {
	import { domAddLayout } from "../platform/browser/domLayout";
}

export function addLayout(host: Host, node: HostNode, handler: (e: NeonEvent) => void): void {
	const own = host.features.addEvent;
	when (js && !server) {
		if (own === null) {
			if (host.features.page === null) { throw lacks("addEvent"); }
			domAddLayout(node, handler);
			return;
		}
	}
	own(node, "onLayout", handler);
}
