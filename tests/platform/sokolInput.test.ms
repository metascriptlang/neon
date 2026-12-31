import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { NeonEvent, DOM_DELTA_PIXEL, DOM_DELTA_LINE, stopPropagation, preventDefault } from "../../src/render/event";
import { AreaLayer, VoidAreaHandle, AreaKeyEvent, AreaKeyMod, AreaPointerDevice, AreaPointerEvent, AreaPointerKind } from "../../src/render/voidAreaHandle";
import { Void, View, ViewHandle, Text, TextInput, ScrollView, Pressable } from "../../src/components/primitives";
import { FlatList, ListRenderItemInfo } from "../../src/components/flatList";
import { ListWheelScrollView, WheelRenderItemInfo } from "../../src/components/listWheel";
import { flush } from "../../src/core/runtime";
import { createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { WindowArea, windowHost, windowNode, deliverResize, drainInput, logicalWidth, logicalHeight, syncTextInput } from "../../src/platform/void/windowHost";
import {
	SokolInput,
	sokolInput,
	deliverAppEvent,
	flushKey,
	sokolKeyName,
} from "../../src/platform/sokol/input";
import { ManualFrames, useManualFrames, setFrameDriver, framePending } from "../../src/animation/frame";
import { NodeRef } from "../../../void/src/void2d/node";
import { motionSettle } from "../../src/motion/settle";
import { openDevScope, scopeTree, scopeDown, scopeMove, scopeUp } from "../../src/devtools/scope";
import { VoidNode } from "../../src/platform/void/host";
import { TrackpadPhase } from "../../src/platform/sokol/touch";
import { Host, HostNode, VoidArea } from "../../src/render/hostTypes";
import { getVoidAreaContext } from "../../src/render/voidScope";
import { layerAnchor } from "../../src/render/voidLayer";
import { useContext } from "../../src/render/context";
import { Scene3D, Scene3DHandle, Camera3D, Mesh, OrbitControls, Pointer3DEvent } from "../../src/components/scene3d";
import { MeshId, NO_MESH } from "../../../void/src/void3d/draw";
import { MeshData, Rgba, addVertex, addTriangle } from "../../../void/src/void3d/meshData";
import { added, litShape } from "../../../void/src/test/drawHelpers";
import { vec3 } from "../../../void/src/math/math3d";
import { onCleanup } from "../../src/core/cleanup";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { AppEvent, AppEventType, AppTouch } from "../../../void/src/host/window";
import { addEvent } from "../../src/render/hostEvents";

const FONT_PATH = "../void/assets/font.ttf";

function loadedFont(): FontId {
	const r = addFont(FONT_PATH);
	if (!r.ok) { throw new Error("the test font did not load from " + FONT_PATH + "; run from the Neon checkout root beside ../void"); }
	return r.value;
}

function event(type: AppEventType): AppEvent {
	return {
		type,
		keyCode: 0 as int32,
		charCode: 0 as uint32,
		keyRepeat: false,
		modifiers: 0 as uint32,
		mouseButton: 0 as int32,
		mouseX: 0.0,
		mouseY: 0.0,
		mouseDx: 0.0,
		mouseDy: 0.0,
		scrollX: 0.0,
		scrollY: 0.0,
		framebufferWidth: 0 as int32,
		framebufferHeight: 0 as int32,
		text: "",
		cursor: 0 as int32,
		touches: [],
	};
}

function keyDown(keyCode: int32, modifiers: uint32): AppEvent {
	return { ...event(AppEventType.KeyDown), keyCode, modifiers };
}

function keyUp(keyCode: int32): AppEvent {
	return { ...event(AppEventType.KeyUp), keyCode };
}

function typed(charCode: uint32, modifiers: uint32): AppEvent {
	return { ...event(AppEventType.Char), charCode, modifiers };
}

function mouse(type: AppEventType, x: float32, y: float32): AppEvent {
	return { ...event(type), mouseX: x, mouseY: y };
}

function openCanvas(app: NeonNode, onKey: ((e: NeonEvent) => void) | null = null): SokolInput {
	let opened: WindowArea | null = null;
	const host = windowHost({
		name: "test canvas",
		font: loadedFont(),
		pixelWidth: (): int32 => 400 as int32,
		pixelHeight: (): int32 => 200 as int32,
		requestFrame: (): void => {},
		dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		onKey,
		opened: (area: WindowArea): void => { opened = area; },
		released: (area: WindowArea): void => {},
	});
	render(app, host, windowNode("window"));
	if (opened === null) { throw new Error("the canvas opened no area"); }
	const area = opened as WindowArea;
	deliverResize(area, 400 as int32, 200 as int32, 2.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	return sokolInput(area);
}

function canvas(log: string[]): SokolInput {
	return openCanvas(element(
		<Void ref={(h: VoidAreaHandle): void => {
			h.onKey((e: AreaKeyEvent): void => { log.push(`hub key ${e.key} "${e.text}"`); });
			h.onText((t: string): void => { log.push(`hub text ${t}`); });
		}}>
			<View style={{ width: 200, height: 100 }} focusable
				onKeyDown={(e: NeonEvent): void => {
					log.push(`keydown ${e.key} ${e.code} "${e.text}" mods=${e.mods} consumed=${e.consumedMods} unshifted=${e.unshifted} repeat=${e.repeat}`);
				}}
				onKeyUp={(e: NeonEvent): void => { log.push(`keyup ${e.code}`); }}
				onTextInput={(e: NeonEvent): void => { log.push(`textinput ${e.text}`); }}
				onPreedit={(e: NeonEvent): void => { log.push(`preedit ${e.text}@${e.cursor}`); }}
				onPointerDown={(e: NeonEvent): void => { log.push(`down ${e.x},${e.y} b${e.button}${e.shiftKey ? " shift" : ""}${e.ctrlKey ? " ctrl" : ""}`); }}
				onPointerUp={(e: NeonEvent): void => { log.push(`up ${e.x},${e.y} b${e.button}`); }}
				onPointerMove={(e: NeonEvent): void => { log.push(`move ${e.x},${e.y}`); }}
				onWheel={(e: NeonEvent): void => { log.push(`wheel ${e.deltaX},${e.deltaY}`); }}
				onFocus={(): void => { log.push("focus"); }}
				onBlur={(): void => { log.push("blur"); }} />
		</Void>
	));
}

test "a key down and the char that follows it reach the area as one typed key" {
	const log: string[] = [];
	const s = canvas(log);
	deliverAppEvent(s, mouse(AppEventType.MouseDown, 20.0, 20.0));
	const mark = log.length;
	deliverAppEvent(s, keyDown(65 as int32, 1 as uint32));
	assert log.length === mark, "the key waits for the char it may type: " + log.join("|");
	deliverAppEvent(s, typed(65 as uint32, 1 as uint32));
	deliverAppEvent(s, keyUp(65 as int32));
	assert log.slice(mark).join("|") === [
		"hub key 20 \"A\"",
		"keydown A KeyA \"A\" mods=1 consumed=1 unshifted=97 repeat=false",
		"hub key 20 \"\"",
		"keyup KeyA",
	].join("|"), log.slice(mark).join("|");
}

test "a key that types nothing goes at once, a held key goes at the frame, and a lone char is committed text" {
	const log: string[] = [];
	const s = canvas(log);
	deliverAppEvent(s, mouse(AppEventType.MouseDown, 20.0, 20.0));
	const mark = log.length;
	deliverAppEvent(s, keyDown(263 as int32, 0 as uint32));
	deliverAppEvent(s, keyDown(67 as int32, 2 as uint32));
	deliverAppEvent(s, keyUp(67 as int32));
	deliverAppEvent(s, { ...keyDown(32 as int32, 0 as uint32), keyRepeat: true });
	flushKey(s);
	deliverAppEvent(s, typed(233 as uint32, 0 as uint32));
	assert log.slice(mark).join("|") === [
		"hub key 81 \"\"",
		"keydown ArrowLeft ArrowLeft \"\" mods=0 consumed=0 unshifted=0 repeat=false",
		"hub key 22 \"\"",
		"keydown c KeyC \"\" mods=2 consumed=0 unshifted=99 repeat=false",
		"hub key 22 \"\"",
		"keyup KeyC",
		"hub key 63 \"\"",
		"keydown   Space \"\" mods=0 consumed=0 unshifted=32 repeat=true",
		"hub text é",
		"textinput é",
	].join("|"), log.slice(mark).join("|");
}

test "the window's listener hears each key first, with nothing focused too, and one it stops reaches no view and types nothing" {
	const log: string[] = [];
	const s = openCanvas(element(
		<Void ref={(h: VoidAreaHandle): void => { h.onKey((e: AreaKeyEvent): void => { log.push(`area ${e.key}`); }); }}>
			<TextInput style={{ width: 200, height: 40 }} onKeyDown={(e: NeonEvent): void => { log.push(`field ${e.key}`); }}
				onChangeText={(t: string): void => { log.push(`text ${t}`); }} />
		</Void>
	), (e: NeonEvent): void => {
		log.push(`window ${e.type} ${e.key}${e.metaKey ? " cmd" : ""}`);
		if (e.key === "p") { e.stopPropagation(); }
	});
	deliverAppEvent(s, keyDown(80 as int32, 8 as uint32));
	flushKey(s);
	assert log.join("|") === "window keydown p cmd", "nothing is focused: " + log.join("|");
	deliverAppEvent(s, mouse(AppEventType.MouseDown, 20.0, 20.0));
	log.length = 0;
	deliverAppEvent(s, keyDown(80 as int32, 0 as uint32));
	deliverAppEvent(s, typed(112 as uint32, 0 as uint32));
	assert log.join("|") === "window keydown p", "kept from the field: " + log.join("|");
	log.length = 0;
	deliverAppEvent(s, keyDown(65 as int32, 0 as uint32));
	deliverAppEvent(s, typed(97 as uint32, 0 as uint32));
	assert log.join("|") === "window keydown a|area 20|field a|text a", "let go on: " + log.join("|");
}

test "Enter, and Ctrl+Enter's line feed, are keys and no text: a multiline field gets one line break" {
	const log: string[] = [];
	const s = canvas(log);
	deliverAppEvent(s, mouse(AppEventType.MouseDown, 20.0, 20.0));
	const mark = log.length;
	deliverAppEvent(s, keyDown(257 as int32, 0 as uint32));
	deliverAppEvent(s, typed(13 as uint32, 0 as uint32));
	deliverAppEvent(s, keyDown(257 as int32, 2 as uint32));
	deliverAppEvent(s, typed(10 as uint32, 2 as uint32));
	assert log.slice(mark).join("|") === [
		"hub key 58 \"\"",
		"keydown Enter Enter \"\" mods=0 consumed=0 unshifted=0 repeat=false",
		"hub key 58 \"\"",
		"keydown Enter Enter \"\" mods=2 consumed=0 unshifted=0 repeat=false",
	].join("|"), log.slice(mark).join("|");

	let text = "";
	const field = openCanvas(element(
		<Void>
			<TextInput multiline autoFocus style={{ width: 200, height: 100 }} onChangeText={(t: string): void => { text = t; }} />
		</Void>
	));
	flush();
	deliverAppEvent(field, keyDown(257 as int32, 0 as uint32));
	deliverAppEvent(field, typed(13 as uint32, 0 as uint32));
	assert text === "\n", JSON.stringify(text);
}

test "AltGr, which a window reports as Ctrl+Alt, chooses a letter that is typed, and Ctrl alone types none" {
	let text = "";
	const field = openCanvas(element(
		<Void><TextInput autoFocus style={{ width: 200, height: 40 }} onChangeText={(t: string): void => { text = t; }} /></Void>
	));
	flush();
	deliverAppEvent(field, keyDown(81 as int32, 6 as uint32));
	deliverAppEvent(field, typed(64 as uint32, 6 as uint32));
	assert text === "@", JSON.stringify(text);
	deliverAppEvent(field, keyDown(81 as int32, 2 as uint32));
	deliverAppEvent(field, typed(113 as uint32, 2 as uint32));
	assert text === "@", JSON.stringify(text);
}

test "mouse, wheel and focus events reach the area in logical units with Ion's signs" {
	const log: string[] = [];
	const s = canvas(log);
	deliverAppEvent(s, mouse(AppEventType.MouseDown, 20.0, 40.0));
	deliverAppEvent(s, { ...mouse(AppEventType.MouseMove, 30.0, 40.0), mouseDx: 10.0 });
	deliverAppEvent(s, mouse(AppEventType.MouseUp, 30.0, 40.0));
	deliverAppEvent(s, { ...mouse(AppEventType.MouseScroll, 30.0, 40.0), scrollX: 1.0, scrollY: 2.0 });
	deliverAppEvent(s, event(AppEventType.Unfocused));
	deliverAppEvent(s, event(AppEventType.Focused));
	assert s.area.held === (0 as int32), "the button was released";
	assert log.join("|") === [
		"down 10,20 b1",
		"focus",
		"move 15,20",
		"up 15,20 b1",
		"wheel -1,2",
		"blur",
		"focus",
	].join("|"), log.join("|");
}

test "a sokol key code names the W3C code and Ion's key number, and an unknown one is Unidentified" {
	assert sokolKeyName(32 as int32).code === "Space" && sokolKeyName(32 as int32).key === (63 as int32), "Space";
	assert sokolKeyName(65 as int32).code === "KeyA" && sokolKeyName(65 as int32).key === (20 as int32), "KeyA";
	assert sokolKeyName(256 as int32).code === "Escape", "Escape";
	assert sokolKeyName(335 as int32).code === "NumpadEnter", "NumpadEnter";
	assert sokolKeyName(0 as int32).code === "Unidentified" && sokolKeyName(0 as int32).key === (0 as int32), "invalid";
}

test "an INVALID event is refused by name" {
	const s = canvas([]);
	let message = "";
	try {
		deliverAppEvent(s, event(AppEventType.Invalid));
	} catch (e) {
		message = (e as Error).message;
	}
	assert message === "sokol input: an event of type INVALID reached the canvas", message;
}

test "a mouse event's modifiers reach the pointer handler" {
	const log: string[] = [];
	const s = canvas(log);
	deliverAppEvent(s, { ...mouse(AppEventType.MouseDown, 20.0, 40.0), modifiers: 3 as uint32 });
	deliverAppEvent(s, mouse(AppEventType.MouseUp, 20.0, 40.0));
	deliverAppEvent(s, { ...mouse(AppEventType.MouseDown, 20.0, 40.0), modifiers: 2 as uint32 });
	const all = log.join("|");
	assert all.indexOf("down 10,20 b1 shift ctrl|") >= 0 && all.indexOf("down 10,20 b1 ctrl") >= 0 && all.indexOf("down 10,20 b1|") < 0, all;
}

test "an IME composition reaches the area as preedit, and its result as committed text" {
	const log: string[] = [];
	const s = canvas(log);
	deliverAppEvent(s, mouse(AppEventType.MouseDown, 20.0, 20.0));
	const mark = log.length;
	deliverAppEvent(s, { ...event(AppEventType.Preedit), text: "tie", cursor: 3 as int32 });
	deliverAppEvent(s, { ...event(AppEventType.Preedit), text: "tiê", cursor: 3 as int32 });
	assert s.area.composing, "the area is composing";
	deliverAppEvent(s, { ...event(AppEventType.Preedit), text: "", cursor: 0 as int32 });
	deliverAppEvent(s, { ...event(AppEventType.TextInput), text: "tiếng" });
	assert !s.area.composing, "an empty preedit ends the composition";
	assert log.slice(mark).join("|") === [
		"preedit tie@3",
		"preedit tiê@3",
		"preedit @0",
		"hub text tiếng",
		"textinput tiếng",
	].join("|"), log.slice(mark).join("|");
}

function point(id: int32, x: float32, y: float32): AppTouch {
	return { id: id as int64, x, y, changed: true };
}

function touch(s: SokolInput, type: AppEventType, id: int32, x: float32, y: float32): void {
	deliverAppEvent(s, { ...event(type), touches: [point(id, x, y)] });
}

test "a tap is a press and a release where the finger touched and lifted" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = canvas(log);
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 60.0);
	clock.advance(100);
	touch(s, AppEventType.TouchesEnded, 1 as int32, 42.0, 60.0);
	clock.step(40 as int32);
	assert log.join("|") === "down 20,30 b1|focus|up 21,30 b1", log.join("|");
	assert s.area.held === (0 as int32), "the tap released its button";
	setFrameDriver(null);
}

