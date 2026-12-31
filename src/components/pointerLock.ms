import { ViewHandle } from "./primitives";
import { PointerLockHost, PointerLockOptions, refusedLock, requestLock, exitLock, holdsLock } from "../render/pointerLock";
when (js) {
	import { domPointerLock } from "../platform/browser/pointerLock";
}

export { PointerLockOptions } from "../render/pointerLock";

when (js) {
	function lockOf(view: ViewHandle): PointerLockHost | null { return view.host.features.pointerLock ?? domPointerLock(); }
} else {
	function lockOf(view: ViewHandle): PointerLockHost | null { return view.host.features.pointerLock ?? null; }
}

// Until the lock ends, the cursor is hidden, x and y hold, and this View alone hears the pointer, with movementX and
// movementY. Esc, the window losing its focus and the View leaving the tree end it too: onPointerLockChange says so.
export function requestPointerLock(this view: ViewHandle, options: PointerLockOptions = {}): Promise<void> {
	if (!view.mounted()) { return refusedLock("the View is not mounted"); }
	return requestLock(lockOf(view), view.node, options);
}

export function exitPointerLock(this view: ViewHandle): void { exitLock(lockOf(view), view.node); }

export function hasPointerLock(this view: ViewHandle): boolean { return holdsLock(lockOf(view), view.node); }
