import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { flush, resetErrorHalt } from "../../src/core/runtime";
import { Show } from "../../src/macros/ui/flow";
import { render } from "../../src/render/host";
import { NeonEvent, DOM_DELTA_PIXEL, neonEvent } from "../../src/render/event";
import { NeonNode } from "../../src/render/node";
import {
	VoidAreaHandle,
	AreaKeyAction,
	AreaKeyEvent,
	AreaKeyMod,
	AreaPointerDevice,
	AreaPointerEvent,
	AreaPointerKind,
	AreaResize,
} from "../../src/render/voidAreaHandle";
import { Void, View, Text, Pressable, TextInput, ScrollView } from "../../src/components/primitives";
import { StatusBar } from "../../src/components/statusBar";
import { Image } from "../../src/components/image";
import { imagesLoading, settleImageLoads } from "../../src/render/imageLoads";
import { holdClock, releaseClock, settleClockUntil } from "std/clock";
import { Scene2D, Label } from "../../src/components/scene2d";
import { Scene3D, Scene3DHandle, Camera3D, OrbitControls, OrbitAction } from "../../src/components/scene3d";
import { NodeRef, textStyle } from "../../../void/src/void2d/node";
import { vec3 } from "../../../void/src/math/math3d";
import { rgba } from "../../../void/src/void2d/types";
import { VoidNode, parseColor } from "../../src/platform/void/host";
import {
	AreaWindow,
	WindowArea,
	windowHost,
	windowNode,
	areaKeyEvent,
	deliverKey,
	deliverPointer,
	deliverDrop,
	deliverPaste,
	deliverText,
	deliverPreedit,
	deliverFocus,
	drainInput,
	deliverResize,
	logicalWidth,
	logicalHeight,
	drawArea,
	syncStatusBar,
} from "../../src/platform/void/windowHost";
import { areaPointer, setWindowTitle, desktopOptions, windowOptionsOf, windowTitleBarInset, startWindowDrag } from "../../src/platform/ion/window";
import { PointerEvent, PointerKind, DeltaMode, KeyMod, TitleBarStandard, TitleBarOverlay } from "../../../ion/src/index";
import { PixelRatio } from "../../src/api/pixelRatio";
import { useWindowDimensions } from "../../src/render/environment";
import { refreshBoundary0, refreshComponent0, refreshModule, refreshReset } from "../../src/render/refresh";
import { DrawKind, clearChanges } from "../../../void/src/void2d/node";
import { labelTexts } from "../../../void/src/void2d/labelText";
import { paint as paintScene } from "../../../void/src/void2d/scene";
import { frameEnd } from "../../../void/src/void2d/draw";
import { Color } from "../../../void/src/void2d/types";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { devDriver } from "../../src/devtools/driver";
import { ControlSession, handleRequest } from "../../src/devtools/control";
import { requestFrame, setFrameDriver, useManualFrames } from "../../src/animation/frame";

const FONT_PATH = "../void/assets/font.ttf";

function loadedFont(): FontId {
	const r = addFont(FONT_PATH);
	if (!r.ok) { throw new Error("the test font did not load from " + FONT_PATH + "; run from the Neon checkout root beside ../void"); }
	return r.value;
}

interface Probe {
	window: AreaWindow;
	log: string[];
	areas: WindowArea[];
}

function probe(): Probe {
	const log: string[] = [];
	const areas: WindowArea[] = [];
	return {
		log,
		areas,
		window: {
			name: "test window",
			font: loadedFont(),
			pixelWidth: (): int32 => 640 as int32,
			pixelHeight: (): int32 => 360 as int32,
			requestFrame: (): void => { log.push("frame"); },
			dirty: (): void => { log.push("dirty"); },
			setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
			opened: (area: WindowArea): void => {
				areas.push(area);
				log.push("opened");
			},
			released: (area: WindowArea): void => { log.push("released"); },
		},
	};
}

function thrown(run: () => void): string {
	try {
		run();
	} catch (e) {
		return (e as Error).message;
	}
	return "";
}

test "the window opens its one Void on the Void host, with the Void's style on the area" {
	const p = probe();
	render(element(
		<Void style={{ backgroundColor: "#102030", padding: 4 }}>
			<View><Text>hi</Text></View>
		</Void>
	), windowHost(p.window), windowNode("window"));
	assert p.areas.length === 1, "one area opened";
	const area = p.areas[0];
	const root = area.vh.root as VoidNode;
	assert area.vh.tree.childrenOf(root).length === 1, "the View is the area root's child";
	assert area.vh.tree.childrenOf(root)[0].ref.kind() === DrawKind.Group, "the View is a Void group";
	assert area.vh.scene.clear == (parseColor("#102030") as Color), "the background clears the scene";
	assert area.hub.handle.pixelWidth() === (640 as int32), "the handle starts at the window's pixel width";
	assert p.log.indexOf("frame") > p.log.indexOf("opened"), "the style asked for a frame after the area opened: " + p.log.join(",");
}

test "a Scene2D in the window's Void draws its Label and Text in the window font" {
	const p = probe();
	const labels: NodeRef[] = [];
	const dispose = render(element(
		<Void><Scene2D>
			<Label text="world" size={12.0} color={rgba(1.0, 1.0, 1.0, 1.0)} ref={(node: NodeRef): void => { labels.push(node); }} />
			<View><Text>hud</Text></View>
		</Scene2D></Void>
	), windowHost(p.window), windowNode("window"));
	assert labels.length === 1 && labels[0].textStyle().font === p.window.font, "a Label without textStyle takes the window font";
	let fonts: string[] = [];
	for (const entry of labelTexts) {
		if (entry.text === "hud") { fonts.push((entry.style.font as int32).toString()); }
	}
	assert fonts.length === 1 && fonts[0] === (p.window.font as int32).toString(), "a Text in the Scene2D takes the window font: " + fonts.join(",");
	dispose();
}

