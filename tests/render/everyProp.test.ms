// Each prop of a component against tests/render/contract/<component>.txt, on C and JS alike. After a change that is meant,
// write the files again with RECORD=1 and read their diff.
import { View, Text, TextInput, TextInputHandle, TextSelection, Pressable, ScrollView, ScrollViewHandle, ViewHandle, AccessibilityState } from "../../src/components/primitives";
import { ActivityIndicator } from "../../src/components/activityIndicator";
import { Image, ImageSource } from "../../src/components/image";
import { Switch } from "../../src/components/switch";
import { createSignal, Accessor } from "../../src/core/signal";
import { createMemo } from "../../src/core/memo";
import { onCleanup } from "../../src/core/cleanup";
import { MockNode, fireEvent, fireEventWith, fireTouch, mockHost, mockNode, render } from "../../src/render/host";
import { HostNode, NeonNode } from "../../src/render/hostTypes";
import { NeonEvent, neonEvent } from "../../src/render/event";
import { sleepAsync } from "std/core/promise";
import { Style } from "../../src/render/style";
import { flush } from "../../src/core/runtime";
import { everyProp } from "./contract/everyProp";
import { FakeServices } from "../api/fakeServices";
import { Step, changed, heldTo, say, taken, traced, factsOf } from "./contract/record";

const [n, setN] = createSignal<number>(5);
const [s, setS] = createSignal<string>("a");
const [b, setB] = createSignal<boolean>(true);
const [st, setSt] = createSignal<AccessibilityState>({ selected: true });
class Pane { left: number = 0; zoom: number = 1; }
const pane = new Pane();
const [src, setSrc] = createSignal<ImageSource>({ uri: "a" });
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
interface Played { name: string; steps: Step[]; make: () => NeonNode; }

const fired = ["onPress", "onKeyDown", "onKeyUp", "onFocus", "onBlur", "onLayout", "onTextInput", "onPreedit", "onPointerDown", "onPointerMove", "onPointerUp", "onWheel", "onDrop",
	"onPointerEnter", "onPointerLeave", "onPointerLockChange", "onAccessibilityAction", "onPointerDownCapture", "onPointerMoveCapture", "onPointerUpCapture", "onWheelCapture", "onTouchCancel", "onChangeText",
	"onSelectionChange", "onKeyPress", "onSubmitEditing", "onValueChange", "onLoad", "onError", "onScroll", "onScrollBeginDrag", "onScrollEndDrag",
	"onMomentumScrollBegin", "onMomentumScrollEnd", "onRefresh"];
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
	{ name: "s", run: (root: MockNode): void => { setS("z"); setSrc({ uri: "z" }); } },
	{ name: "events", run: (root: MockNode): void => { for (const kid of root.children) { everyEvent(kid); } } },
	{ name: "b", run: (root: MockNode): void => { setB(false); setSt({ busy: true }); } },
	{ name: "back", run: (root: MockNode): void => { setB(true); } },
];

