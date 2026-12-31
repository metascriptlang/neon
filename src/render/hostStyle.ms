import { Host, HostNode, lacks } from "./hostTypes";
import { Style, StyleValue } from "./style";
when (js && !server) {
	import { domSetStyle, domSetStyleProp, domSetStyleClass } from "../platform/browser/domStyle";
}

export function setStyle(host: Host, node: HostNode, style: Style): void {
	const own = host.features.setStyle;
	when (js && !server) {
		if (own === null) {
			if (host.features.page === null) { throw lacks("setStyle"); }
			domSetStyle(node, style);
			return;
		}
	}
	own(node, style);
}

export function setStylePropOf(host: Host): ((node: HostNode, name: string, value: StyleValue) => void) | null {
	const own = host.features.setStyleProp;
	when (js && !server) { if (own === null && host.features.page !== null && host.features.setStyle === null) { return domSetStyleProp; } }
	return own;
}

export function setStyleClassOf(host: Host): ((node: HostNode, id: string, css: string) => void) | null {
	const own = host.features.setStyleClass;
	when (js && !server) { if (own === null && host.features.page !== null && host.features.setStyle === null) { return domSetStyleClass; } }
	return own;
}
