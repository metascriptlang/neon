import { domHost, documentBody } from "../../src/platform/browser/dom";
import { HostNode } from "../../src/render/hostTypes";
import { NeonEvent } from "../../src/render/event";
import { removeAttr, setAttr } from "../../src/render/hostAttrs";
import { addEvent } from "../../src/render/hostEvents";
import { focusOf } from "../../src/render/hostFocus";

extern class Node {
	extern getAttribute(name: cstring): string | null;
	extern remove(): void;
}

function probe(n: HostNode): Node {
	return n as unknown as Node;
}

function mount(tag: string): HostNode {
	const h = domHost();
	const el = h.createElement(tag);
	h.insertBefore(documentBody(), el, null);
	return el;
}

test "accessibilityValue, live region, hidden, modal, labelledBy and focusable map onto aria attributes and tabindex, and clear" {
	const h = domHost();
	const el = mount("view");
	setAttr(h, el, "accessibilityValue", "0,10,3,three, of ten");
	setAttr(h, el, "accessibilityLiveRegion", "none");
	setAttr(h, el, "accessibilityViewIsModal", "true");
	setAttr(h, el, "accessibilityLabelledBy", "a,b");
	setAttr(h, el, "importantForAccessibility", "no-hide-descendants");
	setAttr(h, el, "accessibilityActions", "magicTap");
	setAttr(h, el, "focusable", "true");
	const got = ["aria-valuemin", "aria-valuemax", "aria-valuenow", "aria-valuetext", "aria-live", "aria-modal", "aria-labelledby", "aria-hidden", "tabindex"]
		.map((n: string): string => `${probe(el).getAttribute(n)}`).join("|");
	assert got === "0|10|3|three, of ten|off|true|a b|true|0", got;
	assert probe(el).getAttribute("accessibilityActions") === null, "actions write no attribute";
	setAttr(h, el, "accessibilityValue", ",,,");
	assert probe(el).getAttribute("aria-valuemin") === null, "empty value fields clear";
	setAttr(h, el, "focusable", "false");
	assert probe(el).getAttribute("tabindex") === "-1", "not focusable";
	setAttr(h, el, "accessibilityElementsHidden", "false");
	assert probe(el).getAttribute("aria-hidden") === null, "elements shown";
	removeAttr(h, el, "accessibilityLabelledBy");
	removeAttr(h, el, "accessibilityValue");
	assert probe(el).getAttribute("aria-labelledby") === null && probe(el).getAttribute("aria-valuetext") === null, "removed";
	probe(el).remove();
}

test "a focusable div takes DOM focus through ViewHandle.focus" {
	const h = domHost();
	const el = mount("view");
	setAttr(h, el, "focusable", "true");
	let seen = "";
	addEvent(h, el, "onFocus", (e: NeonEvent): void => { seen += "focus;"; });
	const focus = focusOf(h);
	assert focus !== null, "the browser host advertises focus";
	if (focus !== null) { focus(el, true); }
	assert seen === "focus;", "a div with tabindex takes focus: " + seen;
	probe(el).remove();
}

test "accessibilityState maps onto aria-checked, aria-selected and aria-disabled and clears what it drops" {
	const h = domHost();
	const el = mount("view");
	setAttr(h, el, "accessibilityState", "checked,selected,disabled");
	const first = `${probe(el).getAttribute("aria-checked")} ${probe(el).getAttribute("aria-selected")} ${probe(el).getAttribute("aria-disabled")}`;
	assert first === "true true true", "first: " + first;
	setAttr(h, el, "accessibilityState", "mixed");
	const second = `${probe(el).getAttribute("aria-checked")} ${probe(el).getAttribute("aria-selected")} ${probe(el).getAttribute("aria-disabled")}`;
	assert second === "mixed null null", "second: " + second;
	removeAttr(h, el, "accessibilityState");
	assert probe(el).getAttribute("aria-checked") === null, "removed: " + (probe(el).getAttribute("aria-checked") as string);
	probe(el).remove();
}

test "a selected button is pressed, and a later role moves the state to the attribute that role reads" {
	const h = domHost();
	const el = mount("pressable");
	const read = (): string => `${probe(el).getAttribute("aria-pressed")} ${probe(el).getAttribute("aria-selected")} ${probe(el).getAttribute("role")}`;
	setAttr(h, el, "accessibilityState", "selected");
	assert read() === "true null null", "button: " + read();
	setAttr(h, el, "role", "tab");
	assert read() === "null true tab", "tab: " + read();
	setAttr(h, el, "accessibilityState", "");
	setAttr(h, el, "role", "togglebutton");
	assert read() === "false null button", "togglebutton: " + read();
	removeAttr(h, el, "role");
	assert read() === "null null null", "role removed: " + read();
	probe(el).remove();
}