test "a tap hovers nothing: its pointer enters and leaves a view, and only a mouse hovers a Pressable" {
	const clock = useManualFrames();
	const log: string[] = [];
	const views: ViewHandle[] = [];
	const s = openCanvas(element(
		<Void>
			<View style={{ width: 200, height: 100, flexDirection: "row" }}>
				<Pressable style={{ width: 100, height: 100 }}
					onHoverIn={(): void => { log.push("hover in"); }} onHoverOut={(): void => { log.push("hover out"); }}
					onPress={(): void => { log.push("press"); }} />
				<View ref={(h: ViewHandle): void => { views.push(h); }} style={{ width: 100, height: 100 }}
					onPointerUp={(e: NeonEvent): void => { log.push(`up ${e.pointerType}`); }} />
			</View>
		</Void>
	));
	addEvent(s.area.vh.host, views[0].node, "onPointerEnter", (e: NeonEvent): void => { log.push(`enter ${e.pointerType}`); });
	addEvent(s.area.vh.host, views[0].node, "onPointerLeave", (e: NeonEvent): void => { log.push(`leave ${e.pointerType}`); });
	const tapAt = (id: int32, x: float32): void => {
		log.length = 0;
		touch(s, AppEventType.TouchesBegan, id, x, 60.0);
		clock.step(8 as int32);
		touch(s, AppEventType.TouchesEnded, id, x, 60.0);
		clock.step(40 as int32);
	};
	tapAt(1 as int32, 40.0);
	assert log.join("|") === "press", "a tap on the Pressable: " + log.join("|");
	tapAt(2 as int32, 240.0);
	assert log.join("|") === "enter touch|up touch|leave touch", "a tap on the view: " + log.join("|");

	log.length = 0;
	deliverAppEvent(s, mouse(AppEventType.MouseMove, 40.0, 60.0));
	drainInput(s.area);
	assert log.join("|") === "hover in", "a mouse right after a touch hovers: " + log.join("|");
	tapAt(3 as int32, 240.0);
	assert log.join("|") === "hover out|enter touch|up touch|leave touch", "a touch elsewhere ends the mouse's hover: " + log.join("|");
	setFrameDriver(null);
}

