import { requestFrame } from "../../src/animation/frame";
import { domHost, documentBody } from "../../src/platform/browser/dom";
import { HostNode } from "../../src/render/hostTypes";
import { Style, emptyStyle, setStyleField } from "../../src/render/style";
import { NeonEvent, preventDefault } from "../../src/render/event";
import { bindAttr } from "../../src/render/host";
import { createSignal } from "../../src/core/signal";
import { createRoot } from "../../src/core/owner";
import { flush } from "../../src/core/runtime";
import { HOST_MOVE_CONTRACT, RECONCILE_CONTRACT, HOST_ATTR_CONTRACT, hostMoveContract, reconcileContract, hostAttrContract, HOST_PARK_CONTRACT, hostParkContract } from "../render/hostContract";
import { sleepAsync } from "std/core/promise";
import { useWindowDimensions, useColorScheme } from "../../src/render/environment";
import { removeAttr, setAttr } from "../../src/render/hostAttrs";
import { activityIndicatorTag, switchTag } from "../../src/render/hostControls";
import { addEvent } from "../../src/render/hostEvents";
import { focusOf } from "../../src/render/hostFocus";
import { imageTag } from "../../src/render/hostImage";
import { setStyle, setStyleClassOf, setStylePropOf } from "../../src/render/hostStyle";

extern class ProbeStyle {
	cssText: string;
	backgroundColor: string;
	color: string;
	width: string;
	height: string;
	padding: string;
	paddingTop: string;
	paddingLeft: string;
	flex: string;
	flexGrow: string;
	flexShrink: string;
	minWidth: string;
	marginTop: string;
	fontSize: string;
	fontWeight: string;
	textAlign: string;
	overflow: string;
	fontStyle: string;
	textDecorationLine: string;
	textDecorationStyle: string;
	letterSpacing: string;
	lineHeight: string;
	backgroundImage: string;
	clipPath: string;
	position: string;
	transition: string;
	filter: string;
	pointerEvents: string;
}

extern class ProbeClassList {
	extern contains(name: cstring): boolean;
	extern add(name: cstring): void;
}

extern class ProbeAttr {
	name: string;
	value: string;
}

extern class ProbeAttrs {
	length: number;
	extern item(i: number): ProbeAttr;
}

extern class Node {
	attributes: ProbeAttrs;
	textContent: string;
	tagName: string;
	value: string;
	checked: boolean;
	style: ProbeStyle;
	classList: ProbeClassList;
	extern getAttribute(name: cstring): string | null;
	extern click(): void;
	extern remove(): void;
}

function probe(n: HostNode): Node {
	return n as unknown as Node;
}

function styleWith(name: string, v: number | string | null): Style {
	const s = emptyStyle();
	setStyleField(s, name, v);
	return s;
}

function mount(tag: string): HostNode {
	const h = domHost();
	const el = h.createElement(tag);
	h.insertBefore(documentBody(), el, null);
	return el;
}

test "createElement + insertBefore puts a live node in the document" {
	const el = mount("view");
	assert probe(el).tagName === "DIV", "the view wire tag maps to div";
	probe(el).remove();
}

test "createText + setText writes textContent" {
	const h = domHost();
	const t = h.createText("hello");
	h.setText(t, "world");
	assert probe(t).textContent === "world", "setText replaces the text";
}

test "setAttr reaches getAttribute" {
	const h = domHost();
	const el = mount("view");
	setAttr(h, el, "data-neon", "yes");
	assert probe(el).getAttribute("data-neon") === "yes", "attribute is readable back";
	assert probe(el).getAttribute("missing") === null, "absent attribute is null";
	probe(el).remove();
}

test "setStyle writes a supported field onto the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("backgroundColor", "rgb(1, 2, 3)"));
	assert probe(el).style.backgroundColor === "rgb(1, 2, 3)", "backgroundColor lands";
	probe(el).remove();
}

test "setStyle projects a bare number as px" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("width", 120));
	assert probe(el).style.width === "120px", "120 becomes 120px";
	probe(el).remove();
}

test "setStyleClass adds the class — the channel mockHost cannot see" {
	const h = domHost();
	const el = mount("view");
	const put = setStyleClassOf(h);
	assert put !== null, "the browser host advertises a stylesheet";
	if (put !== null) { put(el, "neon-probe-cls", ".neon-probe-cls{color:rgb(9,9,9)}"); }
	assert probe(el).classList.contains("neon-probe-cls"), "class is on the node";
	probe(el).remove();
}