test "a window that closes lets go of the picture it still waits for" {
	const p = probe();
	const before = imagesLoading();
	const dispose = render(element(
		<Void><Image source={{ uri: "tests/device/assets/green.png" }} style={{ width: 20, height: 20 }} /></Void>
	), windowHost(p.window), windowNode("window"));
	const vh = p.areas[0].vh;
	vh.layout(640.0, 360.0, 1.0);
	const image = vh.tree.childrenOf(vh.root as VoidNode)[0];
	assert image.awaitedImage !== null, "the picture is on its way";
	dispose();
	assert image.awaitedImage === null && imagesLoading() === before, `${imagesLoading() - before} images still count as loading`;
}

test "a wait on a held clock hears the picture that has come, with no frame drawn" {
	const p = probe();
	const heard: string[] = [];
	const dispose = render(element(
		<Void><Image source={{ uri: "tests/platform/fixtures/missing.png" }} style={{ width: 20, height: 20 }}
			onError={(e: NeonEvent): void => { heard.push(e.value); }} /></Void>
	), windowHost(p.window), windowNode("window"));
	const vh = p.areas[0].vh;
	assert settleImageLoads() > 0 && !vh.laidOut(), "a window that has drawn nothing yet has no size to lay out at";
	vh.layout(640.0, 360.0, 1.0);
	holdClock(0);
	let landed = false;
	try { landed = settleClockUntil(3000, (): boolean => settleImageLoads() === 0).settled; } finally { releaseClock(); }
	assert landed && imagesLoading() === 0 && heard.length === 1, `${imagesLoading()} still loading, heard ${heard.length}`;
	dispose();
	assert settleImageLoads() === 0;
}

