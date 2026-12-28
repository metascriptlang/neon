// What a scripted pointer carries: its point, its button, its clicks and its modifiers; and a paste its own text.
import { element } from "../../src/macros/ui/element";
import { resetErrorHalt } from "../../src/core/runtime";
import { render, HostNode } from "../../src/render/host";
import { NeonEvent } from "../../src/render/event";
import { Void, View, TextInput } from "../../src/components/primitives";
import { VoidNode } from "../../src/platform/void/host";
import { AreaWindow, WindowArea, windowHost, windowNode, deliverResize } from "../../src/platform/void/windowHost";
import { TargetPlatform, targetPlatform } from "../../src/scroll/platform";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { holdClock, releaseClock } from "std/clock";
import {
	DevScope, DevRef, DevActRefusal, ScopeModifier, ScopePoint, PressOptions, openDevScope, scopeTree, scopeHover, scopeKey, scopePress, scopeDown,
	scopeMove, scopeUp, scopeScroll, scopePaste,
} from "../../src/devtools/scope";

const COPY = targetPlatform() === TargetPlatform.MacOS ? "Meta+c" : "Control+c";
const SHIFT_META: ScopeModifier[] = ["Shift", "Meta"];

function loadedFont(): FontId {
	const r = addFont("../void/assets/font.ttf");
	if (!r.ok) { throw new Error("the test font did not load from ../void/assets/font.ttf"); }
	return r.value;
}

function testWindow(areas: WindowArea[]): AreaWindow {
	return {
		name: "dev scope pointer window", font: loadedFont(),
		pixelWidth: (): int32 => 640 as int32, pixelHeight: (): int32 => 360 as int32,
		requestFrame: (): void => {}, dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		opened: (area: WindowArea): void => { areas.push(area); }, released: (area: WindowArea): void => {},
	};
}

function flags(e: NeonEvent): string { return `${e.shiftKey ? "+shift" : ""}${e.metaKey ? "+meta" : ""}${e.altKey ? "+alt" : ""}`; }

class Stage {
	area: WindowArea;
	scope: DevScope;
	heard: string[];
	outside: string[];
	changed: string[];
	dispose: () => void;

	constructor(area: WindowArea, scope: DevScope, heard: string[], outside: string[], changed: string[], dispose: () => void) {
		this.area = area;
		this.scope = scope;
		this.heard = heard;
		this.outside = outside;
		this.changed = changed;
		this.dispose = dispose;
	}

	node(at: int32): DevRef {
		const t = scopeTree(this.scope, { maxNodes: 100 as int32, maxDepth: 10 as int32 });
		if (!t.ok) { throw new Error(`tree refused: ${t.error.detail}`); }
		return t.value.root.children[at].ref;
	}

	take(): string {
		const said = this.heard.join(" ");
		this.heard.length = 0;
		return said;
	}
}