extern function sheetWrites(): int32 from "(() => { const s = document.querySelector('style[data-neon-sheet]'); if (!s) return -1; if (!s.neonWrites) { const n = { n: 0 }; s.neonWrites = n; const d = Object.getOwnPropertyDescriptor(Node.prototype, 'textContent'); Object.defineProperty(s, 'textContent', { get() { return d.get.call(this); }, set(v) { n.n += 1; d.set.call(this, v); } }); const sh = s.sheet; for (const k of ['insertRule', 'deleteRule']) { const f = sh[k]; sh[k] = function (...a) { n.n += 1; return f.apply(this, a); }; } } return s.neonWrites.n; })()";
extern class SheetGroup {}
extern function sheetGroup(cls: cstring): SheetGroup | null from "(c => [...document.querySelector('style[data-neon-sheet]').sheet.cssRules].find(r => r.cssText.includes('.' + c + ' ')) ?? null)(#)";
extern function sameRule(a: SheetGroup | null, b: SheetGroup | null): boolean from "((a, b) => a !== null && a === b)(#, #)";
extern function pageHash(): string from "(() => location.hash)()";
extern function colorOf(el: Node): string from "(e => getComputedStyle(e).color)(#)";

test "nodes mounting a class the sheet already holds leave the style element alone" {
	const h = domHost();
	const put = setStyleClassOf(h);
	assert put !== null, "the browser host advertises a stylesheet";
	const els: HostNode[] = [];
	if (put !== null) {
		const first = h.createElement("view");
		h.insertBefore(documentBody(), first, null);
		put(first, "neon-flush-cls", ".neon-flush-cls{color:rgb(1,2,3)}");
		els.push(first);
		assert sheetWrites() === 0, "the spy starts after the first registration";
		for (let i = 0; i < 200; i += 1) {
			const el = h.createElement("view");
			h.insertBefore(documentBody(), el, null);
			put(el, "neon-flush-cls", ".neon-flush-cls{color:rgb(1,2,3)}");
			els.push(el);
		}
	}
	const writes = sheetWrites();
	assert writes === 0, `200 more nodes with the same class rewrote the sheet ${writes} times`;
	for (const el of els) { probe(el).remove(); }
}

test "a new rule joins the sheet without reparsing the rules already in it" {
	const h = domHost();
	const put = setStyleClassOf(h);
	assert put !== null, "the browser host advertises a stylesheet";
	if (put !== null) {
		const a = mount("view");
		put(a, "neon-keep-a", ".neon-keep-a{color:rgb(1,1,1)}");
		const before = sheetGroup("neon-keep-a");
		const b = mount("view");
		put(b, "neon-keep-b", ".neon-keep-b{color:rgb(2,2,2)}");
		assert sameRule(before, sheetGroup("neon-keep-a")), "registering another rule replaced the rule objects already parsed";
		assert colorOf(probe(b)) === "rgb(2, 2, 2)", "the new rule applies";
		probe(a).remove();
		probe(b).remove();
	}
}

test "a changed rule keeps its place in the cascade" {
	const h = domHost();
	const put = setStyleClassOf(h);
	assert put !== null, "the browser host advertises a stylesheet";
	if (put !== null) {
		const both = mount("view");
		put(both, "neon-ord-a", ".neon-ord-a{color:rgb(1,1,1)}");
		const only = mount("view");
		put(only, "neon-ord-a", ".neon-ord-a{color:rgb(1,1,1)}");
		probe(both).classList.add("neon-ord-b");
		const later = mount("view");
		put(later, "neon-ord-b", ".neon-ord-b{color:rgb(2,2,2)}");
		assert colorOf(probe(both)) === "rgb(2, 2, 2)", "the later rule wins";
		put(only, "neon-ord-a", ".neon-ord-a{color:rgb(3,3,3)}");
		assert colorOf(probe(only)) === "rgb(3, 3, 3)", "the changed rule applies";
		assert colorOf(probe(both)) === "rgb(2, 2, 2)", `the changed rule moved after the later one: ${colorOf(probe(both))}`;
		probe(both).remove();
		probe(only).remove();
		probe(later).remove();
	}
}

test "addEvent: a click reaches the handler as a neon press event" {
	const h = domHost();
	const el = mount("pressable");
	let seen = 0;
	let evType = "";
	addEvent(h, el, "onPress", (e: NeonEvent): void => {
		seen = seen + 1;
		evType = e.type;
	});
	probe(el).click();
	assert seen === 1, "handler ran exactly once";
	assert evType === "press", "event keeps the neon spelling";
	probe(el).remove();
}

