// Each prop of a component against tests/render/contract/<component>.txt, on C and JS alike. After a change that is meant,
// write the files again with RECORD=1 and read their diff.
import { View, Text, TextInput, TextInputHandle, TextSelection, Pressable, ViewHandle, AccessibilityState } from "../../src/components/primitives";
import { createSignal, Accessor } from "../../src/core/signal";
import { createMemo } from "../../src/core/memo";
import { onCleanup } from "../../src/core/cleanup";
import { MockNode, fireEvent, fireTouch, mockHost, mockNode, render } from "../../src/render/host";
import { HostNode, NeonNode } from "../../src/render/hostTypes";
import { NeonEvent } from "../../src/render/event";
import { Style } from "../../src/render/style";
import { flush } from "../../src/core/runtime";
import { everyProp } from "./contract/everyProp";
import { Step, heldTo, say, taken, traced, factsOf } from "./contract/record";

const [n, setN] = createSignal<number>(5);
const [s, setS] = createSignal<string>("a");
const [b, setB] = createSignal<boolean>(true);
const [st, setSt] = createSignal<AccessibilityState>({ selected: true });
class Pane { left: number = 0; zoom: number = 1; }
const pane = new Pane();
const plain = "plain";
const base: Style = { height: 1, color: "red" };
const noHandler: ((e: NeonEvent) => void) | null = null;
class Vm { get label(): string { return s() + "!"; } get wide(): number { return n(); } }
const vm = new Vm();
interface Given { on: (e: NeonEvent) => void; label: Accessor<string>; width: Accessor<number>; flag: Accessor<boolean>; }
function noop(e: NeonEvent): void { say("noop"); }
const given: Given = { on: noop, label: s, width: n, flag: b };

function told<T>(id: string, v: T): T { say("eval-" + id); return v; }
function made(id: string): (e: NeonEvent) => void { say("made-" + id); return (e: NeonEvent): void => { say("fired-" + id); }; }
function asking(v: boolean): (e: NeonEvent) => boolean { say("made-ask"); return (e: NeonEvent): boolean => { say("ask"); return v; }; }
function counter(): Accessor<string> {
	const [own, setOwn] = createSignal<number>(0);
	say("made-counter");
	onCleanup((): void => { say("counter-gone"); });
	return createMemo<string>((prev: string | null): string => s() + own().toString());
}

const kidNode: NeonNode = <Text>k</Text>;

interface Case { name: string; make: () => NeonNode; }

const fired = ["onPress", "onKeyDown", "onKeyUp", "onFocus", "onBlur", "onLayout", "onTextInput", "onPreedit", "onPointerDown", "onPointerMove", "onPointerUp", "onWheel", "onDrop",
	"onPointerEnter", "onPointerLeave", "onPointerLockChange", "onAccessibilityAction", "onPointerDownCapture", "onWheelCapture", "onTouchCancel", "onChangeText",
	"onSelectionChange", "onKeyPress", "onSubmitEditing"];
let clock = 0;
function everyEvent(node: MockNode): void {
	if (node.tag !== "") {
		clock += 5000;
		fireTouch(node, "onTouchStart", 1, 1, clock);
		fireTouch(node, "onTouchMove", 2, 2, clock + 5);
		fireTouch(node, "onTouchEnd", 2, 2, clock + 9);
		for (const name of fired) { fireEvent(node, name); }
	}
	for (const kid of node.children) { everyEvent(kid); }
}
const steps: Step[] = [
	{ name: "n", run: (root: MockNode): void => { pane.left = 40; pane.zoom = 2; setN(6); } },
	{ name: "s", run: (root: MockNode): void => { setS("z"); } },
	{ name: "events", run: (root: MockNode): void => { for (const kid of root.children) { everyEvent(kid); } } },
	{ name: "b", run: (root: MockNode): void => { setB(false); setSt({ busy: true }); } },
	{ name: "back", run: (root: MockNode): void => { setB(true); } },
];

