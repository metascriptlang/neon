when (js && !server) {
	import { installSvg } from "../platform/browser/domSvg";
}

export function svgTag(): string {
	when (js && !server) { installSvg(); }
	return "svg";
}