test "setStyleProp writes one field without clearing the rest" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("backgroundColor", "rgb(4, 5, 6)"));
	const one = setStylePropOf(h);
	assert one !== null, "the browser host advertises a partial write";
	if (one !== null) { one(el, "color", "rgb(7, 8, 9)"); }
	assert probe(el).style.color === "rgb(7, 8, 9)", "the written field lands";
	assert probe(el).style.backgroundColor === "rgb(4, 5, 6)", "the untouched field survives";
	probe(el).remove();
}


// The Style IR carries 45 CSS fields. Before 2026-09-07 the browser extern had a
// slot for 21 of them and applyCss wrote 21; the rest vanished into `_ => {}`.
// applyCss now routes every field through applyCssProp, so the static and
// per-property paths share one table and cannot drift.

test "flex reaches the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("flex", 1));
	assert probe(el).style.flexGrow === "1", "flex expands to a grow factor";
	probe(el).remove();
}

test "paddingTop reaches the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("paddingTop", 12));
	assert probe(el).style.paddingTop === "12px", "per-side padding";
	probe(el).remove();
}

test "minWidth reaches the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("minWidth", 80));
	assert probe(el).style.minWidth === "80px", "min/max sizing";
	probe(el).remove();
}

test "fontSize lands on both the static and the per-property path" {
	const h = domHost();
	const stat = mount("view");
	setStyle(h, stat, styleWith("fontSize", 20));
	assert probe(stat).style.fontSize === "20px", "static path carries fontSize";
	const dyn = mount("view");
	const one = setStylePropOf(h);
	if (one !== null) { one(dyn, "fontSize", 20); }
	assert probe(dyn).style.fontSize === "20px", "a signal-driven fontSize lands too";
	probe(stat).remove();
	probe(dyn).remove();
}

test "a shorthand is not clobbered by the longhands applyCss writes after it" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("flex", 1));
	assert probe(el).style.flexGrow === "1", "flexGrow survives";
	assert probe(el).style.flexShrink === "1", "flexShrink survives";
	probe(el).remove();
}

test "a longhand set alongside its shorthand wins" {
	const h = domHost();
	const el = mount("view");
	const s = emptyStyle();
	setStyleField(s, "padding", 4);
	setStyleField(s, "paddingTop", 20);
	setStyle(h, el, s);
	assert probe(el).style.paddingTop === "20px", "the more specific field is applied last";
	assert probe(el).style.paddingLeft === "4px", "the shorthand still covers the other sides";
	probe(el).remove();
}

test "setStyle clears a field that is no longer set" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("minWidth", 80));
	assert probe(el).style.minWidth === "80px", "first apply sets it";
	setStyle(h, el, styleWith("paddingTop", 1));
	assert probe(el).style.minWidth === "", "a re-apply drops what the new Style omits";
	probe(el).remove();
}

test "a controlled input is steered after the user types" {
	const h = domHost();
	const el = mount("textinput");
	setAttr(h, el, "value", "first");
	assert probe(el).value === "first", "the attribute seeds the field";
	probe(el).value = "typed by user";
	setAttr(h, el, "value", "second");
	assert probe(el).value === "second", "the host must write the property, not the attribute";
	probe(el).remove();
}

test "a bound value steers the input through the reactive path too" {
	const h = domHost();
	const el = mount("textinput");
	const [v, setV] = createSignal("a");
	createRoot(() => { bindAttr(h, el, "value", () => v()); });
	assert probe(el).value === "a", "the bind seeds the field";
	probe(el).value = "typed by user";
	setV("b");
	flush();
	assert probe(el).value === "b", "a changed signal overwrites what the user typed";
	probe(el).remove();
}

test "overflow reaches the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("overflow", "hidden"));
	assert probe(el).style.overflow === "hidden", "overflow is in the IR and the browser projects it";
	probe(el).remove();
}

test "fontStyle, textDecorationLine and textDecorationStyle reach the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("fontStyle", "italic"));
	assert probe(el).style.fontStyle === "italic", "fontStyle is in the IR and the browser projects it";
	setStyle(h, el, styleWith("textDecorationLine", "underline"));
	assert probe(el).style.textDecorationLine === "underline", "textDecorationLine is in the IR and the browser projects it";
	setStyle(h, el, styleWith("textDecorationStyle", "wavy"));
	assert probe(el).style.textDecorationStyle === "wavy", "textDecorationStyle is in the IR and the browser projects it";
	probe(el).remove();
}