test "a touch whose lift an app keeps from its views leaves them all the same" {
	const clock = useManualFrames();
	const log: string[] = [];
	const views: ViewHandle[] = [];
	const s = openCanvas(element(
		<Void>
			<View style={{ width: 200, height: 100 }} onPointerUpCapture={(e: NeonEvent): void => { log.push(`kept ${e.pointerType}`); e.stopPropagation(); }}>
				<View ref={(h: ViewHandle): void => { views.push(h); }} style={{ width: 200, height: 100 }}
					onPointerUp={(): void => { log.push("up"); }} />
			</View>
		</Void>
	));
	addEvent(s.area.vh.host, views[0].node, "onPointerLeave", (e: NeonEvent): void => { log.push(`leave ${e.pointerType}`); });
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 60.0);
	clock.step(8 as int32);
	touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 60.0);
	clock.step(4 as int32);
	assert log.join("|") === "kept touch|leave touch", log.join("|");
	setFrameDriver(null);
}

test "a hold past the long-press timeout presses, and the drag that follows moves with the button held" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = canvas(log);
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 60.0);
	clock.step(30 as int32);
	assert log.join("|") === "down 20,30 b1|focus", "pressed in at 100 ms, no long press at 480 ms: " + log.join("|");
	clock.step(2 as int32);
	touch(s, AppEventType.TouchesMoved, 1 as int32, 80.0, 60.0);
	assert s.area.held === (1 as int32), "the button is held while the finger drags";
	touch(s, AppEventType.TouchesEnded, 1 as int32, 80.0, 60.0);
	assert log.join("|") === "down 20,30 b1|focus|move 40,30|up 40,30 b1", log.join("|");
	assert s.area.held === (0 as int32), "the lift released the button";
	setFrameDriver(null);
}

test "a held touch presses in at Flutter's kPressTimeout, 100 ms, before it lifts" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = canvas(log);
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 60.0);
	clock.step(6 as int32);
	assert log.length === 0, "96 ms is before the press-in: " + log.join("|");
	clock.step(1 as int32);
	assert log.join("|") === "down 20,30 b1|focus", "pressed in at 112 ms: " + log.join("|");
	touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 60.0);
	assert log.join("|") === "down 20,30 b1|focus|up 20,30 b1", log.join("|");
	assert s.area.held === (0 as int32), "the lift released the button";
	setFrameDriver(null);
}

test "a touch pan reaches no onWheel, which hears a mouse wheel in notches: only a ScrollView takes a touch drag" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = openCanvas(element(
		<Void>
			<View style={{ width: 200, height: 100 }}
				onWheel={(e: NeonEvent): void => { log.push(`${e.deltaMode === DOM_DELTA_PIXEL ? "pixel" : e.deltaMode === DOM_DELTA_LINE ? "line" : "?"} ${e.deltaX},${e.deltaY}`); }} />
		</Void>
	));
	deliverAppEvent(s, { ...mouse(AppEventType.MouseScroll, 30.0, 40.0), scrollX: 1.0, scrollY: 2.0 });
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 100.0);
	touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, 140.0);
	touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, 180.0);
	touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 180.0);
	clock.step(2 as int32);
	assert log.join("|") === "line -1,2", log.join("|");
	setFrameDriver(null);
}

test "a cancelled touch presses nothing, and a cancelled press-drag releases its button" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = canvas(log);
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 60.0);
	touch(s, AppEventType.TouchesCancelled, 1 as int32, 40.0, 60.0);
	clock.step(40 as int32);
	assert log.length === 0, "a cancel before the timeout is no tap and no long press: " + log.join("|");
	touch(s, AppEventType.TouchesBegan, 2 as int32, 40.0, 60.0);
	clock.step(32 as int32);
	touch(s, AppEventType.TouchesCancelled, 2 as int32, 40.0, 60.0);
	assert log.join("|") === "down 20,30 b1|focus|up 20,30 b1", log.join("|");
	assert s.area.held === (0 as int32), "no press leaks past the cancel";
	setFrameDriver(null);
}