function reset(): void {
	pane.left = 0;
	pane.zoom = 1;
	setN(5);
	setS("a");
	setB(true);
	setSt({ selected: true });
	flush();
}

function tracedAll(cases: Case[]): string[] {
	reset();
	const root = mockNode("root");
	const dispose = render(cases[0].make(), mockHost(), root as unknown as HostNode);
	const bare = factsOf(root);
	dispose();
	taken();
	const lines = [cases[0].name + " " + bare.join(" ")];
	for (const c of cases.slice(1)) {
		reset();
		lines.push(c.name + " " + traced(c.make, steps, bare));
	}
	return lines;
}

test "every prop of View does what is recorded" {
	const diff = heldTo("tests/render/contract/view.txt", tracedAll(everyProp(View, {
	string: { text: "x", read: s(), whole: s, call: told("v", s()), pick: b() ? "y" : "n", name: plain, getter: vm.label, member: given.label, own: counter() },
	boolean: { yes: true, no: false, read: b(), whole: b, call: told("v", b()), compare: n() > 5, member: given.flag, fixed: told("w", false) },
	number: { three: 3, half: 1.5, read: n(), whole: n, sum: n() / 2, getter: vm.wide, member: given.width },
	accessibilityRole: { button: "button", pick: b() ? "link" : "none" },
	role: { tab: "tab", pick: b() ? "cell" : "tab" },
	accessibilityState: { fixed: { busy: true }, live: { selected: b(), busy: true }, whole: st, read: st() },
	accessibilityValue: { fixed: { min: 0, max: 10, now: 1 }, live: { min: 0, max: 10, now: n() } },
	accessibilityLiveRegion: { polite: "polite", pick: b() ? "none" : "assertive" },
	importantForAccessibility: { no: "no", pick: b() ? "yes" : "no" },
	accessibilityLabelledBy: { one: "x", list: "x , y", read: s() },
	accessibilityActions: { fixed: [{ name: "a" }], live: [{ name: s() }] },
	imeRect: { fixed: { x: 1, y: 2, width: 3, height: 4 }, live: { x: n(), y: 2, width: 3, height: 4 } },
	ellipsizeMode: { head: "head", pick: b() ? "tail" : "middle" },
	cellWidth: { eight: 8, read: n() },
	cellWidths: { fixed: [1, 1] as uint8[] },
	spans: { },
	hitSlop: { four: 4, read: n(), sides: { top: n(), left: 2 } },
	android_ripple: { fixed: { color: "red" }, live: { color: "red", radius: n() } },
	style: { fixed: { width: 3, color: "red" }, live: { width: n(), opacity: n() / 10 }, plainBeside: { zIndex: n(), left: pane.left, height: 10 * pane.zoom }, half: { padding: 4, paddingTop: n() }, spread: { ...base, width: n() }, whole: base, layers: [base, { width: n() }], read: b() ? base : ({ width: 2 } as Style) },
	ref: { arrow: (v: ViewHandle): void => { say("ref"); }, list: [(v: ViewHandle): void => { say("ref1"); }, (v: ViewHandle): void => { say("ref2"); }] },
	handler: { arrow: (e: NeonEvent): void => { say("arrow"); }, bare: (): void => { say("bare"); }, name: noop, call: made("c"), member: given.on, none: noHandler },
	asks: { yes: asking(true), no: asking(false) },
	}, kidNode)));
	assert diff === "", diff;
}