test "letterSpacing and lineHeight reach the element as pixel lengths" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("letterSpacing", 2.5));
	assert probe(el).style.letterSpacing === "2.5px", probe(el).style.letterSpacing;
	setStyle(h, el, styleWith("lineHeight", 66));
	assert probe(el).style.lineHeight === "66px", probe(el).style.lineHeight;
	probe(el).remove();
}

test "a numeric fontWeight reaches the element unchanged" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("fontWeight", "500"));
	assert probe(el).style.fontWeight === "500", probe(el).style.fontWeight;
	probe(el).remove();
}

test "backgroundImage reaches the element with every layer" {
	const h = domHost();
	const el = mount("view");
	const layers = "linear-gradient(rgb(1, 2, 3), rgb(4, 5, 6)), linear-gradient(rgb(7, 8, 9), rgb(1, 1, 1))";
	setStyle(h, el, styleWith("backgroundImage", layers));
	assert probe(el).style.backgroundImage === layers, probe(el).style.backgroundImage;
	probe(el).remove();
}

test "transition reaches the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("transition", "opacity 0.6s ease"));
	assert probe(el).style.transition === "opacity 0.6s", probe(el).style.transition;
	probe(el).remove();
}

test "filter reaches the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("filter", "invert(1)"));
	assert probe(el).style.filter === "invert(1)", probe(el).style.filter;
	probe(el).remove();
}

test "pointerEvents reaches the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("pointerEvents", "none"));
	assert probe(el).style.pointerEvents === "none", probe(el).style.pointerEvents;
	probe(el).remove();
}

test "position fixed reaches the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("position", "fixed"));
	assert probe(el).style.position === "fixed", probe(el).style.position;
	probe(el).remove();
}

test "position sticky reaches the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("position", "sticky"));
	assert probe(el).style.position === "sticky", probe(el).style.position;
	probe(el).remove();
}

test "the React Native layout aliases reach the element as their logical CSS properties" {
	const h = domHost();
	const el = mount("view");
	const s = emptyStyle();
	s.marginHorizontal = 5;
	s.paddingVertical = 6;
	s.start = 7;
	s.borderTopStartRadius = 8;
	s.borderStyle = "dashed";
	setStyle(h, el, s);
	const text = probe(el).style.cssText;
	for (const want of ["margin-inline: 5px", "padding-block: 6px", "inset-inline-start: 7px", "border-start-start-radius: 8px", "border-style: dashed"]) {
		assert text.includes(want), want + " in " + text;
	}
	probe(el).remove();
}

test "overflow clip and the per-axis overflows reach the element" {
	const h = domHost();
	const el = mount("view");
	const s = emptyStyle();
	s.overflow = "clip";
	s.overflowY = "auto";
	setStyle(h, el, s);
	assert probe(el).style.cssText.includes("overflow: clip auto"), probe(el).style.cssText;
	probe(el).remove();
}

test "clipPath reaches the element" {
	const h = domHost();
	const el = mount("view");
	setStyle(h, el, styleWith("clipPath", "polygon(0px 0px, 100% 0px, 100% 100%)"));
	assert probe(el).style.clipPath === "polygon(0px 0px, 100% 0px, 100% 100%)", probe(el).style.clipPath;
	probe(el).remove();
}

test "the DOM defines the host move contract" {
	const got = hostMoveContract(domHost());
	assert got === HOST_MOVE_CONTRACT, got;
}

test "the DOM keeps the park contract" {
	const got = hostParkContract(domHost());
	assert got === HOST_PARK_CONTRACT, got;
}

test "reconcileArrays keeps its contract on the DOM" {
	const got = reconcileContract(domHost());
	assert got === RECONCILE_CONTRACT, got;
}


function domAttrs(n: HostNode): string {
	const list = probe(n).attributes;
	let out = "";
	for (let i = 0; i < list.length; i += 1) {
		const hostBase = list.item(i).name === "class" && list.item(i).value === "neon-view";
		if (!hostBase) { out = out + (out === "" ? "" : ",") + list.item(i).name + "=" + list.item(i).value; }
	}
	return out === "" ? "_" : out;
}

test "the DOM host keeps its own attribute contract" {
	const got = hostAttrContract(domHost(), domAttrs);
	assert got === HOST_ATTR_CONTRACT, got;
}