test "an area hears a quick pull raw: down when the finger lands, a frame's moves as one, up at the lift, while no View is pressed" {
	const clock = useManualFrames();
	const tree: string[] = [];
	const s = canvas(tree);
	deliverResize(s.area, 1080 as int32, 2400 as int32, 3.0);
	const heard: string[] = [];
	const off = s.area.hub.handle.onPointer((e: AreaPointerEvent): void => {
		const what = e.kind === AreaPointerKind.Motion ? "move" : e.kind === AreaPointerKind.Leave ? "leave" : e.pressed ? "down" : "up";
		heard.push(`${what} ${e.pixelX},${e.pixelY} by ${e.dx},${e.dy} ${e.device === AreaPointerDevice.Touch ? "touch" : "mouse"}`);
	});
	touch(s, AppEventType.TouchesBegan, 1 as int32, 818.0, 977.0);
	assert heard.join("|") === "down 818,977 by 0,0 touch", "at once: " + heard.join("|");
	touch(s, AppEventType.TouchesMoved, 1 as int32, 819.0, 970.0);
	touch(s, AppEventType.TouchesMoved, 1 as int32, 821.0, 951.0);
	assert heard.length === 1, "moves wait for their frame: " + heard.join("|");
	clock.step(1 as int32);
	assert heard.slice(1).join("|") === "move 821,951 by 3,-26 touch", "under the slop, as one: " + heard.join("|");
	for (let i = 1; i <= 10; i += 1) {
		touch(s, AppEventType.TouchesMoved, 1 as int32, (821.0 + 6.0 * i) as float32, (951.0 - 65.0 * i) as float32);
		if (i < 10) { clock.step(1 as int32); }
	}
	touch(s, AppEventType.TouchesEnded, 1 as int32, 885.0, 299.0);
	assert heard.length === 13, `down, eleven moves, up: ${heard.length}`;
	assert heard.slice(11).join("|") === "move 881,301 by 6,-65 touch|up 885,299 by 0,0 touch", "the last move precedes the lift: " + heard.slice(11).join("|");
	assert tree.length === 0, "the pull is no tap: " + tree.join("|");
	touch(s, AppEventType.TouchesBegan, 2 as int32, 30.0, 30.0);
	touch(s, AppEventType.TouchesBegan, 3 as int32, 90.0, 90.0);
	touch(s, AppEventType.TouchesMoved, 3 as int32, 95.0, 95.0);
	clock.step(1 as int32);
	touch(s, AppEventType.TouchesCancelled, 2 as int32, 30.0, 30.0);
	touch(s, AppEventType.TouchesEnded, 3 as int32, 95.0, 95.0);
	assert heard.slice(13).join("|") === "down 30,30 by 0,0 touch|leave 30,30 by 0,0 touch", "the first finger alone, and a cancel is a leave: " + heard.slice(13).join("|");
	off();
	setFrameDriver(null);
}

function touches(log: string[], name: string): { onTouchStart: (e: NeonEvent) => void; onTouchMove: (e: NeonEvent) => void; onTouchEnd: (e: NeonEvent) => void; onTouchCancel: (e: NeonEvent) => void } {
	const say = (what: string): ((e: NeonEvent) => void) => (e: NeonEvent): void => { log.push(`${name} ${what} ${e.locationX},${e.locationY}`); };
	return { onTouchStart: say("start"), onTouchMove: say("move"), onTouchEnd: say("end"), onTouchCancel: say("cancel") };
}

test "a View hears a finger's touch as React Native sends it: the start at the down, a frame's moves as one, past the slop too, and the end" {
	const clock = useManualFrames();
	const log: string[] = [];
	const t = touches(log, "view");
	const s = openCanvas(element(
		<Void>
			<View style={{ width: 100, height: 100, marginLeft: 10 }} onTouchStart={t.onTouchStart} onTouchMove={t.onTouchMove}
				onTouchEnd={t.onTouchEnd} onTouchCancel={t.onTouchCancel} />
		</Void>
	));
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 60.0);
	assert log.join("|") === "view start 10,30", "at the down: " + log.join("|");
	touch(s, AppEventType.TouchesMoved, 1 as int32, 50.0, 60.0);
	touch(s, AppEventType.TouchesMoved, 1 as int32, 60.0, 60.0);
	clock.step(1 as int32);
	touch(s, AppEventType.TouchesMoved, 1 as int32, 260.0, 60.0);
	touch(s, AppEventType.TouchesEnded, 1 as int32, 280.0, 60.0);
	assert log.slice(1).join("|") === "view move 20,30|view move 120,30|view end 130,30", "its own touch, outside its box too: " + log.join("|");
	touch(s, AppEventType.TouchesBegan, 2 as int32, 40.0, 60.0);
	touch(s, AppEventType.TouchesCancelled, 2 as int32, 40.0, 60.0);
	assert log.slice(4).join("|") === "view start 10,30|view cancel 10,30", log.join("|");
	setFrameDriver(null);
}

test "a scroller that wins the touch cancels it for the content, and one a responder blocks never wins" {
	const clock = useManualFrames();
	for (const blocks of [false, true]) {
		const log: string[] = [];
		const s = openCanvas(element(
			<Void>
				<ScrollView style={{ width: 200, height: 100 }}>
					<View style={{ width: 200, height: 400 }}
						onStartShouldSetResponder={(e: NeonEvent): boolean => true}
						onResponderGrant={(e: NeonEvent): boolean => { log.push("grant"); return blocks; }}
						onResponderMove={(e: NeonEvent): void => { log.push(`move ${e.y}`); }}
						onResponderRelease={(e: NeonEvent): void => { log.push("release"); }}
						onResponderTerminate={(e: NeonEvent): void => { log.push("terminate"); }} />
				</ScrollView>
			</Void>
		));
		touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 180.0);
		touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, 160.0);
		clock.step(1 as int32);
		touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, 120.0);
		clock.step(1 as int32);
		touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, 80.0);
		clock.step(1 as int32);
		const scrolled = scrollOf(s) > 0.0;
		touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 80.0);
		clock.runAll();
		assert log.join("|") === (blocks ? "grant|move 80|move 60|move 40|release" : "grant|move 80|terminate"), `blocks ${blocks}: ${log.join("|")}`;
		assert scrolled === !blocks, `blocks ${blocks}: scrolled ${scrolled}`;
	}
	setFrameDriver(null);
}

test "a Pressable under a finger presses at the down, keeps the press inside its rect, and loses it to a scroller" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = openCanvas(element(
		<Void>
			<ScrollView style={{ width: 200, height: 100 }}>
				<Pressable style={{ width: 200, height: 400 }} onPressIn={(): void => { log.push("in"); }}
					onPressOut={(): void => { log.push("out"); }} onPress={(): void => { log.push("press"); }} />
			</ScrollView>
		</Void>
	));
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 60.0);
	assert log.join("|") === "in", "at the down: " + log.join("|");
	touch(s, AppEventType.TouchesEnded, 1 as int32, 42.0, 60.0);
	assert log.join("|") === "in|press", "a tap presses once: " + log.join("|");
	touch(s, AppEventType.TouchesBegan, 2 as int32, 40.0, 60.0);
	touch(s, AppEventType.TouchesMoved, 2 as int32, 120.0, 60.0);
	touch(s, AppEventType.TouchesEnded, 2 as int32, 120.0, 60.0);
	assert log.join("|") === "in|press|in|press", "40 points along it, no scroller of that axis: " + log.join("|");
	touch(s, AppEventType.TouchesBegan, 3 as int32, 40.0, 180.0);
	touch(s, AppEventType.TouchesMoved, 3 as int32, 40.0, 120.0);
	touch(s, AppEventType.TouchesEnded, 3 as int32, 40.0, 120.0);
	clock.runAll();
	await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 200); });
	assert log.join("|") === "in|press|in|press|in|out", "the scroller took it, and the press ended with no click: " + log.join("|");
	setFrameDriver(null);
}

test "a lift makes its press before it ends the touch, so what onPress opens or focuses keeps the focus" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = openCanvas(element(
		<Void>
			<View style={{ width: 200, height: 100 }} focusable onFocus={(): void => { log.push("focus"); }} onBlur={(): void => { log.push("blur"); }}
				onPointerDown={(e: NeonEvent): void => { log.push("down"); }} onPointerUp={(e: NeonEvent): void => { log.push("up"); }}
				onTouchStart={(e: NeonEvent): void => { log.push("start"); }} onTouchEnd={(e: NeonEvent): void => { log.push("end"); }}>
				<Pressable style={{ width: 200, height: 100 }} onPress={(): void => { log.push("press"); }} />
			</View>
		</Void>
	));
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 60.0);
	touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 60.0);
	assert log.join("|") === "start|down|focus|up|press|end", "a quick tap: " + log.join("|");
	log.length = 0;
	touch(s, AppEventType.TouchesBegan, 2 as int32, 40.0, 60.0);
	clock.step(12 as int32);
	touch(s, AppEventType.TouchesEnded, 2 as int32, 40.0, 60.0);
	assert log.join("|") === "start|down|up|press|end", "a held one: " + log.join("|");
	setFrameDriver(null);
}