// The scope's root holds, 50 points apart: a pad that hears everything, its right half covered by another node; a
// field; a secret field; an empty field. Under the root's sibling is a field outside the scope.
function mount(fails: string = ""): Stage {
	resetErrorHalt();
	const areas: WindowArea[] = [];
	const heard: string[] = [];
	const outside: string[] = [];
	const changed: string[] = [];
	const change = (t: string): void => { changed.push(t); };
	const say = (e: NeonEvent): void => {
		heard.push(`${e.type}${e.button === 0 ? "" : e.button.toString()}${flags(e)}`);
		if (e.type === fails) { throw new Error(`${fails} failed`); }
	};
	const key = (e: NeonEvent): void => { heard.push(`${e.type}:${e.key}${flags(e)}`); };
	const wheel = (e: NeonEvent): void => { heard.push(`wheel ${e.deltaX},${e.deltaY}${flags(e)}`); };
	const dispose = render(element(
		<Void>
			<View style={{ width: 400, height: 300 }}>
				<View style={{ width: 200, height: 200 }} onKeyDown={key} onKeyUp={key}>
					<View style={{ width: 200, height: 50 }} onPointerDown={say} onPointerMove={say} onPointerUp={say} onWheel={wheel} />
					<TextInput style={{ width: 200, height: 50 }} defaultValue="one two" onChangeText={change} />
					<TextInput style={{ width: 200, height: 50 }} defaultValue="secret" secureTextEntry />
					<TextInput style={{ width: 200, height: 50 }} onChangeText={change} />
					<View style={{ position: "absolute", left: 100, top: 0, width: 100, height: 50 }} />
				</View>
				<TextInput style={{ width: 200, height: 50 }} onKeyDown={(e: NeonEvent): void => { outside.push(e.key); }} />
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
	return new Stage(area, opened.value, heard, outside, changed, dispose);
}

function said<T>(r: Result<T, DevActRefusal>): string { return r.ok ? "ok" : `${r.error.reason.toString()}: ${r.error.detail}`; }

function copied(s: Stage, at: int32): string {
	const r = scopeKey(s.scope, s.node(at), COPY);
	if (!r.ok) { return r.error.detail; }
	return r.value === null ? "nothing" : `"${r.value as string}"`;
}

const FREE: ScopePoint = { x: 20.0, y: 20.0 };
const COVERED: ScopePoint = { x: 150.0, y: 20.0 };

test "a hover and a wheel go to the point named, and are refused where another node is" {
	const s = mount();
	assert said(scopeHover(s.scope, s.node(0), COVERED)).startsWith("Intercepted") && s.take() === "", "a covered point is not hovered";
	assert said(scopeHover(s.scope, s.node(0), FREE)) === "ok" && s.take() === "pointermove", "the free half is";
	assert said(scopeScroll(s.scope, s.node(0), 0.0, 30.0, { at: COVERED })).startsWith("Intercepted") && s.take() === "", "nor scrolled";
	const rolled = scopeScroll(s.scope, s.node(0), 0.0, 30.0, { at: FREE, modifiers: ["Shift"] });
	const heard = s.take();
	assert rolled.ok && heard.startsWith("keydown:ShiftLeft+shift wheel ") && heard.endsWith("+shift keyup:ShiftLeft"), `${said(rolled)}: ${heard}`;
	s.dispose();
}

test "a click's modifiers go down as keys before it and come up after it, and its events carry them" {
	const s = mount();
	const clicked = scopePress(s.scope, s.node(0), { at: FREE, modifiers: SHIFT_META });
	const heard = s.take();
	assert clicked.ok && heard === "keydown:ShiftLeft+shift keydown:MetaLeft+shift+meta pointerdown1+shift+meta pointerup1+shift+meta keyup:MetaLeft+shift keyup:ShiftLeft", `${said(clicked)}: ${heard}`;
	const refused = scopePress(s.scope, s.node(0), { at: COVERED, modifiers: SHIFT_META });
	assert !refused.ok && s.take() === "", "a click that cannot land presses no key";
	s.dispose();
}

test "the modifiers come up after a click whose handler threw" {
	const s = mount("pointerdown");
	const failed = scopePress(s.scope, s.node(0), { at: FREE, modifiers: SHIFT_META });
	assert said(failed).startsWith("HandlerFailed: pointerdown failed"), said(failed);
	const heard = s.take();
	assert heard.endsWith("keyup:MetaLeft+shift keyup:ShiftLeft"), heard;
	resetErrorHalt();
	s.dispose();
}

test "with the focus outside the scope no modifier key is sent, and the click still goes with its flags" {
	const s = mount();
	const view = s.area.vh.tree.childrenOf(s.area.vh.root as VoidNode)[0];
	s.area.vh.focus(s.area.vh.tree.childrenOf(view)[1]);
	const clicked = scopeScroll(s.scope, s.node(0), 0.0, 30.0, { at: FREE, modifiers: ["Alt"] });
	const heard = s.take();
	assert clicked.ok && heard.startsWith("wheel ") && heard.endsWith("+alt"), `${said(clicked)}: ${heard}`;
	assert s.outside.length === 0, `heard outside: ${s.outside.join(" ")}`;
	s.dispose();
}

test "a held contact carries its modifiers as flags alone, until a move names others" {
	const s = mount();
	const down = scopeDown(s.scope, s.node(0), { at: FREE, modifiers: ["Shift"] });
	if (!down.ok) { throw new Error(down.error.detail); }
	const first = scopeMove(down.value, 24.0, 20.0);
	const second = scopeMove(down.value, 28.0, 20.0, null, ["Alt"]);
	const up = scopeUp(down.value);
	const heard = s.take();
	assert first.ok && second.ok && up.ok && heard === "pointerdown1+shift pointermove1+shift pointermove1+alt pointerup1+alt", heard;
	s.dispose();
}

test "a right and a middle click are heard with their button, and only a left mouse press counts clicks" {
	const s = mount();
	const right = scopePress(s.scope, s.node(0), { at: FREE, button: "right" });
	assert right.ok && s.take() === "pointerdown2 pointerup2", said(right);
	const middle = scopePress(s.scope, s.node(0), { at: FREE, button: "middle" });
	assert middle.ok && s.take() === "pointerdown3 pointerup3", said(middle);
	const refusals: PressOptions[] = [{ button: "right", clicks: 2 }, { clicks: 4 }, { clicks: 0 }, { touch: true, clicks: 2 }, { touch: true, button: "right" }];
	for (const options of refusals) {
		const r = scopePress(s.scope, s.node(0), { ...options, at: FREE });
		assert said(r).startsWith("Unsupported") && s.take() === "", said(r);
	}
	s.dispose();
}

test "two clicks take a field's word and three its paragraph, while the clock is held" {
	const s = mount();
	const at: ScopePoint = { x: 6.0, y: 75.0 };
	holdClock(1000);
	try {
		const two = scopePress(s.scope, s.node(1), { at, clicks: 2 });
		assert two.ok && copied(s, 1) === `"one"`, `${said(two)}: ${copied(s, 1)}`;
	} finally { releaseClock(); }
	s.dispose();
	const again = mount();
	holdClock(1000);
	try {
		const three = scopePress(again.scope, again.node(1), { at, clicks: 3 });
		assert three.ok && copied(again, 1) === `"one two"`, `${said(three)}: ${copied(again, 1)}`;
	} finally { releaseClock(); }
	again.dispose();
}

test "a key says what it copied, and nothing when nothing is selected or the field is secret" {
	const s = mount();
	const selected = scopePress(s.scope, s.node(1), { at: { x: 6.0, y: 75.0 }, clicks: 2 });
	assert selected.ok && copied(s, 1) === `"one"`, copied(s, 1);
	const moved = scopeKey(s.scope, s.node(1), "ArrowRight");
	assert moved.ok && moved.value === null, "a key that copies nothing says so";
	assert copied(s, 1) === "nothing" && s.scope.copied === "one", `${copied(s, 1)}, the scope holds "${s.scope.copied}"`;
	const secret = scopePress(s.scope, s.node(2), { at: { x: 6.0, y: 125.0 }, clicks: 3 });
	assert secret.ok && copied(s, 2) === "nothing", copied(s, 2);
	s.dispose();
}

test "a paste lands its own text in the node named, or in the one that has the focus" {
	const s = mount();
	s.scope.copied = "kept";
	const named = scopePaste(s.scope, s.node(3), "first");
	assert named.ok && s.changed.join(",") === "first", `${said(named)}: ${s.changed.join(",")}`;
	const all = scopePress(s.scope, s.node(1), { at: { x: 6.0, y: 75.0 }, clicks: 3 });
	const pasted = scopePaste(s.scope, null, "new");
	assert all.ok && pasted.ok && s.changed.join(",") === "first,new", `${said(pasted)}: ${s.changed.join(",")}`;
	assert s.scope.copied === "kept", `the paste replaced the scope's clipboard with "${s.scope.copied}"`;
	s.dispose();
}
