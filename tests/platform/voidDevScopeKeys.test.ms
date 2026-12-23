import { element } from "../../src/macros/ui/element";
import { resetErrorHalt } from "../../src/core/runtime";
import { render, HostNode } from "../../src/render/host";
import { NeonEvent } from "../../src/render/event";
import { Void, View, Text, Pressable, TextInput } from "../../src/components/primitives";
import { VoidNode } from "../../src/platform/void/host";
import { AreaWindow, WindowArea, windowHost, windowNode, deliverPointer, deliverResize, drainInput } from "../../src/platform/void/windowHost";
import { AreaPointerKind } from "../../src/render/voidAreaHandle";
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