test "a finger on a layer that takes the press is cancelled for the content around it" {
	const clock = useManualFrames();
	const log: string[] = [];
	const taking: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		const area = useContext(getVoidAreaContext()) as VoidArea;
		onCleanup(area.hub.addLayer({
			anchor: layerAnchor(area, host, parent, before),
			layout: (width: int32, height: int32): void => {},
			prepare: (width: int32, height: int32): void => {},
			draw: (): void => {},
			hit: (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent): boolean => {
				if (kind === AreaPointerKind.Button) { log.push(e.pressed ? "layer down" : "layer up"); }
				return true;
			},
		}));
	};
	const s = openCanvas(element(
		<Void>
			<Pressable style={{ width: 200, height: 100 }} onPressIn={(): void => { log.push("in"); }} onPress={(): void => { log.push("press"); }}>
				{taking}
			</Pressable>
		</Void>
	));
	s.area.vh.setLayers((): AreaLayer[] => s.area.hub.layers());
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 60.0);
	touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 60.0);
	clock.step(1 as int32);
	assert log.join("|") === "in|layer down|layer up", log.join("|");
	setFrameDriver(null);
}

test "a touch that moves without having begun is refused by name" {
	const clock = useManualFrames();
	const s = canvas([]);
	let message = "";
	try {
		touch(s, AppEventType.TouchesMoved, 7 as int32, 40.0, 60.0);
	} catch (e) {
		message = (e as Error).message;
	}
	assert message === "sokol touch: touch 7 moved but never began", message;
	setFrameDriver(null);
}

test "the window's text input is on while a node that places the IME holds focus, and off after" {
	const clock = useManualFrames();
	const s = openCanvas(element(
		<Void>
			<View style={{ width: 200, height: 50 }} focusable imeRect={{ x: 0, y: 0, width: 2, height: 16 }} />
			<View style={{ width: 200, height: 50 }} focusable />
		</Void>
	));
	const calls: string[] = [];
	const set = (on: boolean): void => { calls.push(on ? "on" : "off"); };
	syncTextInput(s.area, set);
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 40.0);
	touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 40.0);
	syncTextInput(s.area, set);
	syncTextInput(s.area, set);
	touch(s, AppEventType.TouchesBegan, 2 as int32, 40.0, 160.0);
	touch(s, AppEventType.TouchesEnded, 2 as int32, 40.0, 160.0);
	syncTextInput(s.area, set);
	assert calls.join("|") === "on|off", calls.join("|");
	setFrameDriver(null);
}

test "a focused View's imeRect that goes away and comes back turns the input method off and on" {
	const clock = useManualFrames();
	const [insert, setInsert] = createSignal(true);
	const s = openCanvas(element(
		<Void>
			<View style={{ width: 200, height: 50 }} focusable imeRect={insert() ? { x: 0, y: 0, width: 2, height: 16 } : null} />
		</Void>
	));
	const calls: string[] = [];
	const follow = (): void => { flush(); syncTextInput(s.area, (on: boolean): void => { calls.push(on ? "on" : "off"); }, false); };
	s.area.textInput = true;
	follow();
	assert calls.length === 0, "nothing holds the focus, so the area's own onText keeps composing";
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 40.0);
	touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 40.0);
	follow();
	assert calls.length === 0, "the focused View places the caret";
	setInsert(false);
	follow();
	follow();
	setInsert(true);
	follow();
	assert calls.join("|") === "off|on", calls.join("|");
	setFrameDriver(null);
}

// A 200 x 100 point window holding a vertical ScrollView of 1000 points, whose content logs the presses it hears.
function scroller(log: string[]): SokolInput {
	return openCanvas(element(
		<Void>
			<ScrollView style={{ width: 200, height: 100 }}>
				<View style={{ width: 200, height: 1000 }}
					onPointerDown={(e: NeonEvent): void => { log.push(`down ${e.x},${e.y}`); }}
					onPointerUp={(e: NeonEvent): void => { log.push(`up ${e.x},${e.y}`); }}
					onTouchCancel={(e: NeonEvent): void => { log.push("cancel"); }} />
			</ScrollView>
		</Void>
	));
}

function scrollOf(s: SokolInput): number {
	const vh = s.area.vh;
	const view = vh.tree.childrenOf(vh.root as VoidNode)[0];
	return ((view.scroller as NodeRef).scroll().y) as number;
}

// Six moves of 10 points up, 16 ms apart, from y = 90 points, the last at 30: about 625 points/s when the finger lifts.
function flingUp(s: SokolInput, clock: ManualFrames, id: int32): void {
	touch(s, AppEventType.TouchesBegan, id, 40.0, 180.0);
	for (let i = 1; i <= 6; i += 1) {
		clock.advance(16);
		touch(s, AppEventType.TouchesMoved, id, 40.0, (180 - 20 * i) as float32);
	}
	touch(s, AppEventType.TouchesEnded, id, 40.0, 60.0);
}

test "a touch drag past the slop drags the ScrollView under it and presses nothing" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = scroller(log);
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 180.0);
	touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, 150.0);
	assert scrollOf(s) === 0.0, "15 points is inside the slop";
	touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, 140.0);
	assert scrollOf(s) === 0.0, "the move that crosses the slop starts the drag and moves nothing, as Flutter's DragStartBehavior.start";
	for (let i = 1; i <= 4; i += 1) {
		clock.advance(16);
		touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, (140 - 20 * i) as float32);
	}
	const dragged = scrollOf(s);
	assert dragged > 30.0 && dragged <= 40.0, `four moves of 10 points, less what the physics' motion threshold eats: ${dragged}`;
	clock.advance(60);
	touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 60.0);
	clock.runAll();
	assert scrollOf(s) === dragged, `a finger that stopped before it lifted leaves no fling: ${scrollOf(s)}`;
	assert log.join("|") === "cancel", "the content lost the finger to the scroller, and nothing was pressed: " + log.join("|");
	assert !framePending();
	setFrameDriver(null);
}

test "a drag that wins after the press-in cancels the press, clicks nothing, and drags the ScrollView" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = scroller(log);
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 180.0);
	clock.step(7 as int32);
	assert log.join("|") === "down 20,90", "pressed in: " + log.join("|");
	touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, 140.0);
	assert log.join("|") === "down 20,90|cancel", "the drag cancels the press: " + log.join("|");
	for (let i = 1; i <= 4; i += 1) {
		clock.advance(16);
		touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, (140 - 20 * i) as float32);
	}
	touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 60.0);
	clock.runAll();
	assert scrollOf(s) > 30.0 && log.join("|") === "down 20,90|cancel", `dragged ${scrollOf(s)}, no up: ${log.join("|")}`;
	assert s.area.held === (0 as int32), "the cancel released the button";
	setFrameDriver(null);
}

test "a drag released with speed flings the ScrollView, which coasts farther and stops" {
	const clock = useManualFrames();
	const s = scroller([]);
	flingUp(s, clock, 1 as int32);
	const released = scrollOf(s);
	clock.step(10 as int32);
	const coasting = scrollOf(s);
	assert coasting > released, `the fling keeps the drag's direction: ${released} then ${coasting}`;
	const frames = clock.runAll();
	assert scrollOf(s) > coasting && frames > 5 && !framePending(), `it coasts, then stops running frames: ${scrollOf(s)} after ${frames}`;
	setFrameDriver(null);
}

