import { element } from "../../src/macros/ui/element";
import { resetErrorHalt } from "../../src/core/runtime";
import { render, HostNode } from "../../src/render/host";
import { NeonEvent } from "../../src/render/event";
import { Void, View, Text, Pressable, TextInput } from "../../src/components/primitives";
import { VoidNode } from "../../src/platform/void/host";
import { AreaWindow, WindowArea, windowHost, windowNode, deliverKey, deliverPointer, deliverResize, drainInput } from "../../src/platform/void/windowHost";
import { AreaKeyAction, AreaKeyMod, AreaPointerKind } from "../../src/render/voidAreaHandle";
import { keyEvent, scriptedKey } from "../../src/devtools/keys";
import { TargetPlatform, targetPlatform } from "../../src/scroll/platform";
import { FontId, addFont } from "../../../void/src/void2d/font";
import {
	DevScope, DevRef, DevRefusal, DevActRefusal, ScopeNode, KeyPhase, openDevScope, scopeTree, scopeHover, scopeKey, scopePress,
} from "../../src/devtools/scope";

function loadedFont(): FontId {
	const r = addFont("../void/assets/font.ttf");
	if (!r.ok) { throw new Error("the test font did not load from ../void/assets/font.ttf"); }
	return r.value;
}

function testWindow(areas: WindowArea[]): AreaWindow {
	return {
		name: "dev scope keys window", font: loadedFont(),
		pixelWidth: (): int32 => 640 as int32, pixelHeight: (): int32 => 360 as int32,
		requestFrame: (): void => {}, dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		opened: (area: WindowArea): void => { areas.push(area); }, released: (area: WindowArea): void => {},
	};
}

class Fixture {
	area: WindowArea;
	scope: DevScope;
	heard: string[];
	outside: string[];
	typed: string[];
	dispose: () => void;

	constructor(area: WindowArea, scope: DevScope, heard: string[], outside: string[], typed: string[], dispose: () => void) {
		this.area = area;
		this.scope = scope;
		this.heard = heard;
		this.outside = outside;
		this.typed = typed;
		this.dispose = dispose;
	}

	node(at: int32): DevRef { return rootOf(this.scope).children[at].ref; }

	take(): string {
		const said = this.heard.join(" ");
		this.heard.length = 0;
		return said;
	}
}

function rootOf(scope: DevScope): ScopeNode {
	const t = scopeTree(scope, { maxNodes: 100 as int32, maxDepth: 10 as int32 });
	if (!t.ok) { throw new Error(`tree refused: ${t.error.detail}`); }
	return t.value.root;
}

function named(e: NeonEvent): string {
	return `${e.type}:${e.key}${e.shiftKey ? "+shift" : ""}${e.ctrlKey ? "+ctrl" : ""}${e.metaKey ? "+meta" : ""}${e.repeat ? "+repeat" : ""}${e.text === "" ? "" : `"${e.text}"`}`;
}