test "every prop of Text does what is recorded" {
	const diff = heldTo("tests/render/contract/text.txt", tracedAll(everyProp(Text, {
	string: { text: "x", read: s(), whole: s, call: told("v", s()), pick: b() ? "y" : "n", name: plain, getter: vm.label, member: given.label, own: counter() },
	boolean: { yes: true, no: false, read: b(), whole: b, call: told("v", b()), compare: n() > 5, member: given.flag, fixed: told("w", false) },
	number: { three: 3, half: 1.5, read: n(), whole: n, sum: n() / 2, getter: vm.wide, member: given.width },
	accessibilityRole: { button: "button", pick: b() ? "link" : "none" },
	role: { tab: "tab", pick: b() ? "cell" : "tab" },
	accessibilityState: { fixed: { busy: true }, live: { selected: b(), busy: true }, whole: st, read: st() },
	accessibilityValue: { fixed: { min: 0, max: 10, now: 1 }, live: { min: 0, max: 10, now: n() } },
	accessibilityLiveRegion: { polite: "polite", pick: b() ? "none" : "assertive" },
	importantForAccessibility: { no: "no", pick: b() ? "yes" : "no" },
	accessibilityLabelledBy: { one: "x", list: "x , y", read: s() },
	accessibilityActions: { fixed: [{ name: "a" }], live: [{ name: s() }] },
	imeRect: { fixed: { x: 1, y: 2, width: 3, height: 4 }, live: { x: n(), y: 2, width: 3, height: 4 } },
	ellipsizeMode: { head: "head", pick: b() ? "tail" : "middle" },
	cellWidth: { eight: 8, read: n() },
	cellWidths: { fixed: [1, 1] as uint8[] },
	spans: { },
	hitSlop: { four: 4, read: n(), sides: { top: n(), left: 2 } },
	android_ripple: { fixed: { color: "red" }, live: { color: "red", radius: n() } },
	style: { fixed: { width: 3, color: "red" }, live: { width: n(), opacity: n() / 10 }, plainBeside: { zIndex: n(), left: pane.left, height: 10 * pane.zoom }, half: { padding: 4, paddingTop: n() }, spread: { ...base, width: n() }, whole: base, layers: [base, { width: n() }], read: b() ? base : ({ width: 2 } as Style) },
	ref: { arrow: (v: ViewHandle): void => { say("ref"); }, list: [(v: ViewHandle): void => { say("ref1"); }, (v: ViewHandle): void => { say("ref2"); }] },
	handler: { arrow: (e: NeonEvent): void => { say("arrow"); }, bare: (): void => { say("bare"); }, name: noop, call: made("c"), member: given.on, none: noHandler },
	asks: { yes: asking(true), no: asking(false) },
	}, plain)));
	assert diff === "", diff;
}

test "every prop of Pressable does what is recorded" {
	const diff = heldTo("tests/render/contract/pressable.txt", tracedAll(everyProp(Pressable, {
	string: { text: "x", read: s(), whole: s, call: told("v", s()), pick: b() ? "y" : "n", name: plain, getter: vm.label, member: given.label, own: counter() },
	boolean: { yes: true, no: false, read: b(), whole: b, call: told("v", b()), compare: n() > 5, member: given.flag, fixed: told("w", false) },
	number: { three: 3, half: 1.5, read: n(), whole: n, sum: n() / 2, getter: vm.wide, member: given.width },
	accessibilityRole: { button: "button", pick: b() ? "link" : "none" },
	role: { tab: "tab", pick: b() ? "cell" : "tab" },
	accessibilityState: { fixed: { busy: true }, live: { selected: b(), busy: true }, whole: st, read: st() },
	accessibilityValue: { fixed: { min: 0, max: 10, now: 1 }, live: { min: 0, max: 10, now: n() } },
	accessibilityLiveRegion: { polite: "polite", pick: b() ? "none" : "assertive" },
	importantForAccessibility: { no: "no", pick: b() ? "yes" : "no" },
	accessibilityLabelledBy: { one: "x", list: "x , y", read: s() },
	accessibilityActions: { fixed: [{ name: "a" }], live: [{ name: s() }] },
	imeRect: { fixed: { x: 1, y: 2, width: 3, height: 4 }, live: { x: n(), y: 2, width: 3, height: 4 } },
	ellipsizeMode: { head: "head", pick: b() ? "tail" : "middle" },
	cellWidth: { eight: 8, read: n() },
	cellWidths: { fixed: [1, 1] as uint8[] },
	spans: { },
	hitSlop: { four: 4, read: n(), sides: { top: n(), left: 2 } },
	android_ripple: { fixed: { color: "red" }, live: { color: "red", radius: n() } },
	style: { fixed: { width: 3, color: "red" }, live: { width: n(), opacity: n() / 10 }, plainBeside: { zIndex: n(), left: pane.left, height: 10 * pane.zoom }, half: { padding: 4, paddingTop: n() }, spread: { ...base, width: n() }, whole: base, layers: [base, { width: n() }], read: b() ? base : ({ width: 2 } as Style) },
	ref: { arrow: (v: ViewHandle): void => { say("ref"); }, list: [(v: ViewHandle): void => { say("ref1"); }, (v: ViewHandle): void => { say("ref2"); }] },
	handler: { arrow: (e: NeonEvent): void => { say("arrow"); }, bare: (): void => { say("bare"); }, name: noop, call: made("c"), member: given.on, none: noHandler },
	asks: { yes: asking(true), no: asking(false) },
	}, kidNode)));
	assert diff === "", diff;
}

