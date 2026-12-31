import { Host, HostNode, MeasureError, MeasureRect, TextMeasure } from "./hostTypes";
import { Style } from "./style";
when (js && !server) {
	import { measureDomLayout, measureDomText, measureDomWindow } from "../platform/browser/domMeasure";
}

export function measureTextOf(host: Host): ((text: string, style: Style) => TextMeasure) | null {
	const own = host.features.measureText;
	when (js && !server) { if (own === null && host.features.page !== null) { return measureDomText; } }
	return own;
}

export function measureInWindowOf(host: Host): ((node: HostNode) => Result<MeasureRect, MeasureError>) | null {
	const own = host.features.measureInWindow;
	when (js && !server) { if (own === null && host.features.page !== null) { return measureDomWindow; } }
	return own;
}

export function measureLayoutOf(host: Host): ((node: HostNode, ancestor: HostNode) => Result<MeasureRect, MeasureError>) | null {
	const own = host.features.measureLayout;
	when (js && !server) { if (own === null && host.features.page !== null) { return measureDomLayout; } }
	return own;
}