function reset(): void {
	pane.left = 0;
	pane.zoom = 1;
	setN(5);
	setS("a");
	setSrc({ uri: "a" });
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

function playedAll(cases: Played[]): string[] {
	const lines: string[] = [];
	for (const c of cases) {
		reset();
		lines.push(c.name + " " + traced(c.make, c.steps, []));
	}
	return lines;
}

test "every prop of View does what is recorded" {
	const together: Case[] = [
		{ name: "View.responder", make: (): NeonNode => <View onStartShouldSetResponderCapture={(e: NeonEvent): boolean => { say("start-capture"); return false; }} onStartShouldSetResponder={(e: NeonEvent): boolean => { say("start"); return true; }}
			onMoveShouldSetResponderCapture={(e: NeonEvent): boolean => { say("move-capture"); return false; }} onMoveShouldSetResponder={(e: NeonEvent): boolean => { say("move-asks"); return false; }}
			onResponderGrant={(e: NeonEvent): boolean => { say("grant"); return true; }} onResponderReject={(e: NeonEvent): void => { say("reject"); }} onResponderStart={(e: NeonEvent): void => { say("responder-start"); }}
			onResponderMove={(e: NeonEvent): void => { say("responder-move"); }} onResponderEnd={(e: NeonEvent): void => { say("responder-end"); }} onResponderRelease={(e: NeonEvent): void => { say("release"); }}
			onResponderTerminate={(e: NeonEvent): void => { say("terminate"); }} onResponderTerminationRequest={(e: NeonEvent): boolean => { say("may-terminate"); return true; }}
			onTouchStart={(e: NeonEvent): void => { say("touch"); }} onTouchEnd={(e: NeonEvent): void => { say("touch-end"); }}><Text>k</Text></View> },
		{ name: "View.responderAround", make: (): NeonNode => <View onMoveShouldSetResponder={(e: NeonEvent): boolean => { say("outer-move"); return true; }} onResponderGrant={(e: NeonEvent): boolean => { say("outer-grant"); return true; }} onResponderRelease={(e: NeonEvent): void => { say("outer-release"); }}>
			<View onStartShouldSetResponder={(e: NeonEvent): boolean => { say("inner-start"); return true; }} onResponderTerminationRequest={(e: NeonEvent): boolean => { say("inner-yields"); return b(); }} onResponderTerminate={(e: NeonEvent): void => { say("inner-gone"); }} /></View> },
		{ name: "View.focusableAndTab", make: (): NeonNode => <View focusable={b()} tabIndex={b() ? 0 : -1} accessibilityLabel={s()} /> },
	];
	const single: Case[] = everyProp(View, {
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
	imeRect: { fixed: { x: 1, y: 2, width: 3, height: 4 }, live: { x: n(), y: 2, width: 3, height: 4 }, sometimes: b() ? { x: 1, y: 2, width: 3, height: 4 } : null, absent: null },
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
	}, kidNode);
	const diff = heldTo("tests/render/contract/view.txt", tracedAll(single.concat(together)));
	assert diff === "", diff;
}

test "every prop of Text does what is recorded" {
	const alone: Case[] = [
		{ name: "Text.spansAlone.fixed", make: (): NeonNode => <Text spans={[{ text: "a" }, { text: "b", style: { color: "red" } }]} /> },
		{ name: "Text.spansAlone.live", make: (): NeonNode => <Text spans={[{ text: s(), onPress: (e: NeonEvent): void => { say("span"); } }, { text: plain }]} /> },
		{ name: "Text.cells", make: (): NeonNode => <Text cellWidth={n()} cellWidths={[1, 1] as uint8[]}>ab</Text> },
	];
	const single: Case[] = everyProp(Text, {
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
	spans: { fixed: [{ text: "a" }, { text: "b", style: { color: "red" } }], live: [{ text: s(), onPress: (e: NeonEvent): void => { say("span"); } }] },
	hitSlop: { four: 4, read: n(), sides: { top: n(), left: 2 } },
	android_ripple: { fixed: { color: "red" }, live: { color: "red", radius: n() } },
	style: { fixed: { width: 3, color: "red" }, live: { width: n(), opacity: n() / 10 }, plainBeside: { zIndex: n(), left: pane.left, height: 10 * pane.zoom }, half: { padding: 4, paddingTop: n() }, spread: { ...base, width: n() }, whole: base, layers: [base, { width: n() }], read: b() ? base : ({ width: 2 } as Style) },
	ref: { arrow: (v: ViewHandle): void => { say("ref"); }, list: [(v: ViewHandle): void => { say("ref1"); }, (v: ViewHandle): void => { say("ref2"); }] },
	handler: { arrow: (e: NeonEvent): void => { say("arrow"); }, bare: (): void => { say("bare"); }, name: noop, call: made("c"), member: given.on, none: noHandler },
	asks: { yes: asking(true), no: asking(false) },
	}, plain);
	const diff = heldTo("tests/render/contract/text.txt", tracedAll(single.concat(alone)));
	assert diff === "", diff;
}

const loud = (id: string): ((e: NeonEvent) => void) => (e: NeonEvent): void => { say(id); };
function hand(name: string, x: number, y: number): (root: MockNode) => void {
	return (root: MockNode): void => {
		clock += 10;
		fireTouch(pressed(root), name, x, y, clock);
	};
}
function pressed(root: MockNode): MockNode { return root.children[0].children[0]; }
function over(name: string): (root: MockNode) => void { return (root: MockNode): void => { fireEvent(pressed(root), name); }; }

// A press out waits out RN's 130 ms and a long press its delay, so each step is followed by a real wait.
interface Beat { name: string; wait: number; run: (root: MockNode) => void; }
const beats: Beat[] = [
	{ name: "over", wait: 0, run: over("onPointerEnter") },
	{ name: "down", wait: 0, run: hand("onTouchStart", 1, 1) },
	{ name: "up", wait: 200, run: hand("onTouchEnd", 1, 1) },
	{ name: "down", wait: 240, run: hand("onTouchStart", 1, 1) },
	{ name: "up after the delay", wait: 200, run: hand("onTouchEnd", 1, 1) },
	{ name: "down", wait: 0, run: hand("onTouchStart", 1, 1) },
	{ name: "drag, which the parent asks for", wait: 200, run: hand("onTouchMove", 3, 90) },
	{ name: "up", wait: 0, run: hand("onTouchEnd", 3, 90) },
	{ name: "off", wait: 0, run: (root: MockNode): void => { setB(false); } },
	{ name: "down", wait: 0, run: hand("onTouchStart", 1, 1) },
	{ name: "drag, which the parent asks for", wait: 200, run: hand("onTouchMove", 3, 90) },
	{ name: "up", wait: 0, run: hand("onTouchEnd", 3, 90) },
	{ name: "action", wait: 0, run: over("onAccessibilityAction") },
	{ name: "out", wait: 0, run: over("onPointerLeave") },
];
let was: string[] = [];
let heard: string[] = [];
async function gesture(c: Case): Promise<string> {
	reset();
	taken();
	const root = mockNode("root");
	const dispose = render(<View onMoveShouldSetResponderCapture={(e: NeonEvent): boolean => { say("parent asks"); return true; }} onResponderReject={loud("parent refused")}>{c.make()}</View>, mockHost(), root as unknown as HostNode);
	was = factsOf(root);
	heard = [c.name + " " + taken().concat(was).join(" ")];
	for (const beat of beats) {
		beat.run(root);
		flush();
		if (beat.wait > 0) {
			await sleepAsync(beat.wait);
			flush();
		}
		const now = factsOf(root);
		heard.push(beat.name + ": " + taken().concat(changed(was, now)).join(" "));
		was = now;
	}
	dispose();
	heard.push("end: " + taken().concat(factsOf(root)).join(" "));
	return heard.join(" | ");
}

test "every prop of Pressable does what is recorded" {
	const together: Case[] = [
		{ name: "Pressable.handlersTogether", make: (): NeonNode => <Pressable accessibilityLabel={s()} onHoverOut={loud("hover out")} onHoverIn={loud("hover in")} onPressOut={loud("out")} onPressIn={loud("in")} onLongPress={loud("long")} onPress={loud("press")}
			hitSlop={n()} style={{ width: n() }} onLayout={loud("layout")} onAccessibilityAction={loud("action")} ref={(v: ViewHandle): void => { say("ref"); }}><Text>{s()}</Text></Pressable> },
		{ name: "Pressable.off", make: (): NeonNode => <Pressable accessible={false} cancelable={false} accessibilityState={{ disabled: true }} tabIndex={-1} onPress={noHandler} onPressIn={noHandler} onLongPress={noHandler} onHoverIn={noHandler} /> },
		{ name: "Pressable.offLive", make: (): NeonNode => <Pressable accessible={b()} tabIndex={b() ? 0 : -1} accessibilityState={{ disabled: !b() }} onPress={(e: NeonEvent): void => { if (b()) { say("press"); } }}>k</Pressable> },
		{ name: "Pressable.inPressable", make: (): NeonNode => <Pressable onPress={loud("outer")} onPressIn={loud("outer in")}><Pressable onPress={loud("inner")} /></Pressable> },
	];
	const gestures: Case[] = [
		{ name: "Pressable.gesture", make: (): NeonNode => <Pressable onHoverIn={loud("hover in")} onHoverOut={loud("hover out")} onPressIn={loud("in")} onPressOut={loud("out")} onLongPress={loud("long")} onPress={loud("press")} onAccessibilityAction={loud("action")}
			delayLongPress={n() * 28} cancelable={b()} hitSlop={n()}><Text>k</Text></Pressable> },
		{ name: "Pressable.gestureNoLong", make: (): NeonNode => <Pressable onPressIn={loud("in")} onPressOut={loud("out")} onPress={loud("press")} delayLongPress={140} accessibilityState={{ disabled: !b() }} /> },
		{ name: "Pressable.gestureNoHandler", make: (): NeonNode => <Pressable accessibilityLabel="x" /> },
	];
	const single: Case[] = everyProp(Pressable, {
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
	}, kidNode);
	const lines = tracedAll(single.concat(together));
	for (const c of gestures) { lines.push(await gesture(c)); }
	const diff = heldTo("tests/render/contract/pressable.txt", lines);
	assert diff === "", diff;
}

let field: TextInputHandle | null = null;
const noText: ((t: string) => void) | null = null;
const noSelection: ((at: TextSelection) => void) | null = null;
function gives(name: string, value: string): (root: MockNode) => void {
	return (root: MockNode): void => {
		if (root.children.length === 0) { return; }
		const e = neonEvent(name.slice(2).toLowerCase());
		e.value = value;
		fireEventWith(root.children[0], name, e);
	};
}
function onField(act: (v: TextInputHandle) => void): (root: MockNode) => void {
	return (root: MockNode): void => { if (field !== null) { act(field as TextInputHandle); say("focused " + (field as TextInputHandle).isFocused().toString()); } };
}
function refusal(act: () => void): string { try { act(); return "allowed"; } catch (e) { return e.toString(); } }
const typed: Step[] = [
	{ name: "type ab", run: gives("onChangeText", "ab") },
	{ name: "type abc", run: gives("onChangeText", "abc") },
	{ name: "s", run: (root: MockNode): void => { setS("z"); } },
	{ name: "select 2,4", run: gives("onSelectionChange", "2,4") },
	{ name: "select 3", run: gives("onSelectionChange", "3") },
	{ name: "focus", run: onField((v: TextInputHandle): void => { v.focus(); }) },
	{ name: "clear", run: onField((v: TextInputHandle): void => { v.clear(); }) },
	{ name: "blur", run: onField((v: TextInputHandle): void => { v.blur(); }) },
	{ name: "keys", run: (root: MockNode): void => { for (const name of ["onFocus", "onKeyPress", "onSubmitEditing", "onLayout", "onAccessibilityAction", "onBlur"]) { gives(name, "k")(root); } } },
	{ name: "b", run: (root: MockNode): void => { setB(false); } },
	{ name: "both", run: (root: MockNode): void => { setB(true); setS("last"); } },
];

test "every prop of TextInput does what is recorded" {
	const typing: Case[] = [
		{ name: "TextInput.controlled", make: (): NeonNode => <TextInput value={s()} onChangeText={(t: string): void => { say("text " + t); setS(t); }} /> },
		{ name: "TextInput.typedOver", make: (): NeonNode => <TextInput value={s()} onChangeText={(t: string): void => { say("text " + t); setS(t.slice(0, 2)); }} maxLength={n()} /> },
		{ name: "TextInput.held", make: (): NeonNode => <TextInput value="kept" onChangeText={(t: string): void => { say("text " + t); }} onKeyPress={loud("key")} onSubmitEditing={loud("submit")} onLayout={loud("layout")} onAccessibilityAction={loud("action")} /> },
		{ name: "TextInput.selecting", make: (): NeonNode => <TextInput value={s()} selection={{ start: n(), end: n() + 1.4 }} onSelectionChange={(at: TextSelection): void => { say("selected " + at.start.toString() + "-" + at.end!.toString()); setN(at.start); }} /> },
		{ name: "TextInput.multilineLive", make: (): NeonNode => <TextInput multiline={b()} value={s()} defaultValue="d" onChangeText={(t: string): void => { say("text " + t); setS(t); }} style={{ height: n() }} class="notes" /> },
		{ name: "TextInput.multilineRef", make: (): NeonNode => <TextInput multiline selection={{ start: 2 }} ref={(v: TextInputHandle): void => { say("ref " + v.isFocused().toString()); field = v; }} accessibilityLabel="Notes" /> },
		{ name: "TextInput.secure", make: (): NeonNode => <TextInput secureTextEntry={b()} value={s()} onChangeText={(t: string): void => { setS(t); }} autoCorrect={false} /> },
		{ name: "TextInput.focus", make: (): NeonNode => <TextInput defaultValue="d" onBlur={loud("blur")} onFocus={loud("focus")} ref={(v: TextInputHandle): void => { say("ref " + v.isFocused().toString()); field = v; }} /> },
		{ name: "TextInput.off", make: (): NeonNode => <TextInput editable={b()} accessibilityState={{ disabled: !b() }} tabIndex={-1} value={s()} onChangeText={noText} onSelectionChange={noSelection} onFocus={noHandler} /> },
		{ name: "TextInput.secureMultiline", make: (): NeonNode => <TextInput value={s()} multiline secureTextEntry /> },
	];
	const single: Case[] = everyProp(TextInput, {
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
	}, null);
	const lines = tracedAll(single);
	for (const c of typing) {
		reset();
		field = null;
		lines.push(c.name + " " + traced(c.make, typed, []));
		lines.push("  after: " + (field === null ? "no ref" : refusal((): void => { (field as TextInputHandle).focus(); }) + ", " + refusal((): void => { (field as TextInputHandle).clear(); })));
	}
	const diff = heldTo("tests/render/contract/textInput.txt", lines);
	assert diff === "", diff;
}

test "every prop of Switch does what is recorded" {
	const more: Case[] = [
		{ name: "Switch.together", make: (): NeonNode => <Switch value={b()} disabled={n() > 5} trackColorOn={s()} style={{ width: n() }} onValueChange={(v: boolean): void => { say("value " + v.toString()); }} /> },
	];
	const single: Case[] = everyProp(Switch, {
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
	ref: { arrow: (v: ViewHandle): void => { say("ref"); }, list: [(v: ViewHandle): void => { say("ref1"); }, (v: ViewHandle): void => { say("ref2"); }] },
	handler: { arrow: (e: NeonEvent): void => { say("arrow"); }, bare: (): void => { say("bare"); }, name: noop, call: made("c"), member: given.on, none: noHandler },
	onValueChange: { arrow: (v: boolean): void => { say("value " + v.toString()); } },
	}, null);
	const diff = heldTo("tests/render/contract/switch.txt", tracedAll(single.concat(more)));
	assert diff === "", diff;
}

test "every prop of ActivityIndicator does what is recorded" {
	const more: Case[] = [
		{ name: "ActivityIndicator.together", make: (): NeonNode => <ActivityIndicator size={b() ? "large" : "small"} animating={b()} color={s()} style={{ width: n() }} /> },
	];
	const single: Case[] = everyProp(ActivityIndicator, {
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
	size: { large: "large", pick: b() ? "small" : "large" },
	}, null);
	const diff = heldTo("tests/render/contract/activityIndicator.txt", tracedAll(single.concat(more)));
	assert diff === "", diff;
}

test "every prop of Image does what is recorded" {
	const more: Case[] = [
		{ name: "Image.loading", make: (): NeonNode => <Image source={{ uri: s() }} onLoadStart={(): void => { say("start"); }} onLoad={(e: NeonEvent): void => { say("load"); }} onError={(e: NeonEvent): void => { say("error"); }} onLoadEnd={(): void => { say("end"); }} /> },
		{ name: "Image.role", make: (): NeonNode => <Image source={{ uri: "u" }} accessibilityRole="button" accessibilityLabel={s()} style={{ width: n() }} /> },
	];
	const single: Case[] = everyProp(Image, {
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
	ref: { arrow: (v: ViewHandle): void => { say("ref"); }, list: [(v: ViewHandle): void => { say("ref1"); }, (v: ViewHandle): void => { say("ref2"); }] },
	handler: { arrow: (e: NeonEvent): void => { say("arrow"); }, bare: (): void => { say("bare"); }, name: noop, call: made("c"), member: given.on, none: noHandler },
	source: { fixed: { uri: "u" }, live: { uri: s() }, whole: src },
	defaultSource: { fixed: { uri: "d" } },
	resizeMode: { cover: "cover", pick: b() ? "contain" : "stretch" },
	onLoadStart: { arrow: (): void => { say("start"); } },
	onLoadEnd: { arrow: (): void => { say("end"); } },
	}, null);
	const services = new FakeServices();
	services.install();
	const loads = (name: string): Step => ({ name, run: (root: MockNode): void => { fireEvent(root.children[0], "onLoad"); fireEvent(root.children[0], "onError"); } });
	const answered = (name: string, error: string): Step => ({ name, run: (root: MockNode): void => { services.imageDone[services.imageDone.length - 1](8, 6, error); } });
	const heard = (e: NeonEvent): void => { say(e.type + "<" + e.value + ">"); };
	const next: Step = { name: "next", run: (root: MockNode): void => { setS("z"); } };
	const waiting: Step[] = [loads("early"), answered("cached", ""), loads("shown"), next, loads("early"), answered("missing", "HTTP 404"), loads("late")];
	const played: Played[] = [
		{ name: "Image.waits", steps: waiting, make: (): NeonNode => <Image source={{ uri: s() }} defaultSource={{ uri: "d" }} onLoadStart={(): void => { say("start"); }} onLoad={heard} onError={heard} onLoadEnd={(): void => { say("end"); }} /> },
		{ name: "Image.waitsUnheard", steps: waiting, make: (): NeonNode => <Image source={{ uri: s() }} defaultSource={{ uri: "d" }} /> },
		{ name: "Image.starts", steps: [next, loads("shown")], make: (): NeonNode => <Image source={{ uri: s() }} onLoadStart={(): void => { say("start"); }} /> },
	];
	const diff = heldTo("tests/render/contract/image.txt", tracedAll(single.concat(more)).concat(playedAll(played)));
	assert diff === "", diff;
}

test "every prop of ScrollView does what is recorded" {
	const more: Case[] = [
		{ name: "ScrollView.refreshing", make: (): NeonNode => <ScrollView refreshing={b()} onRefresh={(): void => { say("refresh"); }}><Text>k</Text></ScrollView> },
		{ name: "ScrollView.sideways", make: (): NeonNode => <ScrollView horizontal={b()} style={{ width: n() }} contentContainerStyle={{ padding: n() }}><Text>k</Text></ScrollView> },
	];
	const single: Case[] = everyProp(ScrollView, {
	string: { text: "x", read: s(), whole: s, call: told("v", s()), pick: b() ? "y" : "n", name: plain, getter: vm.label, member: given.label, own: counter() },
	boolean: { yes: true, no: false, read: b(), whole: b, call: told("v", b()), compare: n() > 5, member: given.flag, fixed: told("w", false) },
	number: { three: 3, half: 1.5, read: n(), whole: n, sum: n() / 2, getter: vm.wide, member: given.width },
	style: { fixed: { width: 3, color: "red" }, live: { width: n(), opacity: n() / 10 }, plainBeside: { zIndex: n(), left: pane.left, height: 10 * pane.zoom }, half: { padding: 4, paddingTop: n() }, spread: { ...base, width: n() }, whole: base, layers: [base, { width: n() }], read: b() ? base : ({ width: 2 } as Style) },
	handler: { arrow: (e: NeonEvent): void => { say("arrow"); }, bare: (): void => { say("bare"); }, name: noop, call: made("c"), member: given.on, none: noHandler },
	contentContainerStyle: { fixed: { padding: 3 }, live: { padding: n() }, read: b() ? base : ({ width: 2 } as Style) },
	ref: { arrow: (v: ScrollViewHandle): void => { say("ref"); } },
	onContentSizeChange: { arrow: (w: number, h: number): void => { say("size"); } },
	keyboardDismissMode: { drag: "on-drag", pick: b() ? "none" : "interactive" },
	keyboardShouldPersistTaps: { always: "always", pick: b() ? "never" : "handled" },
	onRefresh: { arrow: (): void => { say("refresh"); } },
	maintainVisibleContentPosition: { fixed: { minIndexForVisible: 1 }, live: { minIndexForVisible: n(), autoscrollToTopThreshold: 2 } },
	refreshControl: { node: kidNode },
	}, kidNode);
	const scrolls: Step = { name: "scrolls", run: (root: MockNode): void => { fireEvent(root.children[0], "onScroll"); fireEvent(root.children[0], "onScroll"); } };
	const heard = (e: NeonEvent): void => { say("scroll"); };
	const inside = (root: MockNode): MockNode => root.children[0].children[0].children[0];
	const drag: Step[] = [
		{ name: "down", run: (root: MockNode): void => { clock += 5000; fireTouch(inside(root), "onTouchStart", 1, 1, clock); } },
		scrolls,
		{ name: "up", run: (root: MockNode): void => { fireTouch(inside(root), "onTouchEnd", 1, 1, clock + 300); } },
	];
	const yielding = (keeps: boolean): NeonNode => <ScrollView onScroll={heard}>
		<View onStartShouldSetResponder={(e: NeonEvent): boolean => true} onResponderTerminationRequest={(e: NeonEvent): boolean => { say("asked"); return !keeps; }}
			onResponderGrant={(e: NeonEvent): boolean => { say("grant"); return false; }} onResponderTerminate={(e: NeonEvent): void => { say("terminate"); }} onResponderRelease={(e: NeonEvent): void => { say("release"); }} />
	</ScrollView>;
	const played: Played[] = [
		{ name: "ScrollView.throttled", steps: [scrolls, scrolls], make: (): NeonNode => <ScrollView onScroll={heard} scrollEventThrottle={60000} /> },
		{ name: "ScrollView.everyFrame", steps: [scrolls], make: (): NeonNode => <ScrollView onScroll={heard} scrollEventThrottle={16} /> },
		{ name: "ScrollView.throttleRead", steps: [scrolls, { name: "off", run: (root: MockNode): void => { setB(false); } }, scrolls], make: (): NeonNode => <ScrollView onScroll={heard} scrollEventThrottle={b() ? 60000 : 0} /> },
		{ name: "ScrollView.dragYields", steps: drag, make: (): NeonNode => yielding(false) },
		{ name: "ScrollView.dragAsks", steps: drag, make: (): NeonNode => yielding(true) },
		{ name: "ScrollView.dragOverPress", steps: drag, make: (): NeonNode => <ScrollView><Pressable onPress={(e: NeonEvent): void => { say("press"); }} onPressOut={(e: NeonEvent): void => { say("out"); }} /></ScrollView> },
	];
	const diff = heldTo("tests/render/contract/scrollView.txt", tracedAll(single.concat(more)).concat(playedAll(played)));
	assert diff === "", diff;
}