test "every prop of TextInput does what is recorded" {
	const diff = heldTo("tests/render/contract/textInput.txt", tracedAll(everyProp(TextInput, {
	string: { text: "x", read: s(), whole: s, call: told("v", s()), pick: b() ? "y" : "n", name: plain, getter: vm.label, member: given.label, own: counter() },
	boolean: { yes: true, no: false, read: b(), whole: b, call: told("v", b()), compare: n() > 5, member: given.flag, fixed: told("w", false) },
	number: { three: 3, half: 1.5, read: n(), whole: n, sum: n() / 2, getter: vm.wide, member: given.width },
	accessibilityRole: { button: "button", pick: b() ? "link" : "none" },
	role: { tab: "tab", pick: b() ? "cell" : "tab" },
	accessibilityState: { fixed: { busy: true }, live: { selected: b(), busy: true }, whole: st, read: st() },
	accessibilityValue: { fixed: { min: 0, max: 10, now: 1 }, live: { min: 0, max: 10, now: n() } },
	accessibilityLiveRegion: { polite: "polite", pick: b() ? "none" : "assertive" },
	importantForAccessibility: { no: "no", pick: b() ? "yes" : "no" },
	accessibilityLabelledBy: { one: "x", list: "x , y", read: s() },
	accessibilityActions: { fixed: [{ name: "a" }], live: [{ name: s() }] },
	style: { fixed: { width: 3, color: "red" }, live: { width: n(), opacity: n() / 10 }, plainBeside: { zIndex: n(), left: pane.left, height: 10 * pane.zoom }, half: { padding: 4, paddingTop: n() }, spread: { ...base, width: n() }, whole: base, layers: [base, { width: n() }], read: b() ? base : ({ width: 2 } as Style) },
	handler: { arrow: (e: NeonEvent): void => { say("arrow"); }, bare: (): void => { say("bare"); }, name: noop, call: made("c"), member: given.on, none: noHandler },
	autoCapitalize: { words: "words", pick: b() ? "none" : "sentences" },
	keyboardType: { url: "url", pick: b() ? "numeric" : "default" },
	returnKeyType: { go: "go", pick: b() ? "next" : "done" },
	selection: { fixed: { start: 1 }, live: { start: 1, end: n() } },
	onChangeText: { arrow: (t: string): void => { say("text " + t); }, bare: (): void => { say("bare"); } },
	onSelectionChange: { arrow: (at: TextSelection): void => { say("selected " + at.start.toString()); } },
	ref: { arrow: (v: TextInputHandle): void => { say("ref " + v.isFocused().toString()); } },
	}, null)));
	assert diff === "", diff;
}
