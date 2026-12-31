import { Host, HostNode, lacks } from "./hostTypes";
import { NeonEvent } from "./event";
when (js && !server) {
	import { domAddEvent } from "../platform/browser/domEvents";
}

export function addEvent(host: Host, node: HostNode, name: string, handler: (e: NeonEvent) => void): void {
	const own = host.features.addEvent;
	when (js && !server) {
		if (own === null) {
			if (host.features.page === null) { throw lacks("addEvent"); }
			domAddEvent(node, name, handler);
			return;
		}
	}
	own(node, name, handler);
}

// Gives a handler chosen by a condition its type, which the condition's branches cannot say.
export function handlerOf(handler: ((e: NeonEvent) => void) | null): ((e: NeonEvent) => void) | null { return handler; }
export function takenBy<T, R>(take: (value: T) => R, value: T | null): T | null { return value; }