test "removing value clears a controlled input the user typed into" {
	const h = domHost();
	const el = mount("textinput");
	setAttr(h, el, "value", "first");
	probe(el).value = "typed by user";
	removeAttr(h, el, "value");
	assert probe(el).value === "", "the field empties like Solid's value = null";
	assert probe(el).getAttribute("value") === null, "the attribute is gone too";
	probe(el).remove();
}

test "a bound value that turns null empties the input" {
	const h = domHost();
	const el = mount("textinput");
	const [v, setV] = createSignal<string | null>("a");
	createRoot(() => { bindAttr(h, el, "value", () => v()); });
	probe(el).value = "typed by user";
	setV(null);
	flush();
	assert probe(el).value === "", "null clears the field";
	setV("b");
	flush();
	assert probe(el).value === "b", "a later value writes again";
	probe(el).remove();
}

extern class window {
	static extern eval(code: cstring): void;
}

test "a real KeyboardEvent reaches the handler with React Native's key fields" {
	const h = domHost();
	const el = mount("view");
	setAttr(h, el, "id", "neon-key-probe");
	let seen = "";
	addEvent(h, el, "onKeyDown", (e: NeonEvent): void => {
		seen = `${e.type} ${e.key} ${e.code} alt=${e.altKey} ctrl=${e.ctrlKey} meta=${e.metaKey} shift=${e.shiftKey} repeat=${e.repeat} composing=${e.isComposing}`;
	});
	window.eval("document.getElementById('neon-key-probe').dispatchEvent(new KeyboardEvent('keydown', { key: 'A', code: 'KeyA', shiftKey: true, ctrlKey: true, repeat: true, isComposing: true }))");
	assert seen === "keydown A KeyA alt=false ctrl=true meta=false shift=true repeat=true composing=true", "fields: " + seen;
	probe(el).remove();
}

extern class LayoutObserverProbe {
	observed: int32;
	removed: int32;
	removedId: string;
	live: int32;
	disconnected: int32;
	shared: boolean;
	extern restore(): void;
}
extern function watchLayoutObservers(): LayoutObserverProbe from
	"(() => { const p = ResizeObserver.prototype; const observe = p.observe, unobserve = p.unobserve, disconnect = p.disconnect; const targets = new Set(); let owner; const s = { observed: 0, removed: 0, removedId: '', live: 0, disconnected: 0, shared: true, restore() { p.observe = observe; p.unobserve = unobserve; p.disconnect = disconnect; } }; p.observe = function(target, options) { if (target.id.startsWith('neon-layout-cleanup-')) { s.observed++; if (owner && owner !== this) s.shared = false; owner = this; targets.add(target); s.live = targets.size; } return observe.call(this, target, options); }; p.unobserve = function(target) { if (targets.delete(target)) { s.removed++; s.removedId = target.id; s.live = targets.size; } return unobserve.call(this, target); }; p.disconnect = function() { if (this === owner) { s.disconnected++; targets.clear(); s.live = 0; } return disconnect.call(this); }; return s; })()";

test "layout cleanup unobserves each node without stopping its live sibling" {
	const watched = watchLayoutObservers();
	const h = domHost();
	const parent = documentBody();
	const first = h.createElement("view");
	const second = h.createElement("view");
	setAttr(h, first, "id", "neon-layout-cleanup-first");
	setAttr(h, second, "id", "neon-layout-cleanup-second");
	setStyle(h, first, styleWith("height", 40));
	setStyle(h, second, styleWith("height", 40));
	h.append(parent, first);
	h.append(parent, second);
	let firstCalls = 0;
	let secondCalls = 0;
	const dispose = createRoot((stop) => {
		addEvent(h, first, "onLayout", (e: NeonEvent): void => { firstCalls += 1; });
		addEvent(h, second, "onLayout", (e: NeonEvent): void => { secondCalls += 1; });
		return stop;
	});
	try {
		await sleepAsync(100);
		assert watched.observed === 2 && watched.shared;
		assert watched.live === 2;
		assert firstCalls === 1 && secondCalls === 1;
		h.removeChild(parent, first);
		assert watched.removed === 1 && watched.live === 1;
		assert watched.removedId === "neon-layout-cleanup-first";
		assert watched.disconnected === 0;
		await sleepAsync(100);
		const before = secondCalls;
		probe(first).style.height = "80px";
		probe(second).style.height = "80px";
		await sleepAsync(100);
		assert firstCalls === 1;
		assert secondCalls > before;
		h.removeChild(parent, second);
		assert watched.removed === 2 && watched.live === 0;
		assert watched.removedId === "neon-layout-cleanup-second";
	} finally {
		dispose();
		probe(first).remove();
		probe(second).remove();
		watched.restore();
	}
}

