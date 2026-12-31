when (js && !server) {
	import { installImage } from "../platform/browser/domImage";
}

export function imageTag(): string {
	when (js && !server) { installImage(); }
	return "image";
}