test "B4: a touch during the fling stops it and is no tap; a tap once it stopped lands" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = scroller(log);
	flingUp(s, clock, 1 as int32);
	clock.step(5 as int32);
	touch(s, AppEventType.TouchesBegan, 2 as int32, 40.0, 100.0);
	const caught = scrollOf(s);
	clock.step(5 as int32);
	touch(s, AppEventType.TouchesEnded, 2 as int32, 40.0, 100.0);
	clock.runAll();
	assert scrollOf(s) === caught && log.join("|") === "cancel", `the touch held the fling, and the content heard only the first one's cancel: ${caught} ${scrollOf(s)} ${log.join("|")}`;
	touch(s, AppEventType.TouchesBegan, 3 as int32, 40.0, 100.0);
	touch(s, AppEventType.TouchesEnded, 3 as int32, 40.0, 100.0);
	assert log.length === 3 && log[1].startsWith("down "), `the next tap lands: ${log.join("|")}`;
	assert !framePending();
	setFrameDriver(null);
}

test "B2: a mostly vertical pan over a horizontal ScrollView inside a vertical one scrolls the vertical one" {
	const clock = useManualFrames();
	const s = openCanvas(element(
		<Void>
			<ScrollView style={{ width: 200, height: 100 }}>
				<ScrollView horizontal style={{ width: 200, height: 60 }}>
					<View style={{ width: 600, height: 60 }} />
				</ScrollView>
				<View style={{ width: 200, height: 900 }} />
			</ScrollView>
		</Void>
	));
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 100.0);
	for (let i = 1; i <= 5; i += 1) {
		clock.advance(16);
		touch(s, AppEventType.TouchesMoved, 1 as int32, (40 - 2 * i) as float32, (100 - 20 * i) as float32);
	}
	clock.advance(60);
	touch(s, AppEventType.TouchesEnded, 1 as int32, 30.0, 0.0);
	const vh = s.area.vh;
	const outer = vh.tree.childrenOf(vh.root as VoidNode)[0];
	const inner = vh.tree.childrenOf(vh.tree.childrenOf(outer)[0])[0];
	assert (inner.scroller as NodeRef).scroll().x === 0.0, `the horizontal list kept still: ${(inner.scroller as NodeRef).scroll().x}`;
	assert (outer.scroller as NodeRef).scroll().y > 20.0, `the vertical one took the pan: ${(outer.scroller as NodeRef).scroll().y}`;
	setFrameDriver(null);
}

test "B3: a fling that reaches the end of an inner ScrollView stops there, and the outer one never moves" {
	const clock = useManualFrames();
	const s = openCanvas(element(
		<Void>
			<ScrollView style={{ width: 200, height: 100 }}>
				<ScrollView style={{ width: 200, height: 100 }}>
					<View style={{ width: 200, height: 140 }} />
				</ScrollView>
				<View style={{ width: 200, height: 900 }} />
			</ScrollView>
		</Void>
	));
	flingUp(s, clock, 1 as int32);
	clock.runAll();
	const vh = s.area.vh;
	const outer = vh.tree.childrenOf(vh.root as VoidNode)[0];
	const inner = vh.tree.childrenOf(vh.tree.childrenOf(outer)[0])[0];
	assert (inner.scroller as NodeRef).scroll().y === 40.0, `the inner list ends at its end: ${(inner.scroller as NodeRef).scroll().y}`;
	assert (outer.scroller as NodeRef).scroll().y === 0.0, `nothing chained to the outer one: ${(outer.scroller as NodeRef).scroll().y}`;
	assert !framePending(), "and no frames run on";
	setFrameDriver(null);
}

test "two fingers drag the ScrollView by their average" {
	const clock = useManualFrames();
	const s = scroller([]);
	deliverAppEvent(s, { ...event(AppEventType.TouchesBegan), touches: [point(1 as int32, 40.0, 180.0), point(2 as int32, 100.0, 180.0)] });
	for (let i = 1; i <= 4; i += 1) {
		clock.advance(16);
		const y = (180 - 20 * i) as float32;
		deliverAppEvent(s, { ...event(AppEventType.TouchesMoved), touches: [point(1 as int32, 40.0, y), point(2 as int32, 100.0, y)] });
	}
	const both = scrollOf(s);
	for (let i = 1; i <= 2; i += 1) {
		clock.advance(16);
		touch(s, AppEventType.TouchesMoved, 2 as int32, 100.0, (100 - 20 * i) as float32);
	}
	const one = scrollOf(s) - both;
	assert one > 9.0 && one <= 10.0, `one finger of two moving 20 points drags by half of it: ${one}`;
	clock.advance(60);
	deliverAppEvent(s, { ...event(AppEventType.TouchesEnded), touches: [point(1 as int32, 40.0, 100.0), point(2 as int32, 100.0, 60.0)] });
	setFrameDriver(null);
}

test "a released area cancels its drag and a pending long press" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = scroller(log);
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 180.0);
	for (let i = 1; i <= 4; i += 1) {
		clock.advance(16);
		touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, (180 - 20 * i) as float32);
	}
	s.touch.stop();
	clock.runAll();
	assert !framePending(), "the cancelled drag settles without a fling";
	const holding = scroller(log);
	touch(holding, AppEventType.TouchesBegan, 2 as int32, 80.0, 60.0);
	holding.touch.stop();
	const mark = log.length;
	clock.step(60 as int32);
	assert log.length === mark, "no long press reaches the released area: " + log.slice(mark).join("|");
	assert !framePending(), "no long-press frame stays requested";
	setFrameDriver(null);
}

test "a fling is part of what motionSettle waits for, until it stops" {
	const clock = useManualFrames();
	const s = scroller([]);
	touch(s, AppEventType.TouchesBegan, 1 as int32, 40.0, 180.0);
	for (let i = 1; i <= 6; i += 1) {
		clock.advance(16);
		touch(s, AppEventType.TouchesMoved, 1 as int32, 40.0, (180 - 20 * i) as float32);
	}
	assert motionSettle().settleAt === clock.time, "a held finger is no motion";
	touch(s, AppEventType.TouchesEnded, 1 as int32, 40.0, 60.0);
	clock.step(1 as int32);
	const flung = motionSettle().settleAt - clock.time;
	assert flung > 100 && flung < 5000, `a fling of 625 points/s settles ahead, sooner under macOS's fast deceleration: ${flung}`;
	clock.runAll();
	assert motionSettle().settleAt === clock.time, `a fling that stopped settles now: ${motionSettle().settleAt - clock.time}`;
	setFrameDriver(null);
}

test "a scope's touch contact moved over its own event times flings, though the clock never moved" {
	const clock = useManualFrames();
	const s = scroller([]);
	const vh = s.area.vh;
	const view = vh.tree.childrenOf(vh.root as VoidNode)[0];
	const opened = openDevScope(vh.host, view as unknown as HostNode);
	if (!opened.ok) { throw new Error("the scope did not open"); }
	const scope = opened.value;
	const tree = scopeTree(scope, { maxNodes: 10 as int32, maxDepth: 4 as int32 });
	if (!tree.ok) { throw new Error(tree.error.detail); }
	const down = scopeDown(scope, tree.value.root.ref, { touch: true });
	if (!down.ok) { throw new Error(down.error.detail); }
	const contact = down.value;
	const start = clock.time;
	for (let i = 1; i <= 6; i += 1) {
		const moved = scopeMove(contact, contact.x, (contact.y - 10.0 * i) as float32, start + 16 * i);
		if (!moved.ok) { throw new Error(moved.error.detail); }
	}
	assert clock.time === start, "the moves did not move the clock";
	const up = scopeUp(contact);
	if (!up.ok) { throw new Error(up.error.detail); }
	const released = scrollOf(s);
	clock.step(1 as int32);
	assert motionSettle().settleAt > clock.time + 200, `the fling settles ahead: ${motionSettle().settleAt - clock.time}`;
	clock.runAll();
	assert scrollOf(s) > released, `the fling scrolled after the up: ${released} then ${scrollOf(s)}`;
	setFrameDriver(null);
}