test "onLayout reports the frame relative to the parent, and again when it changes" {
	const h = domHost();
	const outer = mount("view");
	setStyle(h, outer, styleWith("paddingTop", 10));
	const el = h.createElement("view");
	setStyle(h, el, styleWith("height", 40));
	h.insertBefore(outer, el, null);
	let got = "";
	addEvent(h, el, "onLayout", (e: NeonEvent): void => { got += `${e.type} ${e.y} ${e.height};`; });
	await sleepAsync(100);
	assert got === "layout 10 40;", "after mount: " + got;
	setStyle(h, el, styleWith("height", 60));
	await sleepAsync(100);
	assert got === "layout 10 40;layout 10 60;", "after a resize: " + got;
	probe(outer).remove();
}

test "onLayout after a resize the host did not make runs in the frame that laid it out, before the next animation frame" {
	const h = domHost();
	const outer = mount("view");
	const el = h.createElement("view");
	setAttr(h, el, "id", "neon-layout-probe");
	setStyle(h, el, styleWith("height", 40));
	h.insertBefore(outer, el, null);
	const log: string[] = [];
	addEvent(h, el, "onLayout", (e: NeonEvent): void => { log.push(`layout ${e.height}`); });
	await sleepAsync(100);
	assert log.join("|") === "layout 40", "after mount: " + log.join("|");
	requestFrame((time: number): void => {
		window.eval("document.getElementById('neon-layout-probe').style.height = '60px'");
		requestFrame((next: number): void => { log.push("next frame"); });
	});
	await sleepAsync(100);
	assert log.join("|") === "layout 40|layout 60|next frame", "order: " + log.join("|");
	probe(outer).remove();
}

test "disposed DOM listeners cannot mutate state through retained detached nodes" {
	const h = domHost();
	const parent = documentBody();
	let count = 0;
	for (let cycle = 0; cycle < 3; cycle += 1) {
		const el = h.createElement("pressable");
		setAttr(h, el, "id", "neon-listener-cleanup");
		h.append(parent, el);
		const dispose = createRoot((dispose) => {
			addEvent(h, el, "onPress", (e: NeonEvent): void => { count += 1; });
			return dispose;
		});
		window.eval("window.neonRetiredListenerNode = document.getElementById('neon-listener-cleanup'); window.neonRetiredListenerNode.click()");
		assert count === cycle + 1, "the current listener runs once";
		dispose();
		h.removeChild(parent, el);
		window.eval("window.neonRetiredListenerNode.click(); delete window.neonRetiredListenerNode");
		assert count === cycle + 1, "a detached node cannot run its disposed listener";
	}
}

test "listeners added with no owner attach and are released by removeChild" {
	const h = domHost();
	const parent = documentBody();
	let presses = 0;
	const el = h.createElement("pressable");
	setAttr(h, el, "id", "neon-ownerless-listener");
	h.append(parent, el);
	addEvent(h, el, "onPress", (e: NeonEvent): void => { presses += 1; });
	window.eval("document.getElementById('neon-ownerless-listener').click()");
	assert presses === 1, "an ownerless press listener attaches";
	window.eval("window.neonOwnerlessNode = document.getElementById('neon-ownerless-listener')");
	h.removeChild(parent, el);
	window.eval("window.neonOwnerlessNode.click(); delete window.neonOwnerlessNode");
	assert presses === 1, "removeChild removes the ownerless listener";
}

test "onLayout keeps logical parent coordinates and dimensions under inversions and scale" {
	const h = domHost();
	const outer = mount("view");
	setStyle(h, outer, { paddingTop: 10, transform: "scaleY(-1)" });
	const el = h.createElement("view");
	setStyle(h, el, { height: 40, width: 80, transform: "scale(2)" });
	h.insertBefore(outer, el, null);
	let got = "";
	addEvent(h, el, "onLayout", (e: NeonEvent): void => { got = `${e.x} ${e.y} ${e.width} ${e.height}`; });
	await sleepAsync(100);
	assert got === "0 10 80 40", "logical frame, not the transformed bounding rectangle: " + got;
	probe(outer).remove();
}