test "a tree change inside the area wakes the window, and disposing the owner releases the area once" {
	const p = probe();
	const [n, setN] = createSignal(1);
	const dispose = render(element(
		<Void><Text>{n().toString()}</Text></Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	area.vh.layout(400.0, 300.0);
	area.vh.scene.paintScene(400.0, 300.0, 1.0);
	frameEnd();
	area.vh.scene.clearChanges();
	const mark = p.log.length;
	setN(2);
	flush();
	assert p.log.slice(mark).join(",") === "dirty", "one wake: " + p.log.join(",");
	dispose();
	assert p.log.slice(mark).join(",") === "dirty,released", "released: " + p.log.join(",");
}

test "the topmost StatusBar reaches the window's bar once per change, the one below comes back, and an app without any leaves the bar alone" {
	const p = probe();
	const [launcher, setLauncher] = createSignal(false);
	const [duel, setDuel] = createSignal(false);
	const dispose = render(element(<Void>
		<Show when={launcher()}><StatusBar barStyle="light-content" /></Show>
		<Show when={duel()}><StatusBar hidden /></Show>
	</Void>), windowHost(p.window), windowNode("window"));
	const told: string[] = [];
	const frame = (): void => {
		flush();
		syncStatusBar(p.areas[0], (hidden: boolean, barStyle: string): void => { told.push(`${barStyle} ${hidden ? "hidden" : "shown"}`); });
	};
	frame();
	assert told.length === 0, `no StatusBar is mounted: ${told.join(", ")}`;
	setLauncher(true);
	frame();
	frame();
	setDuel(true);
	frame();
	setDuel(false);
	frame();
	setLauncher(false);
	frame();
	assert told.join(", ") === "light-content shown, light-content hidden, light-content shown, default shown", told.join(", ");
	dispose();
}

function windowOnly(child: NeonNode): () => void {
	const p = probe();
	return (): void => { render(child, windowHost(p.window), windowNode("window")); };
}

test "anything but one Void at the window is refused by name" {
	assert thrown(windowOnly(element(<View />))) === "test window host: <view> cannot be a child of the window; the window holds exactly one <Void>",
		thrown(windowOnly(element(<View />)));
	assert thrown(windowOnly(element(<><Void /><Void /></>))).indexOf("a second <Void> was mounted") >= 0,
		thrown(windowOnly(element(<><Void /><Void /></>)));
}

test "a refresh boundary at the window: its empty anchor is accepted, and a remount replaces the Void" {
	refreshReset();
	const p = probe();
	const file = "windowHost.test";
	const v1 = (): NeonNode => element(<Void><Text>v1</Text></Void>);
	const v2 = (): NeonNode => element(<Void><Text>v2</Text></Void>);
	const window = windowNode("window");
	render(refreshBoundary0(file, "App", v1, (): string => "v1"), windowHost(p.window), window);
	assert p.areas.length === 1, "one area opened";
	refreshComponent0(file, "App", v2, (): string => "v2");
	const summary = refreshModule(file);
	assert summary.remounted === 1, "the window-level component remounted";
	assert p.areas.length === 2 && p.log.filter((l: string): boolean => l === "released").length === 1, "the old area released, a new one opened: " + p.log.join(",");
	assert p.areas[1].vh.tree.childrenOf(p.areas[1].vh.root as VoidNode).length === 1, "the new area holds the new Text";
	assert thrown(windowOnly(element(<>{"hi"}<Void /></>))).indexOf("text \"hi\" cannot be a child of the window") >= 0, "text with characters is still refused";
}

test "a Show at the window swaps its Void for the fallback's through the region holder" {
	const p = probe();
	const [first, setFirst] = createSignal(true);
	render(element(
		<Show when={first()} fallback={<Void><Text>b</Text></Void>}><Void><Text>a</Text></Void></Show>
	), windowHost(p.window), windowNode("window"));
	assert p.areas.length === 1, "one area opened";
	setFirst(false);
	flush();
	assert p.areas.length === 2 && p.log.filter((l: string): boolean => l === "released").length === 1, "the fallback's Void replaced the first: " + p.log.join(",");
}

test "a later pass that brings a View to the window is refused when the View reaches the window" {
	const p = probe();
	const [shown, setShown] = createSignal(false);
	render(element(<Show when={shown()}><View /></Show>), windowHost(p.window), windowNode("window"));
	let failure = "";
	try {
		setShown(true);
		flush();
	} catch (e) {
		failure = (e as Error).message;
	} finally {
		resetErrorHalt();
	}
	assert failure === "test window host: <view> cannot be a child of the window; the window holds exactly one <Void>", failure;
}

function key(action: AreaKeyAction, text: string, mods: BitSet<AreaKeyMod>): AreaKeyEvent {
	return { action, key: 20, scancode: 30, mods, consumedMods: 0 as BitSet<AreaKeyMod>, unshifted: 97, text, imeHandled: false };
}

test "a held modifier keeps key as the unshifted character for punctuation and digits, as the DOM does" {
	const ctrl = (0 as BitSet<AreaKeyMod>).incl(AreaKeyMod.Ctrl);
	const at = (code: string, unshifted: int32): string =>
		areaKeyEvent({ action: AreaKeyAction.Press, key: 0, scancode: 0, mods: ctrl, consumedMods: 0 as BitSet<AreaKeyMod>, unshifted, text: "", imeHandled: false }, code, false).key;
	assert at("Slash", 47 as int32) === "/", "ctrl+/ gives /";
	assert at("Period", 46 as int32) === ".", "ctrl+. gives .";
	assert at("Digit1", 49 as int32) === "1", "ctrl+1 gives 1";
	assert at("KeyC", 99 as int32) === "c", "ctrl+c still gives c";
	assert at("ArrowLeft", 0 as int32) === "ArrowLeft", "a key with no character keeps its name";
}

test "a key the input method took says so on keydown and keyup, so a terminal does not encode it twice" {
	const took = (action: AreaKeyAction, imeHandled: boolean): boolean =>
		areaKeyEvent({ action, key: 20, scancode: 30, mods: 0 as BitSet<AreaKeyMod>, consumedMods: 0 as BitSet<AreaKeyMod>, unshifted: 97, text: "a", imeHandled }, "KeyA", false).imeHandled;
	assert took(AreaKeyAction.Press, true), "keydown carries imeHandled";
	assert took(AreaKeyAction.Release, true), "keyup carries imeHandled";
	assert !took(AreaKeyAction.Press, false), "a key the input method left alone is not marked";
	assert !neonEvent("keydown").imeHandled, "a host that does not report it leaves false";
}

test "a letter typed with Option or AltGr is typed, and a chord is not" {
	const p = probe();
	const none = 0 as BitSet<AreaKeyMod>;
	const alt = none.incl(AreaKeyMod.Alt);
	const altGr = alt.incl(AreaKeyMod.Ctrl);
	const seen: string[] = [];
	render(element(<Void><TextInput onChangeText={(t: string): void => { seen.push(t); }} /></Void>), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	area.vh.focus(area.vh.tree.childrenOf(area.vh.root as VoidNode)[0]);
	const typed = (text: string, mods: BitSet<AreaKeyMod>, consumedMods: BitSet<AreaKeyMod>): void => {
		deliverKey(area, { ...key(AreaKeyAction.Press, text, mods), consumedMods }, "KeyQ");
	};
	typed("@", altGr, altGr);
	typed("å", alt, alt);
	typed("q", alt, none);
	typed("q", none.incl(AreaKeyMod.Super), none);
	assert seen.join(",") === "@,@å", "AltGr and Option choose a letter; Alt and Command held are a chord: " + seen.join(",");
}

test "a page's paste event reaches the focused field" {
	const p = probe();
	render(element(<Void><TextInput defaultValue="a" /></Void>), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	const n = area.vh.tree.childrenOf(area.vh.root as VoidNode)[0];
	deliverPaste(area, "x");
	assert area.vh.describe(n).value === "a", "a field without the keyboard takes no paste";
	area.vh.focus(n);
	deliverPaste(area, "b\nc");
	assert area.vh.describe(n).value === "ab c", area.vh.describe(n).value as string;
}

test "window input reaches the handle's subscribers and the focused node alike" {
	const p = probe();
	const log: string[] = [];
	let handle: VoidAreaHandle | null = null;
	render(element(
		<Void ref={(h: VoidAreaHandle): void => {
			handle = h;
			h.onKey((e: AreaKeyEvent): void => { log.push("hub key " + e.text); });
			h.onText((t: string): void => { log.push("hub text " + t); });
			h.onResize((e: AreaResize): void => { log.push(`hub resize ${e.pixelWidth}x${e.pixelHeight}@${e.scale}`); });
		}}>
			<View style={{ width: 200, height: 100 }} focusable
				onKeyDown={(e: NeonEvent): void => { log.push(`keydown ${e.key} ${e.code} ${e.mods} ${e.ctrlKey}`); }}
				onKeyUp={(e: NeonEvent): void => { log.push(`keyup ${e.code}`); }}
				onTextInput={(e: NeonEvent): void => { log.push("textinput " + e.text); }}
				onPreedit={(e: NeonEvent): void => { log.push(`preedit ${e.text}@${e.cursor}`); }}
				onPointerDown={(e: NeonEvent): void => { log.push(`down ${e.x},${e.y} b${e.button}`); }}
				onFocus={(): void => { log.push("focus"); }}
				onBlur={(): void => { log.push("blur"); }} />
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 800 as int32, 400 as int32, 2.0);
	assert area.logicalWidth() === 400.0 && area.logicalHeight() === 200.0, "logical size is pixels over scale";
	assert PixelRatio.get() === 2, "the scale is published";
	assert useWindowDimensions()().width === 400 && useWindowDimensions()().height === 200, "the logical window size is published";
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: 20.0, pixelY: 40.0, button: 1 as int32, pressed: true, dx: 0.0, dy: 0.0 });
	assert area.held === (1 as int32), "the pressed button is held";
	deliverKey(area, key(AreaKeyAction.Press, "a", 0 as BitSet<AreaKeyMod>), "KeyA");
	deliverKey(area, key(AreaKeyAction.Press, "", (0 as BitSet<AreaKeyMod>).incl(AreaKeyMod.Ctrl)), "KeyA");
	deliverKey(area, key(AreaKeyAction.Release, "", 0 as BitSet<AreaKeyMod>), "KeyA");
	deliverText(area, "é");
	deliverPreedit(area, "ni", 2 as int32);
	assert area.composing, "a preedit marks the area composing";
	deliverFocus(area, false);
	assert log.join("|") === [
		"hub resize 800x400@2",
		"down 10,20 b1",
		"focus",
		"hub key a",
		"keydown a KeyA 0 false",
		"hub key ",
		"keydown a KeyA 2 true",
		"hub key ",
		"keyup KeyA",
		"hub text é",
		"textinput é",
		"preedit ni@2",
		"blur",
	].join("|"), log.join("|");
}

test "an onLayout that releases the area ends the frame without drawing the closed scene" {
	const p = probe();
	let dispose: (() => void) | null = null;
	dispose = render(element(
		<Void><View style={{ width: 10, height: 10 }} onLayout={(e: NeonEvent): void => {
			p.log.push("layout");
			if (dispose !== null) { (dispose as () => void)(); }
		}} /></Void>
	), windowHost(p.window), windowNode("window"));
	const mark = p.log.length;
	assert !drawArea(p.areas[0]), "a released area reports the frame undrawn";
	assert p.log.slice(mark).join(",") === "layout,released", p.log.join(",");
}

test "a sibling onLayout after the release does not run, and the frame stays undrawn" {
	const p = probe();
	let dispose: (() => void) | null = null;
	dispose = render(element(
		<Void>
			<View style={{ width: 10, height: 10 }} onLayout={(e: NeonEvent): void => {
				p.log.push("first");
				if (dispose !== null) { (dispose as () => void)(); }
			}} />
			<View style={{ width: 20, height: 20 }} onLayout={(e: NeonEvent): void => { p.log.push("second"); }} />
		</Void>
	), windowHost(p.window), windowNode("window"));
	const mark = p.log.length;
	assert !drawArea(p.areas[0]), "a released area reports the frame undrawn";
	assert p.log.slice(mark).join(",") === "first,released", p.log.join(",");
}

test "a frame lays out on the window's pixel grid, so 17.5 point rows stay 35 device pixels apart at 2x" {
	const p = probe();
	const tops: number[] = [];
	let dispose: (() => void) | null = null;
	dispose = render(element(
		<Void>
			<View style={{ height: 17.5 }} onLayout={(e: NeonEvent): void => { tops.push(e.y); }} />
			<View style={{ height: 17.5 }} onLayout={(e: NeonEvent): void => { tops.push(e.y); }} />
			<View style={{ height: 17.5 }} onLayout={(e: NeonEvent): void => { tops.push(e.y); }} />
			<View style={{ height: 17.5 }} onLayout={(e: NeonEvent): void => {
				tops.push(e.y);
				if (dispose !== null) { (dispose as () => void)(); }
			}} />
		</Void>
	), windowHost(p.window), windowNode("window"));
	deliverResize(p.areas[0], 640 as int32, 360 as int32, 2.0);
	assert !drawArea(p.areas[0]), "the last onLayout released the area";
	assert tops.join(",") === "0,17.5,35,52.5", tops.join(",");
}

test "the control channel drives a window: tree shows what is laid out, press and type take the real input path" {
	const p = probe();
	const log: string[] = [];
	const dispose = render(element(
		<Void>
			<View style={{ width: 300, height: 200 }}>
				<Pressable style={{ width: 120, height: 40 }} onPress={(): void => { log.push("pressed"); }}><Text>Add</Text></Pressable>
				<TextInput style={{ width: 200, height: 24 }} onChangeText={(t: string): void => { log.push("text " + t); }} />
			</View>
		</Void>
	), windowHost(p.window), windowNode("window"));
	flush();
	const area = p.areas[0];
	deliverResize(area, 600 as int32, 400 as int32, 2.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	assert devDriver() !== null, "opening the area registers the driver";
	const lines: string[] = [];
	const s = new ControlSession((line: string): void => { lines.push(line); });
	handleRequest(s, `{"jsonrpc":"2.0","id":1,"method":"tree"}`);
	assert lines[0].includes(`"text":"Add"`) && lines[0].includes(`"pressable":true,"frame":[0,0,120,40]`), lines[0];
	handleRequest(s, `{"jsonrpc":"2.0","id":2,"method":"press","params":{"target":"text:Add"}}`);
	flush();
	assert lines[1].includes(`"result"`), lines[1];
	assert area.held === (0 as int32), "press releases the button it pressed";
	handleRequest(s, `{"jsonrpc":"2.0","id":3,"method":"press","params":{"target":"0.1"}}`);
	handleRequest(s, `{"jsonrpc":"2.0","id":4,"method":"type","params":{"text":"hi"}}`);
	flush();
	handleRequest(s, `{"jsonrpc":"2.0","id":5,"method":"tree"}`);
	assert lines[4].includes(`"value":"hi","focused":true`), lines[4];
	assert log.join("|") === "pressed|text hi", log.join("|");
	dispose();
	assert devDriver() === null, "releasing the area drops the driver";
}

function wheel(deltaMode: DeltaMode, dy: float64): PointerEvent {
	return { window: 0 as int32, kind: PointerKind.Wheel, x: 20.0, y: 40.0, button: 0 as int32, pressed: false, dx: 0.0, dy, deltaMode, mods: 0 as BitSet<KeyMod> };
}

test "an Ion trackpad wheel reaches onWheel in layout points and a notch as one line" {
	const p = probe();
	const log: string[] = [];
	render(element(
		<Void>
			<View style={{ width: 200, height: 100 }}
				onWheel={(e: NeonEvent): void => { log.push(`${e.deltaMode === DOM_DELTA_PIXEL ? "pixel" : "line"} ${e.deltaY}`); }} />
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 800 as int32, 400 as int32, 2.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const frames = useManualFrames();
	deliverPointer(area, areaPointer(wheel(DeltaMode.Pixel, -40.0)));
	deliverPointer(area, areaPointer(wheel(DeltaMode.Line, 1.0)));
	frames.step(1 as int32);
	setFrameDriver(null);
	assert log.join("|") === "pixel -20|line 1", log.join("|");
}

function motion(x: float64, y: float64): AreaPointerEvent {
	return { kind: AreaPointerKind.Motion, pixelX: x, pixelY: y, button: 0 as int32, pressed: false, dx: 0.0, dy: 0.0 };
}

function pixelWheel(dy: float64): AreaPointerEvent {
	return { kind: AreaPointerKind.Wheel, pixelX: 20.0, pixelY: 40.0, button: 0 as int32, pressed: false, dx: 0.0, dy, deltaMode: DOM_DELTA_PIXEL };
}

function inputProbe(log: string[]): WindowArea {
	const p = probe();
	render(element(
		<Void>
			<View style={{ width: 200, height: 100 }}
				onPointerMove={(e: NeonEvent): void => { log.push(`move ${e.x},${e.y}`); }}
				onPointerDown={(e: NeonEvent): void => { log.push(`down ${e.x},${e.y}`); }}
				onWheel={(e: NeonEvent): void => { log.push(`wheel ${e.deltaY}`); }} />
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 400 as int32, 200 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	return area;
}

test "moves between frames reach onPointerMove once, at the latest position, before the frame's animation" {
	const log: string[] = [];
	const area = inputProbe(log);
	const frames = useManualFrames();
	requestFrame((time: number): void => { log.push("animation"); });
	deliverPointer(area, motion(10.0, 10.0));
	deliverPointer(area, motion(20.0, 10.0));
	deliverPointer(area, motion(30.0, 12.0));
	assert log.length === 0, log.join("|");
	frames.step(1 as int32);
	assert log.join("|") === "move 30,12|animation", log.join("|");
	frames.step(1 as int32);
	setFrameDriver(null);
	assert log.join("|") === "move 30,12|animation", "an empty queue runs nothing on the next frame";
}

test "a press delivers the queued move first, then itself, at once" {
	const log: string[] = [];
	const area = inputProbe(log);
	const frames = useManualFrames();
	deliverPointer(area, motion(10.0, 10.0));
	deliverPointer(area, motion(30.0, 12.0));
	deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: 30.0, pixelY: 12.0, button: 1 as int32, pressed: true, dx: 0.0, dy: 0.0 });
	assert log.join("|") === "move 30,12|down 30,12", log.join("|");
	frames.step(1 as int32);
	setFrameDriver(null);
	assert log.join("|") === "move 30,12|down 30,12", "the drained move does not run again on the frame";
}

test "wheel deltas of one mode sum into one onWheel per frame, a move between keeps them apart" {
	const log: string[] = [];
	const area = inputProbe(log);
	const frames = useManualFrames();
	deliverPointer(area, pixelWheel(-3.0));
	deliverPointer(area, pixelWheel(-4.0));
	deliverPointer(area, motion(30.0, 12.0));
	deliverPointer(area, pixelWheel(5.0));
	frames.step(1 as int32);
	setFrameDriver(null);
	assert log.join("|") === "wheel -7|move 30,12|wheel 5", log.join("|");
}

function button(which: int32, pressed: boolean, x: float64, y: float64): AreaPointerEvent {
	return { kind: AreaPointerKind.Button, pixelX: x, pixelY: y, button: which, pressed, dx: 0.0, dy: 0.0 };
}

test "a View's capture handlers hear the pointer and the wheel first, and what they stop never reaches the content" {
	const log: string[] = [];
	let kept = true;
	const keep = (e: NeonEvent, name: string): void => {
		log.push(`outer ${name}`);
		if (kept) { e.stopPropagation(); }
	};
	const p = probe();
	render(element(
		<Void>
			<View style={{ width: 200, height: 100 }}
				onPointerDownCapture={(e: NeonEvent): void => { if (e.button !== 1) { keep(e, `down ${e.button}`); } }}
				onPointerMoveCapture={(e: NeonEvent): void => { if (e.button > 1) { keep(e, `move ${e.x}`); } }}
				onPointerUpCapture={(e: NeonEvent): void => { if (e.button !== 1) { keep(e, `up ${e.button}`); } }}
				onWheelCapture={(e: NeonEvent): void => { keep(e, `wheel ${e.deltaY}`); }}>
				<ScrollView style={{ width: 200, height: 100 }} onScroll={(e: NeonEvent): void => { log.push(`scroll ${e.y}`); }}>
					<View style={{ width: 200, height: 500 }}
						onPointerDown={(e: NeonEvent): void => { log.push(`inner down ${e.button}`); }}
						onPointerMove={(e: NeonEvent): void => { log.push(`inner move ${e.x}`); }}
						onPointerUp={(e: NeonEvent): void => { log.push(`inner up ${e.button}`); }} />
				</ScrollView>
			</View>
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 400 as int32, 200 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const raw: string[] = [];
	area.hub.handle.onPointer((e: AreaPointerEvent): void => { raw.push(`${e.button}`); });
	const frames = useManualFrames();
	const said = (): string => { const now = log.join("|"); log.length = 0; return now; };

	deliverPointer(area, button(3 as int32, true, 20.0, 20.0));
	deliverPointer(area, motion(350.0, 20.0));
	deliverPointer(area, button(3 as int32, false, 350.0, 20.0));
	frames.step(1 as int32);
	const middle = said();
	assert middle === "outer down 3|outer move 350|outer up 3", `a held drag stays with the View that took it: ${middle}`;
	assert raw.length === 0, `the area's own listeners heard ${raw.join(",")}`;

	deliverPointer(area, button(1 as int32, true, 20.0, 20.0));
	deliverPointer(area, button(1 as int32, false, 20.0, 20.0));
	const left = said();
	assert left === "inner down 1|inner up 1", `the content is live for the left button: ${left}`;
	assert raw.join(",") === "1,1", raw.join(",");

	deliverPointer(area, pixelWheel(-30.0));
	frames.step(1 as int32);
	const still = said();
	assert still === "outer wheel -30", `a stopped wheel scrolls nothing: ${still}`;
	kept = false;
	deliverPointer(area, pixelWheel(-30.0));
	frames.step(1 as int32);
	const moved = said();
	setFrameDriver(null);
	assert moved.startsWith("outer wheel -30|scroll "), `a wheel let through scrolls: ${moved}`;
}

test "a nested <Void> hears the button its outer View lets through and none it stops" {
	const p = probe();
	const heard: string[] = [];
	render(element(
		<Void>
			<View style={{ width: 200, height: 100 }} onPointerDownCapture={(e: NeonEvent): void => { if (e.button !== 1) { e.stopPropagation(); } }}
				onPointerUpCapture={(e: NeonEvent): void => { if (e.button !== 1) { e.stopPropagation(); } }}>
				<Void style={{ width: 200, height: 100 }} ref={(h: VoidAreaHandle): void => {
					h.onPointer((e: AreaPointerEvent): void => { heard.push(`${e.button}${e.pressed ? "+" : "-"}`); });
				}} />
			</View>
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 400 as int32, 200 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	for (const which of [2 as int32, 1 as int32, 3 as int32]) {
		deliverPointer(area, button(which, true, 20.0, 20.0));
		deliverPointer(area, button(which, false, 20.0, 20.0));
	}
	assert heard.join(" ") === "1+ 1-", heard.join(" ");
}

test "setWindowTitle before runWindow opened its window names the call" {
	assert thrown((): void => { setWindowTitle("vim"); }) === "setWindowTitle(\"vim\") ran before runWindow opened its window; the first title goes in desktopOptions", "a title with no window is refused";
}

test "runWindow opens hidden at Ion's own placement unless the app passes both x and y" {
	const plain = windowOptionsOf(desktopOptions("t", 640, 360));
	assert plain.x === 0 && plain.y === 0 && !plain.visible && plain.width === 640, "no position leaves placement to Ion";
	const half = windowOptionsOf({ ...desktopOptions("t", 640, 360), x: 120 });
	assert half.x === 0 && half.y === 0, "x alone is not a position";
	const placed = windowOptionsOf({ ...desktopOptions("t", 640, 360), x: 120, y: 80 });
	assert placed.x === 120 && placed.y === 80 && !placed.visible && placed.height === 360, "a saved frame reaches Ion";
}

test "an overlay titleBar reaches Ion, and the standard one stays the default" {
	assert windowOptionsOf(desktopOptions("t", 640, 360)).titleBar === TitleBarStandard, "standard by default";
	assert windowOptionsOf({ ...desktopOptions("t", 640, 360), titleBar: "overlay" }).titleBar === TitleBarOverlay, "overlay reaches Ion";
}

test "the titlebar inset and a window drag before runWindow opened its window name the call" {
	assert thrown((): void => { windowTitleBarInset(); }) === "windowTitleBarInset() ran before runWindow opened its window", "no inset without a window";
	assert thrown((): void => { startWindowDrag(); }) === "startWindowDrag() ran before runWindow opened its window", "no drag without a window";
}

test "files dropped on the window reach the View under the drop point, in layout points" {
	const p = probe();
	const log: string[] = [];
	render(element(
		<Void>
			<View style={{ width: 200, height: 100 }}
				onDrop={(e: NeonEvent): void => { log.push(`drop ${e.files.join(",")} at ${e.x},${e.y}`); }} />
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 400 as int32, 200 as int32, 2.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	deliverDrop(area, 40.0, 60.0, ["/tmp/x.png", "/tmp/y.png"], "");
	assert log.join("|") === "drop /tmp/x.png,/tmp/y.png at 20,30", log.join("|");
}

test "a Void inside a Void area opens a sub-area sized to its box, with its own resize and pointer, and closing it leaves the area open" {
	const p = probe();
	let handle: VoidAreaHandle | null = null;
	const resizes: string[] = [];
	const points: string[] = [];
	const [shown, setShown] = createSignal(true);
	render(element(
		<Void>
			<View style={{ paddingLeft: 20, paddingTop: 10, width: 400, height: 200 }}>
				<Show when={shown()}>
					<Void style={{ width: 100, height: 50 }} ref={(h: VoidAreaHandle): void => {
						handle = h;
						h.onResize((e: AreaResize): void => { resizes.push(`${e.pixelWidth}x${e.pixelHeight}@${e.scale}`); });
						h.onPointer((e: AreaPointerEvent): void => { points.push(`${e.pixelX},${e.pixelY}`); });
					}}>
						<View style={{ flex: 1 }} />
					</Void>
				</Show>
			</View>
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 800 as int32, 400 as int32, 2.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight(), area.scale);
	assert p.areas.length === 1, "the nested Void opened no window area of its own";
	const h = handle as VoidAreaHandle;
	assert h.pixelWidth() === 200 && h.pixelHeight() === 100 && h.scale() === 2.0, `the sub-area is its box: ${h.pixelWidth()}x${h.pixelHeight()}@${h.scale()}`;
	assert resizes.join(" ") === "200x100@2", resizes.join(" ");
	deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: 60.0, pixelY: 40.0, button: 1 as int32, pressed: true, dx: 0.0, dy: 0.0 });
	deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: 60.0, pixelY: 40.0, button: 1 as int32, pressed: false, dx: 0.0, dy: 0.0 });
	deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: 600.0, pixelY: 300.0, button: 1 as int32, pressed: true, dx: 0.0, dy: 0.0 });
	deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: 600.0, pixelY: 300.0, button: 1 as int32, pressed: false, dx: 0.0, dy: 0.0 });
	assert points.join(" ") === "20,20 20,20", "pointer input inside the box arrives in its coordinates, and none from outside: " + points.join(" ");
	setShown(false);
	flush();
	assert !area.vh.scene.isClosed(), "closing the sub-area left the enclosing area open";
	assert area.hub.pointerListeners() === 0, "and it left no listener on the enclosing area";
}

test "a <Void> inside a View with pointerEvents none hears no press, move or wheel, and hears the next one once that ends" {
	const p = probe();
	const heard: string[] = [];
	const [mode, setMode] = createSignal<string>("none");
	render(element(
		<Void>
			<View style={{ width: 200, height: 100, pointerEvents: mode() }}><View>
				<Void style={{ width: 200, height: 100 }} ref={(h: VoidAreaHandle): void => {
					h.onPointer((e: AreaPointerEvent): void => { heard.push(`${e.kind}${e.pressed ? " pressed" : ""}`); });
				}}><View style={{ flex: 1 }} /></Void>
			</View></View>
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 200 as int32, 100 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight(), area.scale);
	const press = (pressed: boolean): void => {
		deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: 20.0, pixelY: 20.0, button: 1 as int32, pressed, dx: 0.0, dy: 0.0 });
	};
	const all = (): void => {
		press(true);
		press(false);
		deliverPointer(area, motion(20.0, 20.0));
		deliverPointer(area, pixelWheel(1.0));
	};
	all();
	assert heard.length === 0, heard.join(",");
	setMode("auto");
	flush();
	all();
	assert heard.length === 4, heard.join(",");
	press(true);
	setMode("none");
	flush();
	press(false);
	assert heard.length === 6, "a press under way still hears its release: " + heard.join(",");
	all();
	assert heard.length === 6, heard.join(",");
}

test "two sub-areas side by side keep their own sizes and pointer input" {
	const p = probe();
	const handles: VoidAreaHandle[] = [];
	const points: string[] = [];
	const frame = (name: string, width: number): NeonNode => element(
		<Void style={{ width, height: 50 }} ref={(h: VoidAreaHandle): void => {
			handles.push(h);
			h.onPointer((e: AreaPointerEvent): void => { points.push(`${name} ${e.pixelX},${e.pixelY}`); });
		}}><View style={{ flex: 1 }} /></Void>);
	render(element(
		<Void>
			<View style={{ flexDirection: "row", width: 400, height: 200 }}>
				{frame("left", 100)}
				{frame("right", 150)}
			</View>
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 400 as int32, 200 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight(), area.scale);
	assert handles.length === 2 && handles[0].pixelWidth() === 100 && handles[1].pixelWidth() === 150, `${handles[0].pixelWidth()} ${handles[1].pixelWidth()}`;
	deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: 130.0, pixelY: 10.0, button: 1 as int32, pressed: true, dx: 0.0, dy: 0.0 });
	deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: 130.0, pixelY: 10.0, button: 1 as int32, pressed: false, dx: 0.0, dy: 0.0 });
	assert points.join(" | ") === "right 30,10 | right 30,10", points.join(" | ");
}

// Where the scene's camera stands after a right drag over it, inside a View with these handlers.
function orbitedInside(around: ((e: NeonEvent) => void) | null, leaves: boolean = false): string {
	const p = probe();
	const scenes: Scene3DHandle[] = [];
	const dispose = render(element(
		<Void>
			<View style={{ width: 200, height: 100 }} onPointerDown={around}>
				<Void style={{ width: 200, height: 100 }}>
					<Scene3D ref={(h: Scene3DHandle): void => { scenes.push(h); }}>
						<Camera3D position={vec3(0.0, 0.0, 4.0)} />
						<OrbitControls mouseButtons={{ left: OrbitAction.None, middle: OrbitAction.None, right: OrbitAction.Rotate }} />
					</Scene3D>
				</Void>
			</View>
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 200 as int32, 100 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight(), area.scale);
	const at = (kind: AreaPointerKind, x: float64, pressed: boolean): void => {
		deliverPointer(area, { kind, pixelX: x, pixelY: 50.0, button: 2 as int32, pressed, dx: 0.0, dy: 0.0 });
	};
	at(AreaPointerKind.Button, 60.0, true);
	at(AreaPointerKind.Button, 60.0, false);
	at(AreaPointerKind.Button, 60.0, true);
	at(AreaPointerKind.Motion, leaves ? 80.0 : 110.0, true);
	if (leaves) {
		at(AreaPointerKind.Leave, 0.0, false);
		at(AreaPointerKind.Motion, 260.0, true);
		at(AreaPointerKind.Motion, 110.0, true);
	}
	at(AreaPointerKind.Button, 110.0, false);
	flush();
	const eye = scenes[0].scene.locals[scenes[0].scene.cameras[0].node.index].position;
	dispose();
	return `${eye.x.toFixed(1)},${eye.y.toFixed(1)},${eye.z.toFixed(1)}`;
}

test "a right drag turns a scene in a nested Void, and a View around it that hears presses changes nothing" {
	const alone = orbitedInside(null);
	assert alone !== "0.0,0.0,4.0", "with no handler around it the drag turns the camera";
	let heard = 0;
	const inside = orbitedInside((e: NeonEvent): void => { heard += 1; });
	assert inside === alone, `inside a View with onPointerDown the camera is at ${inside}, without it at ${alone}`;
	assert heard === 2, `the View hears each press as well: ${heard}`;
}

test "a drag that turns a scene goes on after the pointer leaves the window and comes back" {
	const stayed = orbitedInside(null);
	const left = orbitedInside(null, true);
	assert left === stayed, `the camera is at ${left} after leaving, at ${stayed} without`;
}

function draggedOut(device: AreaPointerDevice, blurs: boolean): string {
	const p = probe();
	const heard: string[] = [];
	const inner: string[] = [];
	const dispose = render(element(
		<Void>
			<View style={{ width: 200, height: 100 }}
				onPointerMove={(e: NeonEvent): void => { heard.push(`${e.pressed ? "drag" : "move"} ${e.x}`); }}
				onTouchCancel={(e: NeonEvent): void => { heard.push("cancel"); }}
				onPointerUp={(e: NeonEvent): void => { heard.push(`up ${e.x}`); }} />
			<Void style={{ width: 200, height: 100 }} ref={(h: VoidAreaHandle): void => {
				h.onPointer((e: AreaPointerEvent): void => { inner.push(`${e.kind.toString()} ${e.pixelX}`); });
			}}>
				<View style={{ flex: 1 }} />
			</Void>
		</Void>
	), windowHost(p.window), windowNode("window"));
	const area = p.areas[0];
	deliverResize(area, 200 as int32, 200 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight(), area.scale);
	for (const y of [50.0, 150.0]) {
		const at = (kind: AreaPointerKind, x: float64, pressed: boolean): void => {
			deliverPointer(area, { kind, pixelX: x, pixelY: y, button: 1 as int32, pressed, dx: 0.0, dy: 0.0, device });
			drainInput(area);
		};
		at(AreaPointerKind.Button, 60.0, true);
		at(AreaPointerKind.Leave, 0.0, false);
		if (blurs) { deliverFocus(area, false); }
		at(AreaPointerKind.Motion, 260.0, true);
		at(AreaPointerKind.Button, 260.0, false);
		if (blurs) { deliverFocus(area, true); }
	}
	dispose();
	return `${heard.join(" ")} | ${inner.join(" ")}`;
}

test "a mouse drag outside the window reaches its View and its nested <Void>, a cancelled touch and a window that lost focus end it" {
	const mouse = draggedOut(AreaPointerDevice.Mouse, false);
	assert mouse === "drag 260 up 260 | Button 60 Leave 0 Motion 260 Button 260", mouse;
	const touch = draggedOut(AreaPointerDevice.Touch, false);
	assert touch === "cancel | Button 60 Leave 0", touch;
	const blurred = draggedOut(AreaPointerDevice.Mouse, true);
	assert blurred.startsWith("cancel |"), blurred;
}