test "a scripted finger lands at the point it names, for the nodes there and for the listener of the <Void> around them" {
	const log: string[] = [];
	const say = (name: string): ((e: NeonEvent) => void) => (e: NeonEvent): void => { log.push(`${name} ${Math.round(e.x)},${Math.round(e.y)}`); };
	const s = openCanvas(element(
		<Void><View style={{ width: 200, height: 100 }}>
			<Void style={{ marginLeft: 50, width: 150, height: 100 }} ref={(area: VoidAreaHandle): void => {
				area.onPointer((e: AreaPointerEvent): void => {
					if (e.kind === AreaPointerKind.Button) { log.push(`area ${e.device === AreaPointerDevice.Touch ? "finger" : "mouse"} ${e.pressed ? "down" : "up"} ${Math.round(e.pixelX)},${Math.round(e.pixelY)}`); }
				});
			}}><View style={{ width: 150, height: 100 }} onTouchStart={say("start")} onTouchEnd={say("end")} /></Void>
		</View></Void>
	));
	const vh = s.area.vh;
	const opened = openDevScope(vh.host, vh.tree.childrenOf(vh.root as VoidNode)[0] as unknown as HostNode);
	if (!opened.ok) { throw new Error("the scope did not open"); }
	const tree = scopeTree(opened.value, { maxNodes: 10 as int32, maxDepth: 4 as int32 });
	if (!tree.ok) { throw new Error(tree.error.detail); }
	const down = scopeDown(opened.value, tree.value.root.ref, { touch: true, at: { x: 70.0, y: 30.0 } });
	if (!down.ok) { throw new Error(down.error.detail); }
	const up = scopeUp(down.value);
	if (!up.ok) { throw new Error(up.error.detail); }
	const scale = s.area.scale;
	const area = `${Math.round(20 * scale)},${Math.round(30 * scale)}`;
	for (const wanted of ["start 70,30", "end 70,30", `area finger down ${area}`, `area finger up ${area}`]) { assert log.includes(wanted), `${wanted} is not in ${log.join(" | ")}`; }
}

function pad(s: SokolInput, phase: TrackpadPhase, momentum: boolean, dy: float64): void {
	s.touch.trackpadScroll(phase, momentum, 80.0, 100.0, 0.0, dy, 0 as BitSet<AreaKeyMod>);
}

test "a trackpad scroll over a ScrollView drags it, its release flings, and the momentum events after it are dropped" {
	const clock = useManualFrames();
	const s = scroller([]);
	pad(s, TrackpadPhase.Began, false, 0.0);
	for (let i = 1; i <= 6; i += 1) {
		clock.advance(16);
		pad(s, TrackpadPhase.Changed, false, -20.0);
	}
	const dragged = scrollOf(s);
	assert dragged > 30.0 && dragged <= 40.0, `four of six moves of 10 points past the slop: ${dragged}`;
	pad(s, TrackpadPhase.Ended, false, 0.0);
	clock.step(3 as int32);
	for (let i = 1; i <= 20; i += 1) {
		pad(s, i === 1 ? TrackpadPhase.Began : TrackpadPhase.Changed, true, -400.0);
		clock.step(1 as int32);
	}
	pad(s, TrackpadPhase.Ended, true, 0.0);
	clock.runAll();
	const flung = scrollOf(s);
	assert flung > dragged && flung < dragged + 400.0, `the fling coasted on its own, and twenty momentum events of 200 points moved nothing: ${dragged} then ${flung}`;
	assert !framePending();
	setFrameDriver(null);
}

test "a trackpad scroll over no ScrollView stays a wheel, momentum included" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = openCanvas(element(
		<Void>
			<View style={{ width: 200, height: 100 }} onWheel={(e: NeonEvent): void => { log.push(`${e.deltaY}`); }} />
		</Void>
	));
	pad(s, TrackpadPhase.Began, false, 0.0);
	pad(s, TrackpadPhase.Changed, false, 6.0);
	clock.step(1 as int32);
	pad(s, TrackpadPhase.Ended, false, 0.0);
	pad(s, TrackpadPhase.Began, true, 4.0);
	clock.step(1 as int32);
	assert log.join("|") === "3|2", log.join("|");
	setFrameDriver(null);
}

test "a trackpad drag past the top of a ScrollView resists and springs back where the platform bounces, and stops at 0 where it clamps" {
	const clock = useManualFrames();
	const s = scroller([]);
	pad(s, TrackpadPhase.Began, false, 0.0);
	let least = 0.0;
	for (let i = 1; i <= 8; i += 1) {
		clock.advance(16);
		pad(s, TrackpadPhase.Changed, false, 40.0);
		least = Math.min(least, scrollOf(s));
	}
	clock.advance(80);
	pad(s, TrackpadPhase.Ended, false, 0.0);
	when (macos || ios) {
		assert least < -10.0 && least > -120.0, `six moves of 20 points pull the top down with resistance: ${least}`;
		const frames = clock.runAll();
		assert scrollOf(s) === 0.0 && frames < 60, `it springs back to the top within a second: ${scrollOf(s)} after ${frames} frames`;
	} else {
		assert least === 0.0, `a clamping platform stops at the top: ${least}`;
	}
	setFrameDriver(null);
}


test "a ListWheelScrollView on Void snaps to an item after a fling, through the momentum end the core fires" {
	const clock = useManualFrames();
	const labels: string[] = [];
	for (let i = 0; i < 40; i += 1) { labels.push(`h${i}`); }
	let selected: number = -1;
	const s = openCanvas(element(
		<Void>
			<ListWheelScrollView data={labels} itemExtent={40} style={{ width: 200, height: 100 }}
				onSelectedItemChanged={(index: number): void => { selected = index; }}
				renderItem={(info: WheelRenderItemInfo<string>): NeonNode => element(<Text>{info.item}</Text>)} />
		</Void>
	));
	s.area.vh.layout(s.area.logicalWidth(), s.area.logicalHeight());
	flingUp(s, clock, 1 as int32);
	for (let i = 0; i < 2000 && framePending(); i += 1) {
		clock.step(1 as int32);
		s.area.vh.layout(s.area.logicalWidth(), s.area.logicalHeight());
	}
	const at = scrollOf(s);
	assert at > 0.0 && at % 40.0 === 0.0 && selected === Math.round(at / 40.0), `it came to rest on an item: ${at}, selected ${selected}`;
	setFrameDriver(null);
}


interface GridCard {
	id: string;
}

test "a FlatList of 104 cards in 5 columns in a window area settles its frames, and a fling over it settles too" {
	const clock = useManualFrames();
	const cards: GridCard[] = [];
	for (let i = 0; i < 104; i += 1) { cards.push({ id: `c${i}` }); }
	const s = openCanvas(element(<Void>
		<View style={{ flex: 1 }}>
			<FlatList data={cards} numColumns={5} columnWrapperStyle={{ columnGap: 4, paddingBottom: 4 }}
				contentContainerStyle={{ padding: 8 }} showsVerticalScrollIndicator={false}
				renderItem={(info: ListRenderItemInfo<GridCard>): NeonNode => element(<View style={{ width: 70, height: 100 }}><Text>{info.item.id}</Text></View>)} />
		</View>
	</Void>));
	const area = s.area;
	for (let i = 0; i < 5; i += 1) { area.vh.layout(area.logicalWidth(), area.logicalHeight()); clock.step(1 as int32); }
	const mounted = clock.runAll();
	assert mounted < 1000, `the mount settles its frames: ${mounted}`;
	touch(s, AppEventType.TouchesBegan, 1 as int32, 100.0, 150.0);
	for (let i = 1; i <= 6; i += 1) {
		clock.advance(16);
		touch(s, AppEventType.TouchesMoved, 1 as int32, 100.0, (150 - 20 * i) as float32);
		area.vh.layout(area.logicalWidth(), area.logicalHeight());
	}
	touch(s, AppEventType.TouchesEnded, 1 as int32, 100.0, 30.0);
	let ran = 0;
	for (let i = 0; i < 400 && (framePending() || ran === 0); i += 1) {
		clock.step(1 as int32);
		area.vh.layout(area.logicalWidth(), area.logicalHeight());
		ran += 1;
	}
	assert !framePending(), `the fling and the list settle within 400 frames: ${ran}`;
	setFrameDriver(null);
}

