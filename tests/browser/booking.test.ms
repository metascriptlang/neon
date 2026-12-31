import { domHost } from "../../src/platform/browser/dom";
import { HostNode } from "../../src/render/hostTypes";
import { flush } from "../../src/core/runtime";
import { render } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { sleepAsync } from "std/core/promise";
import { BookingForm } from "../../examples/components/controls";

extern class HTMLElement {
	textContent: string;
	extern querySelector(selector: cstring): HTMLElement | null;
	extern click(): void;
	extern appendChild(child: HTMLElement): void;
	extern getAttribute(name: cstring): string | null;
	extern remove(): void;
}

extern class window {
	static extern eval(code: cstring): void;
}

extern class document {
	static body: HTMLElement;
	static extern createElement(tag: cstring): HTMLElement;
}

function labelled(root: HTMLElement, label: string): HTMLElement {
	const found = root.querySelector(`[aria-label="${label}"]`);
	if (found === null) { throw "no element labelled " + label; }
	return found as HTMLElement;
}

// A touch drag on the slider's gesture surface, its first child, far enough to reach the maximum.
function dragToEnd(label: string): void {
	window.eval(`(() => { const el = document.querySelector('[aria-label="${label}"]').firstChild; const tick = () => { const s = performance.now(); while (performance.now() - s < 2) {} }; const at = (type, x) => { tick(); return new PointerEvent(type, { bubbles: true, cancelable: true, pointerId: 7, pointerType: 'touch', clientX: x, clientY: 10 }); }; el.dispatchEvent(at('pointerdown', 10)); el.dispatchEvent(at('pointermove', 400)); el.dispatchEvent(at('pointermove', 2000)); el.dispatchEvent(at('pointerup', 2000)); })()`);
}

function shows(root: HTMLElement, text: string): boolean {
	return root.textContent.indexOf(text) >= 0;
}

extern function js(code: cstring): string from "String((0, eval)(#))";

const THUMB_PLACED = "(() => { const s = document.querySelector(`[aria-label=\"Guests\"]`).firstChild; return s.lastChild.getBoundingClientRect().left > s.getBoundingClientRect().left; })()";

async function waitFor(what: string, ready: () => boolean, ms: number): Promise<void> {
	const end = performance.now() + ms;
	while (!ready()) {
		if (performance.now() > end) { throw new Error("timed out waiting for " + what); }
		await sleepAsync(20);
	}
}

test "the booking form runs in Chrome on neon-ui controls, ARIA state and the overlay flow" {
	const mount = document.createElement("div");
	document.body.appendChild(mount);
	const dispose = render(element(<BookingForm />), domHost(), mount as unknown as HostNode);
	await waitFor("the slider to be laid out", (): boolean => js(THUMB_PLACED) === "true", 5000);
	labelled(mount, "Check-in date").click();
	flush();
	labelled(document.body, "October 24, 2026").click();
	flush();
	labelled(document.body, "OK").click();
	flush();
	dragToEnd("Guests");
	flush();
	labelled(mount, "Room type").click();
	flush();
	labelled(document.body, "Suite").click();
	flush();
	assert shows(mount, "check-in 2026-10-24 at 15:00") && shows(mount, "guests 8") && shows(mount, "room Suite"), "neon-ui controls: " + mount.textContent.substring(0, 300);
	const breakfast = labelled(mount, "Breakfast");
	assert breakfast.getAttribute("role") === "checkbox" && breakfast.getAttribute("aria-checked") === "false", "checkbox ARIA";
	breakfast.click();
	flush();
	assert breakfast.getAttribute("aria-checked") === "true" && shows(mount, "extras breakfast"), "checked";
	labelled(mount, "Cash").click();
	flush();
	assert labelled(mount, "Cash").getAttribute("aria-checked") === "true" && shows(mount, "payment cash"), "radio";
	labelled(mount, "Book").click();
	flush();
	assert shows(document.body, "Confirm booking") && !shows(mount, "Confirm booking"), "the dialog escapes the form";
	labelled(document.body, "Confirm").click();
	flush();
	assert shows(mount, "status booking"), "booking";
	await sleepAsync(1800);
	assert shows(mount, "status booked") && shows(document.body, "Booked Suite for 8 guests") && !shows(mount, "Booked Suite for 8 guests"), "snackbar";
	labelled(document.body, "Undo").click();
	flush();
	assert shows(mount, "status cancelled") && shows(document.body, "Booking cancelled"), "toast";
	dispose();
	flush();
	assert !shows(document.body, "Booking cancelled"), "owner cleanup removes the portal toast";
	mount.remove();
}
