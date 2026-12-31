import { Host, HostNode } from "./hostTypes";
import { NeonEvent } from "./event";
when (js && !server) {
	import { domAddEvent } from "../platform/browser/domEvents";
}

export function addEvent(host: Host, node: HostNode, name: string, handler: (e: NeonEvent) => void): void {
	const own = host.features.addEvent;
	when (js && !server) { if (own === null) { domAddEvent(node, name, handler); return; } }
	own(node, name, handler);
}