// The scope's root holds, 50 points apart: a button, a second one with a cover over it, a field, and a plain box.
function mount(): Fixture {
	resetErrorHalt();
	const areas: WindowArea[] = [];
	const heard: string[] = [];
	const outside: string[] = [];
	const typed: string[] = [];
	const say = (e: NeonEvent): void => { heard.push(named(e)); };
	const dispose = render(element(
		<Void>
			<View style={{ width: 400, height: 300 }} onKeyDown={(e: NeonEvent): void => { outside.push(named(e)); }} onKeyUp={(e: NeonEvent): void => { outside.push(named(e)); }}>
				<View style={{ width: 200, height: 200 }} onKeyDown={say} onKeyUp={say}>
					<Pressable style={{ width: 200, height: 50 }} onHoverIn={(): void => { heard.push("in"); }} onHoverOut={(): void => { heard.push("out"); }} />
					<Pressable style={{ width: 200, height: 50 }} onHoverIn={(): void => { heard.push("second in"); }} onHoverOut={(): void => { heard.push("second out"); }} />
					<TextInput style={{ width: 200, height: 50 }} onChangeText={(t: string): void => { typed.push(t); }} />
					<View style={{ width: 200, height: 50 }}><Text>plain</Text></View>
					<View style={{ position: "absolute", left: 0, top: 50, width: 200, height: 50 }} />
				</View>
			</View>
		</Void>
	), windowHost(testWindow(areas)), windowNode("window"));
	const area = areas[0];
	const tree = area.vh.tree;
	const root = tree.childrenOf(tree.childrenOf(area.vh.root as VoidNode)[0])[0];
	const opened = openDevScope(area.vh.host, root as unknown as HostNode);
	if (!opened.ok) { throw new Error("the scope did not open"); }
	deliverResize(area, 640 as int32, 360 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	return new Fixture(area, opened.value, heard, outside, typed, dispose);
}

function reason<T>(r: Result<T, DevActRefusal>): string {
	return r.ok ? "ok" : r.error.reason.toString();
}

function pressed(f: Fixture, ref: DevRef | null, chord: string, phase: KeyPhase = "press"): string {
	const r = scopeKey(f.scope, ref, chord, phase);
	return r.ok ? f.take() : `${r.error.reason.toString()}: ${r.error.detail}`;
}

test "a scoped hover enters the node, leaves it for the next one hovered, and is refused where another node covers it" {
	const f = mount();
	const first = scopeHover(f.scope, f.node(0));
	assert first.ok && f.take() === "in", reason(first);
	assert reason(scopeHover(f.scope, f.node(1))) === "Intercepted", "a covered node is not hovered";
	assert f.take() === "" && first.ok && first.value.endedBy === null, "a refused hover leaves the pointer where it rests";
	const plain = scopeHover(f.scope, f.node(3));
	assert plain.ok && f.take() === "out", reason(plain);
	assert first.ok && first.value.endedBy === "scope", "the next scoped hover ended the first";
	deliverPointer(f.area, { kind: AreaPointerKind.Motion, pixelX: 20.0, pixelY: 20.0, button: 0 as int32, pressed: false, dx: 0.0, dy: 0.0 });
	drainInput(f.area);
	assert plain.ok && plain.value.endedBy === "pointer" && f.take() === "in", "the person's own pointer ended the rest";
	f.dispose();
}

test "a scoped key goes to the named field, types there, and its path ends at the scope's root" {
	const f = mount();
	const field = f.node(2);
	assert pressed(f, field, "a") === `keydown:a"a" keyup:a`, "a letter";
	assert pressed(f, null, "Shift+b") === `keydown:ShiftLeft+shift keydown:B+shift"B" keyup:b+shift keyup:ShiftLeft`, "Shift with a letter";
	assert f.typed.join(",") === "a,aB", f.typed.join(",");
	assert pressed(f, null, "Backspace") === "keydown:Backspace keyup:Backspace", "a named key";
	assert f.typed.join(",") === "a,aB,a", f.typed.join(",");
	assert pressed(f, field, "Enter") === "keydown:Enter keyup:Enter", "Enter";
	assert pressed(f, field, "Meta+s") === "keydown:MetaLeft+meta keydown:s+meta keyup:s+meta keyup:MetaLeft", "a chord carries its modifier and no text";
	assert f.typed.length === 3, `the chord typed: ${f.typed.join(",")}`;
	assert f.outside.length === 0, `heard above the scope: ${f.outside.join(" ")}`;
	f.dispose();
}

test "a scoped key's halves and its repeats, and one to the scope's root when nothing has the focus" {
	const f = mount();
	assert pressed(f, null, "ArrowDown", "down") === "keydown:ArrowDown", "the down alone, at the root";
	assert pressed(f, null, "ArrowDown", "repeat") === "keydown:ArrowDown+repeat", "a repeat";
	assert pressed(f, null, "ArrowDown", "up") === "keyup:ArrowDown", "the up alone";
	assert pressed(f, null, "?") === `keydown:?"?" keyup:/`, "a symbol by its own name";
	assert pressed(f, null, "Shift++", "down") === `keydown:ShiftLeft+shift keydown:++shift"+"`, "the plus key after a modifier";
	assert f.outside.length === 0, `heard above the scope: ${f.outside.join(" ")}`;
	f.dispose();
}

test "a scoped key is refused where the node takes no focus, where a node outside holds it, and for a name no key has" {
	const f = mount();
	assert pressed(f, f.node(3), "a").startsWith("NotFocused: <view> takes no focus"), pressed(f, f.node(3), "a");
	assert pressed(f, null, "Entr") === `Unsupported: no key is named "Entr"`, pressed(f, null, "Entr");
	assert pressed(f, null, "Cmd+s").startsWith(`Unsupported: "Cmd" in "Cmd+s" is not a modifier`), pressed(f, null, "Cmd+s");
	const outer = f.area.vh.tree.childrenOf(f.area.vh.root as VoidNode)[0];
	f.area.vh.focus(outer);
	assert pressed(f, null, "a").startsWith("ForeignFocus"), pressed(f, null, "a");
	assert f.take() === "" && f.outside.length === 0, "a refused key is heard nowhere";
	f.dispose();
}

test "a scoped press ends a hover's rest" {
	const f = mount();
	const rest = scopeHover(f.scope, f.node(0));
	const done = scopePress(f.scope, f.node(0));
	assert done.ok && rest.ok && rest.value.endedBy === "scope", `${reason(done)} ${reason(rest)}`;
	f.dispose();
}

const ON_MAC = targetPlatform() === TargetPlatform.MacOS;

function chord(letter: string): string { return `${ON_MAC ? "Meta" : "Control"}+${letter}`; }

function personsKey(f: Fixture, letter: string): void {
	const key = scriptedKey(letter);
	if (!key.ok) { throw new Error(key.error); }
	const _sent = deliverKey(f.area, keyEvent(AreaKeyAction.Press, key.value, [ON_MAC ? AreaKeyMod.Super : AreaKeyMod.Ctrl]), key.value.code);
}

test "a scoped copy, cut and paste work on the scope's own clipboard, and the person's next paste on theirs" {
	const f = mount();
	let system = "theirs";
	const asked: string[] = [];
	const _none = f.area.vh.useClipboard({
		write: (text: string): boolean => { asked.push("write"); system = text; return true; },
		read: (): string => { asked.push("read"); return system; },
	});
	const field = f.node(2);
	for (const letter of ["o", "n", "e"]) { const _typed = pressed(f, field, letter); }
	for (const letter of ["a", "c"]) { const _ran = pressed(f, null, chord(letter)); }
	assert f.scope.copied === "one", `the scope copied "${f.scope.copied}"`;
	const _cut = pressed(f, null, chord("x"));
	assert f.typed[f.typed.length - 1] === "", f.typed.join(",");
	for (let i = 0; i < 2; i += 1) { const _pasted = pressed(f, null, chord("v")); }
	assert f.typed[f.typed.length - 1] === "oneone", f.typed.join(",");
	assert asked.length === 0 && system === "theirs", `the person's clipboard heard ${asked.join(",")} and holds "${system}"`;
	personsKey(f, "v");
	assert asked.join(",") === "read" && f.typed[f.typed.length - 1] === "oneonetheirs", `${asked.join(",")}: ${f.typed.join(",")}`;
	f.dispose();
}

test "the person's clipboard is back after a scoped key whose handler threw" {
	resetErrorHalt();
	const areas: WindowArea[] = [];
	const typed: string[] = [];
	const dispose = render(element(<Void><View style={{ width: 200, height: 200 }}>
		<TextInput style={{ width: 200, height: 50 }} onChangeText={(t: string): void => { typed.push(t); }}
			onKeyDown={(e: NeonEvent): void => { if (e.key === "b") { throw new Error("heard b"); } }} />
	</View></Void>), windowHost(testWindow(areas)), windowNode("window"));
	const area = areas[0];
	const opened = openDevScope(area.vh.host, area.vh.tree.childrenOf(area.vh.root as VoidNode)[0] as unknown as HostNode);
	if (!opened.ok) { throw new Error("the scope did not open"); }
	const f = new Fixture(area, opened.value, [], [], typed, dispose);
	deliverResize(area, 640 as int32, 360 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const _none = area.vh.useClipboard({ write: (text: string): boolean => true, read: (): string => "theirs" });
	assert pressed(f, f.node(0), "b") === "HandlerFailed: heard b", "the handler's error is the answer";
	resetErrorHalt();
	personsKey(f, "v");
	assert typed.join(",") === "theirs", typed.join(",");
	dispose();
}
