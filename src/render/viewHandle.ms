import { ElementHandle } from "./measure";
import { Host, HostNode, NeonNode, RefFn, TextMeasure } from "./hostTypes";
import { Style } from "./style";
import { onCleanup } from "../core/cleanup";
import { focusOf } from "./hostFocus";
import { measureTextOf } from "./hostMeasure";

export class ViewHandle extends ElementHandle {
	host: Host;
	mounted: () => boolean;

	constructor(host: Host, node: HostNode, mounted: () => boolean) {
		super(host, node, mounted);
		this.host = host;
		this.mounted = mounted;
	}

	focus(): void { this.setFocused(true); }
	blur(): void { this.setFocused(false); }

	measureText(text: string, style: Style): TextMeasure {
		if (!this.mounted()) { throw "View.measureText was called after the View unmounted"; }
		const measure = measureTextOf(this.host);
		if (measure === null) { throw "View.measureText needs a host that measures text, and this host has none"; }
		return (measure as (t: string, s: Style) => TextMeasure)(text, style);
	}

	private setFocused(focused: boolean): void {
		if (!this.mounted()) {
			when (debug) { console.warn(`View.${focused ? "focus" : "blur"} was called after the View unmounted, so it does nothing`); }
			return;
		}
		const hostFocus = focusOf(this.host);
		if (hostFocus === null) { throw "View.focus needs a host with the focus capability, and this host has none"; }
		(hostFocus as (n: HostNode, f: boolean) => void)(this.node, focused);
	}
}

export interface ViewRef {
	grab: RefFn;
	mount: (node: NeonNode) => NeonNode;
}

export function viewRef(ref: ((handle: ViewHandle) => void) | null): ViewRef | null {
	if (ref === null) { return null; }
	const user = ref as (handle: ViewHandle) => void;
	let on: Host | null = null;
	return {
		grab: (n: HostNode): void => {
			let mounted = true;
			onCleanup((): void => { mounted = false; });
			user(new ViewHandle(on as Host, n, (): boolean => mounted));
		},
		mount: (node: NeonNode): NeonNode => (host: Host, parent: HostNode, before: HostNode | null): void => {
			on = host;
			node(host, parent, before);
		},
	};
}

export function viewGrab(handle: ViewRef | null): RefFn | null {
	return handle === null ? null : (handle as ViewRef).grab;
}

export function viewMount(handle: ViewRef | null, node: NeonNode): NeonNode {
	return handle === null ? node : (handle as ViewRef).mount(node);
}

export function viewRefOf(take: ((handle: ViewHandle) => void) | null): ((handle: ViewHandle) => void) | null { return take; }