test "onLayout follows a retained node moved between siblings without resizing it" {
	const h = domHost();
	const outer = mount("view");
	setStyle(h, outer, { height: 40 });
	const first = h.createElement("view");
	const second = h.createElement("view");
	setStyle(h, first, { height: 20 });
	setStyle(h, second, { height: 20 });
	h.insertBefore(outer, first, null);
	h.insertBefore(outer, second, null);
	let positions = "";
	addEvent(h, second, "onLayout", (e: NeonEvent): void => { positions += `${e.y};`; });
	await sleepAsync(100);
	assert positions === "20;", positions;
	h.insertBefore(outer, second, first);
	await sleepAsync(100);
	assert positions === "20;0;", "same node and size, new logical position: " + positions;
	probe(outer).remove();
}

test "RN TextInput and accessibility props map onto input and ARIA attributes" {
	const h = domHost();
	const el = mount("textinput");
	setAttr(h, el, "placeholder", "Email");
	setAttr(h, el, "keyboardType", "email-address");
	setAttr(h, el, "returnKeyType", "next");
	setAttr(h, el, "secureTextEntry", "true");
	setAttr(h, el, "editable", "false");
	setAttr(h, el, "maxLength", "12");
	setAttr(h, el, "accessibilityLabel", "Email address");
	setAttr(h, el, "accessibilityRole", "search");
	const got = `${probe(el).getAttribute("placeholder")} ${probe(el).getAttribute("inputmode")} ${probe(el).getAttribute("enterkeyhint")} ${probe(el).getAttribute("type")} ${probe(el).getAttribute("readonly") !== null} ${probe(el).getAttribute("maxlength")} ${probe(el).getAttribute("aria-label")} ${probe(el).getAttribute("role")}`;
	assert got === "Email email next password true 12 Email address search", "attributes: " + got;
	removeAttr(h, el, "accessibilityLabel");
	assert probe(el).getAttribute("aria-label") === null, "removing the RN name removes the ARIA attribute";
	setAttr(h, el, "editable", "true");
	assert probe(el).getAttribute("readonly") === null, "editable again";
	probe(el).remove();
	const header = mount("text");
	setAttr(h, header, "accessibilityRole", "header");
	assert probe(header).getAttribute("role") === "heading", "header becomes an ARIA heading";
	probe(header).remove();
}

test "Enter submits a TextInput with its value, and the focus capability moves the DOM focus" {
	const h = domHost();
	const el = mount("textinput");
	setAttr(h, el, "id", "neon-submit-probe");
	let seen = "";
	addEvent(h, el, "onSubmitEditing", (e: NeonEvent): void => { seen += `${e.type} ${e.value};`; });
	addEvent(h, el, "onFocus", (e: NeonEvent): void => { seen += "focus;"; });
	addEvent(h, el, "onBlur", (e: NeonEvent): void => { seen += "blur;"; });
	probe(el).value = "neon";
	window.eval("document.getElementById('neon-submit-probe').dispatchEvent(new KeyboardEvent('keydown', { key: 'a' }))");
	window.eval("document.getElementById('neon-submit-probe').dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter' }))");
	const focus = focusOf(h);
	assert focus !== null, "the browser host advertises focus";
	if (focus !== null) {
		focus(el, true);
		focus(el, false);
	}
	assert seen === "submitediting neon;focus;blur;", "events: " + seen;
	probe(el).remove();
}

test "a key whose onKeyDown prevents its default is kept from the page and submits nothing, and the node around hears that" {
	const h = domHost();
	const around = mount("view");
	const el = h.createElement("textinput");
	h.append(around, el);
	setAttr(h, el, "id", "neon-prevent-probe");
	let seen = "";
	addEvent(h, el, "onKeyDown", (e: NeonEvent): void => { if (e.key !== "a") { e.preventDefault(); } });
	addEvent(h, el, "onSubmitEditing", (e: NeonEvent): void => { seen += "submitted;"; });
	addEvent(h, around, "onKeyDown", (e: NeonEvent): void => { seen += `${e.key} ${e.defaultPrevented};`; });
	window.eval("{ const el = document.getElementById('neon-prevent-probe'); el.title = ['a', 'b', 'Enter'].map((key) => el.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true }))).join(' '); }");
	const page = probe(el).getAttribute("title");
	assert page === "true false false" && seen === "a false;b true;Enter true;", `${page} ${seen}`;
	probe(around).remove();
}

