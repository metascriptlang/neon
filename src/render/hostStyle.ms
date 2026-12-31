import { Host, HostNode } from "./hostTypes";
import { Style, StyleValue } from "./style";
when (js && !server) {
	import { domSetStyle, domSetStyleProp, domSetStyleClass } from "../platform/browser/domStyle";
}

export function setStyle(host: Host, node: HostNode, style: Style): void {
	const own = host.features.setStyle;
	when (js && !server) { if (own === null) { domSetStyle(node, style); return; } }
	own(node, style);
}

export function setStylePropOf(host: Host): ((node: HostNode, name: string, value: StyleValue) => void) | null {
	const own = host.features.setStyleProp;
	when (js && !server) { if (own === null && host.features.page) { return domSetStyleProp; } }
	return own;
}

export function setStyleClassOf(host: Host): ((node: HostNode, id: string, css: string) => void) | null {
	const own = host.features.setStyleClass;
	when (js && !server) { if (own === null && host.features.page) { return domSetStyleClass; } }
	return own;
}