test "a wrapping grid of 104 Texts with a text stroke settles its frames in a window area" {
	when (voidTextOutline) {
		const clock = useManualFrames();
		const stats: string[] = [];
		for (let i = 0; i < 104; i += 1) { stats.push(`${i}`); }
		const s = openCanvas(element(<Void>
			<ScrollView style={{ flex: 1 }} contentContainerStyle={{ flexDirection: "row", flexWrap: "wrap", gap: 4 }}>
				{stats.map((stat: string): NeonNode => element(<View style={{ width: 70, height: 100 }}>
					<Text style={{ fontSize: 14, color: "#ffffff", textStrokeWidth: 15, textStrokeColor: "#000000" }}>{stat}</Text>
					<Text style={{ fontSize: 14, color: "#ffffff", textStrokeWidth: 0, textStrokeColor: "#000000" }}>{stat}</Text>
				</View>))}
			</ScrollView>
		</Void>));
		const area = s.area;
		let frames = 0;
		for (let i = 0; i < 600 && (framePending() || frames === 0); i += 1) {
			area.vh.layout(area.logicalWidth(), area.logicalHeight());
			clock.step(1 as int32);
			frames += 1;
		}
		assert !framePending(), `the grid settles within 600 frames: ${frames}`;
		setFrameDriver(null);
	}
}

test "a key whose onKeyDown prevents its default does not type, not even the second letter it brings" {
	const log: string[] = [];
	const s = openCanvas(element(<Void>
		<View onKeyDown={(e: NeonEvent): void => { log.push(`around ${e.key} ${e.defaultPrevented}`); }}>
			<TextInput autoFocus={true} style={{ width: 100, height: 24 }}
				onKeyDown={(e: NeonEvent): void => { if (e.key === "x" || e.key === "^") { e.preventDefault(); } }}
				onKeyPress={(e: NeonEvent): void => { log.push(`press ${e.key}`); }}
				onChangeText={(t: string): void => { log.push(`text ${t}`); }} />
		</View>
	</Void>));
	const strike = (keyCode: int32, chars: string): void => {
		deliverAppEvent(s, keyDown(keyCode, 0 as uint32));
		for (let i = 0; i < chars.length; i += 1) { deliverAppEvent(s, typed(chars.charCodeAt(i) as uint32, 0 as uint32)); }
		deliverAppEvent(s, keyUp(keyCode));
		flush();
	};
	strike(65 as int32, "a");
	strike(88 as int32, "x");
	strike(87 as int32, "^w");
	strike(66 as int32, "b");
	assert log.join("|") === "around a false|press a|text a|around x true|around ^ true|around b false|press b|text ab", log.join("|");
}

function square(): MeshData {
	let data: MeshData = MeshData.empty();
	const white: Rgba = { red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0 };
	const corner = (x: float32, y: float32): int32 => try addVertex(data, vec3(x, y, 0.0), vec3(0.0, 0.0, 1.0), white) catch 0;
	const a = corner(-1.0, -1.0);
	const b = corner(1.0, -1.0);
	const c = corner(1.0, 1.0);
	const d = corner(-1.0, 1.0);
	const _lower: int32 = try addTriangle(data, a, b, c) catch 0;
	const _upper: int32 = try addTriangle(data, a, c, d) catch 0;
	return data;
}

interface SceneInList {
	input: SokolInput;
	eye: () => string;
}

// A 200 x 100 point window holding a vertical ScrollView, whose first 100 points are a scene with a square in its middle.
function sceneInList(log: string[], orbits: boolean, enableRotate: boolean = true): SceneInList {
	const scenes: Scene3DHandle[] = [];
	let mesh: MeshId = NO_MESH;
	const input = openCanvas(element(
		<Void>
			<ScrollView style={{ width: 200, height: 100 }}>
				<Void style={{ width: 200, height: 100 }}>
					<Scene3D ref={(h: Scene3DHandle): void => {
						scenes.push(h);
						mesh = added(h.context, litShape());
						h.context.meshData[mesh.index] = square();
					}}>
						<Camera3D position={vec3(0.0, 0.0, 5.0)} />
						<Mesh mesh={mesh} onPress={(e: Pointer3DEvent): void => { log.push("mesh"); }} />
						{orbits ? element(<OrbitControls enableRotate={enableRotate} />) : null}
					</Scene3D>
				</Void>
				<View style={{ width: 200, height: 900 }} />
			</ScrollView>
		</Void>
	));
	return { input, eye: (): string => {
		flush();
		const scene = scenes[0].scene;
		const at = scene.locals[scene.cameras[0].node.index].position;
		return `${at.x.toFixed(1)},${at.y.toFixed(1)},${at.z.toFixed(1)}`;
	} };
}

// Lands at `x`, 80 points down, and moves 50 points up and 30 across within 50 ms.
function quickDrag(s: SokolInput, clock: ManualFrames, x: float32): void {
	touch(s, AppEventType.TouchesBegan, 1 as int32, x, 160.0);
	for (let i = 1; i <= 5; i += 1) {
		clock.advance(10);
		touch(s, AppEventType.TouchesMoved, 1 as int32, (x + 12 * i) as float32, (160 - 20 * i) as float32);
	}
	touch(s, AppEventType.TouchesEnded, 1 as int32, (x + 60) as float32, 60.0);
	clock.runAll();
}

test "a finger that drags at once over a scene with OrbitControls turns the camera, and the ScrollView around it stays" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = sceneInList(log, true);
	const rest = s.eye();
	quickDrag(s.input, clock, 20.0);
	assert s.eye() !== rest, "the camera stayed at " + rest;
	assert scrollOf(s.input) === 0.0, `the list moved ${scrollOf(s.input)}`;
	const still = sceneInList(log, true, false);
	quickDrag(still.input, clock, 20.0);
	assert still.eye() === rest && scrollOf(still.input) === 0.0, `as three's touch-action, controls that may not rotate keep the finger too: ${still.eye()} ${scrollOf(still.input)}`;
	assert log.length === 0, log.join("|");
	setFrameDriver(null);
}

test "a finger that drags over a scene without OrbitControls scrolls the ScrollView around it" {
	const clock = useManualFrames();
	const log: string[] = [];
	const s = sceneInList(log, false);
	const rest = s.eye();
	quickDrag(s.input, clock, 20.0);
	assert scrollOf(s.input) > 20.0, `the list moved ${scrollOf(s.input)}`;
	assert s.eye() === rest && log.length === 0, `${s.eye()} ${log.join("|")}`;
	setFrameDriver(null);
}

test "a tap on a mesh presses it with OrbitControls beside it and without" {
	const clock = useManualFrames();
	for (const orbits of [true, false]) {
		const log: string[] = [];
		const s = sceneInList(log, orbits);
		const rest = s.eye();
		touch(s.input, AppEventType.TouchesBegan, 1 as int32, 200.0, 100.0);
		clock.advance(60);
		touch(s.input, AppEventType.TouchesEnded, 1 as int32, 202.0, 100.0);
		clock.runAll();
		assert log.join("|") === "mesh" && s.eye() === rest, `orbits ${orbits}: ${log.join("|")} ${s.eye()}`;
	}
	setFrameDriver(null);
}
