import { Host, HostNode, lacks } from "./hostTypes";
import { NeonEvent } from "./event";
when (js && !server) {
	import { domAddPress } from "../platform/browser/domPress";
}

export function addPress(host: Host, node: HostNode, handler: (e: NeonEvent) => void): void {
	const own = host.features.addEvent;
	when (js && !server) {
		if (own === null) {
			if (host.features.page === null) { throw lacks("addEvent"); }
			domAddPress(node, handler);
			return;
		}
	}
	own(node, "onPress", handler);
}