test "an event a handler stops reaches no view around it, and the touch it belongs to still begins, moves and ends for all of them" {
	const h = domHost();
	const link = h.createElement("a");
	h.append(documentBody(), link);
	setAttr(h, link, "href", "#neon-followed");
	const around = h.createElement("view");
	h.append(link, around);
	const el = h.createElement("view");
	h.append(around, el);
	setAttr(h, el, "id", "neon-stop-probe");
	let seen = "";
	let stops = true;
	for (const name of ["onKeyDown", "onPointerDown", "onPointerMove", "onPointerUp", "onClick"]) {
		addEvent(h, el, name, (e: NeonEvent): void => { seen += `${e.type};`; if (stops) { e.stopPropagation(); } });
		addEvent(h, around, name, (e: NeonEvent): void => { seen += `around ${e.type};`; });
	}
	for (const node of [el, around]) {
		for (const name of ["onTouchStart", "onTouchMove", "onTouchEnd"]) {
			addEvent(h, node, name, (e: NeonEvent): void => { seen += `${node === el ? "" : "around "}${e.type};`; });
		}
	}
	const said = (type: string, made: string): string => {
		seen = "";
		window.eval(`document.getElementById('neon-stop-probe').dispatchEvent(new ${made}('${type}', { key: 'a', bubbles: true, cancelable: true, composed: true }))`);
		return seen;
	};
	const key = said("keydown", "KeyboardEvent");
	const down = said("pointerdown", "PointerEvent");
	const move = said("pointermove", "PointerEvent");
	const up = said("pointerup", "PointerEvent");
	const click = said("click", "MouseEvent");
	assert `${key} ${click}` === "keydown; click;", `${key} ${click}`;
	assert `${down} ${move} ${up}` === "pointerdown;touchstart;around touchstart; pointermove;touchmove;around touchmove; pointerup;touchend;around touchend;", `${down} ${move} ${up}`;
	assert pageHash() !== "#neon-followed", "a stopped click follows no link around it";
	stops = false;
	const heard = `${said("keydown", "KeyboardEvent")} ${said("pointerdown", "PointerEvent")} ${said("click", "MouseEvent")}`;
	assert heard === "keydown;around keydown; pointerdown;around pointerdown;touchstart;around touchstart; click;around click;", heard;
	assert pageHash() === "#neon-followed", "one let through does";
	window.eval("history.replaceState(null, '', location.pathname + location.search)");
	probe(link).remove();
}

test "Switch is a role=switch checkbox whose change reports the new value and then returns to the controlled one" {
	const h = domHost();
	const el = mount(switchTag());
	setAttr(h, el, "id", "neon-switch-probe");
	setAttr(h, el, "value", "false");
	let seen = "";
	addEvent(h, el, "onValueChange", (e: NeonEvent): void => { seen += `${e.type} ${e.value};`; });
	probe(el).click();
	const shape = `${probe(el).tagName} ${probe(el).getAttribute("type")} ${probe(el).getAttribute("role")}`;
	assert shape === "INPUT checkbox switch", "shape: " + shape;
	assert seen === "valuechange true;", "event: " + seen;
	assert !probe(el).checked, "an unchanged value prop pulls the checkbox back";
	setAttr(h, el, "value", "true");
	assert probe(el).checked, "a new value prop checks it";
	probe(el).remove();
}

test "ActivityIndicator and Image map onto a spinner element and an img with load and error events" {
	const h = domHost();
	const spinner = mount(activityIndicatorTag());
	setAttr(h, spinner, "animating", "false");
	assert probe(spinner).getAttribute("data-animating") === "false", "animating attribute";
	probe(spinner).remove();
	const img = mount(imageTag());
	const [seen, setSeen] = createSignal("");
	addEvent(h, img, "onLoad", (e: NeonEvent): void => { setSeen(seen() + `load ${e.width}x${e.height};`); });
	addEvent(h, img, "onError", (e: NeonEvent): void => { setSeen(seen() + "error;"); });
	setAttr(h, img, "resizeMode", "contain");
	setAttr(h, img, "source", "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7");
	await sleepAsync(200);
	setAttr(h, img, "source", "data:image/png;base64,bm90IGFuIGltYWdl");
	await sleepAsync(200);
	assert `${probe(img).tagName} ${probe(img).getAttribute("data-resize")}` === "IMG contain", "img shape";
	assert seen() === "load 1x1;error;", "events: " + seen();
	probe(img).remove();
}

test "the DOM host publishes the window size and the preferred color scheme" {
	const h = domHost();
	const dims = useWindowDimensions();
	const scheme = useColorScheme();
	assert dims().width > 0 && dims().height > 0, "window size published: " + `${dims().width}x${dims().height}`;
	assert scheme() === "light" || scheme() === "dark", "a scheme is published";
}
