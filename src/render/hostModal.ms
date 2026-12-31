when (js && !server) {
	import { installModal } from "../platform/browser/domModal";
}

export function modalTag(): string {
	when (js && !server) { installModal(); }
	return "modal";
}
