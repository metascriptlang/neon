when (js && !server) {
	import { installControls } from "../platform/browser/domControls";
}

export function switchTag(): string {
	when (js && !server) { installControls(); }
	return "switch";
}

export function activityIndicatorTag(): string {
	when (js && !server) { installControls(); }
	return "activityindicator";
}
