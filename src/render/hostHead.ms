when (js && !server) {
	import { installHeadCascade } from "../platform/browser/domHead";
}

export function titleTag(): string {
	when (js && !server) { installHeadCascade(); }
	return "title";
}

export function metaTag(): string {
	when (js && !server) { installHeadCascade(); }
	return "meta";
}
