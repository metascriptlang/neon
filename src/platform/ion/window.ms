import {
	createWindow, requestX11, windowContentXid, defaultOptions, runLoop, windowRoot, windowDevice, commit, setImeRect,
	setFramePolicy, requestFrame, FrameOnDemand, pixelWidth, pixelHeight, show,
	onPointer, onKey, onText, onImePreedit, onFocus, onResize, onFrame, onDrop, onEditCommand, setEditCommands, MenuRole,
	PointerEvent, DropEvent, PointerKind, DeltaMode, ScrollPhase, KeyEvent, KeyAction, Window, WindowOptions, keyName, setTitle,
	setOptionAsAlt as ionSetOptionAsAlt, OptionAsAltNeither, OptionAsAltLeft, OptionAsAltRight, OptionAsAltBoth,
	setCursor, CursorArrow, CursorHand, CursorIbeam, CursorCross, CursorResizeH, CursorResizeV,
	createCursor, setImageCursor, ImageCursor,
	titleBarInset, TitleBarInset, startWindowDrag as ionStartWindowDrag, TitleBarStandard, TitleBarOverlay,
} from "../../../../ion/src/index";
import { readClipboardText, writeClipboardText } from "../../../../ion/src/clipboard";
import { embedRegister, viewsDeviceEnsure, viewCreate, viewResize, viewReady, viewFrame, viewDestroy, viewSwapChain, currentView, gfxSetup, ViewId, ViewInvalid } from "../../../../void/src/host/gpu";
import { setup2d, preparePipelines } from "../../../../void/src/void2d/draw";
import { BlendMode } from "../../../../void/src/gpu/state";
import { commit as commitFrame } from "../../../../void/src/gpu/door";
import { addFont, registerFace, setFaceResolver, FontId, FontStyle as FaceStyle, DEFAULT_FONT } from "../../../../void/src/void2d/font";
import { systemFace } from "./systemFace";
import { Scene2D } from "../../../../void/src/void2d/node";
import { isDirty } from "../../../../void/src/void2d/scene";
import { exit } from "std/process";
import { Host, HostNode, NeonNode, render } from "../../render/host";
import { Cursor, parseImageCursor } from "../../render/style";
import { decodeImage } from "../../../../void/src/assets/image";
import { readFileBytes } from "../../../../void/src/assets/imageFile";
import { flush } from "../../core/runtime";
import {
	VoidAreaHandle, AreaKeyEvent, AreaKeyAction, AreaKeyMod, AreaPointerEvent, AreaPointerKind,
} from "../../render/voidAreaHandle";
import { DOM_DELTA_PIXEL, DOM_DELTA_LINE } from "../../render/event";
import { EditAction } from "../../render/editKeys";
import { installCaptureServices } from "../../api/captureServices";
import { installAppServices } from "../../api/services";
import { frameDriverChosen, installFrameDriver, wallClockWake } from "../../animation/frame";
import { ionCaptureServices } from "./audio";
import { ionAppServices } from "./appServices";
when (hcr) {
	import { pollReload, RELOAD_POLL_MS } from "../reloadPoll";
}
import { VoidHost, familyFont } from "../void/host";
import { TouchGesture, TrackpadPhase } from "../sokol/touch";
import {
	WindowArea,
	windowHost,
	drawArea,
	windowNode,
	deliverKey,
	deliverPointer,
	deliverDrop,
	deliverText,
	deliverPreedit,
	deliverFocus,
	deliverResize,
	logicalWidth,
	logicalHeight,
	deliverEditCommand,
} from "../void/windowHost";

when (windows) {
	@compile("./voidVisual.cpp");
}
when (macos) {
	@compile("./voidVisual.m", "-fobjc-arc");
}
when (voidProfiler) {
	import { frameStats, profilerCollect } from "../../../../void/src/void2d/frameMarks";
	import { DurationRing, ringCount, ringPercentile } from "../../../../void/src/void2d/profiler";
	import { voidProfileInput } from "../../../../void/src/void2d/frameClock.h";
}
@include("./voidVisual.h");

extern function voidVisualAttach(device: Ptr<void>, root: Ptr<void>, swapChain: int64): Ptr<void>;
extern function voidVisualDetach(root: Ptr<void>, visual: Ptr<void>): void;

const EXIT_NO_WINDOW: int32 = 1;
const EXIT_FONT_FAILED: int32 = 3;
const EXIT_VIEW_UNOWNED: int32 = 3;
const EXIT_SWAPCHAIN_REFUSED: int32 = 4;
const EXIT_NOT_X11: int32 = 5;

export interface DesktopOptions {
	title: string;
	width: number;
	height: number;
	font: string;
	fontFamily: string | null;
	x: number | null;
	y: number | null;
	titleBar: TitleBar;
}

// "overlay": on macOS the app draws under a transparent titlebar that keeps the traffic lights; Windows and Linux keep
// the standard one. The app keeps windowTitleBarInset() clear and moves the window with startWindowDrag().
export type TitleBar = "standard" | "overlay";

export function desktopOptions(title: string, width: number, height: number): DesktopOptions {
	return { title, width, height, font: "assets/font.ttf", fontFamily: null, x: null, y: null, titleBar: "standard" };
}

interface Area {
	win: Window;
	view: ViewId;
	visual: Ptr<void> | null;
	area: WindowArea;
	touch: TouchGesture;
	owed: boolean;
	shown: boolean;
}

// [frames the scene's dirty wake requested, frames drawn], since the process began.
let requestedFrames = 0;
let drawnFrames = 0;

export function frameCounts(): number[] { return [requestedFrames, drawnFrames]; }

export type OptionAsAlt = "neither" | "left" | "right" | "both";

let mainWindow: Window | null = null;
let optionAsAlt: OptionAsAlt = "neither";

export function setWindowTitle(title: string): void {
	if (mainWindow === null) { throw new Error(`setWindowTitle("${title}") ran before runWindow opened its window; the first title goes in desktopOptions`); }
	setTitle(mainWindow, title);
}

// The strip, in logical px, the app keeps clear under an overlay titlebar: zero for a standard one, in native
// fullscreen and off macOS. Read it again on each resize, because entering fullscreen zeroes it.
export function windowTitleBarInset(): TitleBarInset {
	if (mainWindow === null) { throw new Error("windowTitleBarInset() ran before runWindow opened its window"); }
	return titleBarInset(mainWindow);
}

// From a primary press handler: the window follows the pointer until the button is released.
export function startWindowDrag(): void {
	if (mainWindow === null) { throw new Error("startWindowDrag() ran before runWindow opened its window"); }
	ionStartWindowDrag(mainWindow);
}

// macOS only, kept until runWindow opens its window: which Option keys type as Alt instead of composing.
export function setOptionAsAlt(sides: OptionAsAlt): void {
	optionAsAlt = sides;
	if (mainWindow !== null) { applyOptionAsAlt(mainWindow); }
}

function applyOptionAsAlt(win: Window): void {
	ionSetOptionAsAlt(win, match (optionAsAlt) {
		"neither" => OptionAsAltNeither,
		"left" => OptionAsAltLeft,
		"right" => OptionAsAltRight,
		"both" => OptionAsAltBoth,
	});
}

// Ion keeps each image cursor until exit and holds at most 64, so one per image text, made the first time it shows.
const imageCursors = new Map<string, ImageCursor>();

function imageCursorOf(cursor: Cursor): ImageCursor {
	const known = imageCursors.get(cursor);
	if (known !== undefined) { return known as ImageCursor; }
	const spec = parseImageCursor(cursor);
	if (spec === null) { throw new Error(`cursor "${cursor}" is not an image cursor`); }
	const decoded = decodeImage(readFileBytes(spec.src));
	if (!decoded.ok) { throw new Error(`cursor image "${spec.src}" does not decode: ${decoded.error}`); }
	const pixels = decoded.value;
	const rgba: uint8[] = [];
	for (const p of pixels.pixels) {
		for (let shift: uint32 = 0; shift < 32; shift += 8) { rgba.push(((p >> shift) & (255 as uint32)) as uint8); }
	}
	const made = createCursor(rgba, pixels.width, pixels.height, Math.round(spec.hotX) as int32, Math.round(spec.hotY) as int32);
	if (!made.ok) { throw new Error(`cursor image "${spec.src}": ${made.error}`); }
	imageCursors.set(cursor, made.value);
	return made.value;
}

function showCursorOn(win: Window, cursor: Cursor): void {
	if (parseImageCursor(cursor) !== null) {
		setImageCursor(win, imageCursorOf(cursor));
		return;
	}
	setCursor(win, ionCursor(cursor));
}

export function ionCursor(cursor: Cursor): int32 {
	if (cursor === "auto" || cursor === "default") { return CursorArrow; }
	if (cursor === "pointer") { return CursorHand; }
	if (cursor === "text") { return CursorIbeam; }
	if (cursor === "crosshair") { return CursorCross; }
	if (cursor === "col-resize") { return CursorResizeH; }
	if (cursor === "row-resize") { return CursorResizeV; }
	throw new Error(`cursor "${cursor}" is neither a cursor name Ion shows nor an imageCursor`);
}

const areas: Area[] = [];
let retiredViews: ViewId[] = [];
let hostFont: FontId = DEFAULT_FONT;
let hostFamily: string | null = null;
let wired = false;
let frameFires: ((target: number) => void)[] = [];
let firing = false;

function runFrameFires(target: number): void {
	if (frameFires.length === 0) { return; }
	const due = frameFires;
	frameFires = [];
	firing = true;
	for (const fire of due) { fire(target); }
	firing = false;
}

function areaOfWindow(window: int32): Area | null {
	for (const a of areas) {
		if (a.win.id === window) { return a; }
	}
	return null;
}

function areaOfView(view: ViewId): Area | null {
	for (const a of areas) {
		if (a.view === view) { return a; }
	}
	return null;
}

export function areaScene(handle: VoidAreaHandle): Scene2D {
	for (const a of areas) {
		if (a.area.hub.handle === handle) { return a.area.vh.scene; }
	}
	throw "areaScene: this handle belongs to no open Void area of an Ion window";
}

export function voidHostOf(host: Host): VoidHost {
	for (const a of areas) {
		if (a.area.vh.host === host) { return a.area.vh; }
	}
	throw "voidHostOf: this host is not the host of a Void area in an Ion window";
}

function initGpu(): void {
	gfxSetup();
	setup2d();
	preparePipelines([BlendMode.Alpha]);
}

function drawCurrent(): void {
	const owner = areaOfView(currentView());
	if (owner === null) {
		console.log(`neon: Void asked to draw view ${currentView()}, which no area owns`);
		exit(EXIT_VIEW_UNOWNED);
	}
	const area = owner.area;
	owner.owed = false;
	drawnFrames = drawnFrames + 1;
	if (!drawArea(area)) {
		commitFrame();
		return;
	}
	if (!owner.shown) {
		owner.shown = true;
		show(owner.win);
	}
	const r = area.vh.imeRect();
	if (r !== null) {
		const s = area.scale;
		setImeRect(owner.win, (r.x * s) as int32, (r.y * s) as int32, (r.w * s) as int32, (r.h * s) as int32);
	}
}

function areaKey(e: KeyEvent): AreaKeyEvent {
	return {
		action: match (e.action) {
			KeyAction.Release => AreaKeyAction.Release,
			KeyAction.Repeat => AreaKeyAction.Repeat,
			_ => AreaKeyAction.Press,
		},
		key: e.key,
		scancode: e.scancode,
		mods: (e.mods as uint16) as BitSet<AreaKeyMod>,
		consumedMods: (e.consumedMods as uint16) as BitSet<AreaKeyMod>,
		unshifted: e.unshifted,
		text: e.text,
		imeHandled: e.imeHandled,
	};
}

// NSEvent's scroll phase as Flutter's engine reads it (FlutterViewController.mm:606 @f101991): MayBegin and Began start a
// pan-zoom, Changed moves it, Ended and Cancelled end it, Stationary moves nothing; a momentum event takes its momentum phase.
function trackpadPhase(e: PointerEvent): TrackpadPhase | null {
	const p = e.momentumPhase !== ScrollPhase.None ? e.momentumPhase : e.phase;
	if (p === ScrollPhase.MayBegin || p === ScrollPhase.Began) { return TrackpadPhase.Began; }
	if (p === ScrollPhase.Changed) { return TrackpadPhase.Changed; }
	if (p === ScrollPhase.Ended || p === ScrollPhase.Cancelled) { return TrackpadPhase.Ended; }
	return null;
}

export function areaPointer(e: PointerEvent): AreaPointerEvent {
	return {
		kind: match (e.kind) {
			PointerKind.Motion => AreaPointerKind.Motion,
			PointerKind.Wheel => AreaPointerKind.Wheel,
			PointerKind.Leave => AreaPointerKind.Leave,
			_ => AreaPointerKind.Button,
		},
		pixelX: e.x,
		pixelY: e.y,
		button: e.button,
		pressed: e.pressed,
		dx: e.dx,
		dy: e.dy,
		deltaMode: e.kind === PointerKind.Wheel && e.deltaMode === DeltaMode.Line ? DOM_DELTA_LINE : DOM_DELTA_PIXEL,
		mods: (e.mods as uint16) as BitSet<AreaKeyMod>,
	};
}

function resized(window: int32, width: int32, height: int32, scale: float64): void {
	const owner = areaOfWindow(window);
	if (owner === null || width <= (0 as int32) || height <= (0 as int32)) { return; }
	deliverResize(owner.area, width, height, scale);
	if (owner.view === ViewInvalid) {
		attachView(owner, width, height);
	} else {
		viewResize(owner.view, width, height, owner.area.scale);
	}
	owner.owed = true;
	requestFrame(owner.win);
}

function attachView(owner: Area, width: int32, height: int32): void {
	when (linux) {
		const xid = windowContentXid(owner.win);
		if (xid == (0 as int64)) {
			console.log(`neon: window ${owner.win.id} has no X11 content window for its Void view`);
			exit(EXIT_SWAPCHAIN_REFUSED);
		}
		owner.view = viewCreate(xid, width, height, owner.area.scale);
	} else {
		owner.view = viewCreate(0 as int64, width, height, owner.area.scale);
		const visual = voidVisualAttach(windowDevice(owner.win), windowRoot(owner.win), viewSwapChain(owner.view));
		if (visual === null) {
			console.log(`neon: window ${owner.win.id} refused the swapchain of view ${owner.view}`);
			exit(EXIT_SWAPCHAIN_REFUSED);
		}
		owner.visual = visual;
		commit(owner.win);
	}
}

function showWithFirstFrame(win: Window): void {
	const owner = areaOfWindow(win.id);
	if (owner === null) {
		show(win);
		return;
	}
	if (owner.view !== ViewInvalid && !viewFrame(owner.view)) { requestFrame(owner.win); }
	if (!owner.shown) {
		owner.shown = true;
		show(win);
	}
}

function wireInput(): void {
	if (wired) { return; }
	wired = true;
	embedRegister(initGpu, drawCurrent);
	viewsDeviceEnsure();
	onResize(resized);
	onFrame((window: int32, timeMs: float64): void => {
		const owner = areaOfWindow(window);
		if (owner !== null && owner.view !== ViewInvalid && !viewReady(owner.view)) {
			requestFrame(owner.win);
			return;
		}
		runFrameFires(timeMs);
		flush();
		if (owner !== null && owner.view !== ViewInvalid && (owner.owed || owner.area.vh.scene.isDirty()) && !viewFrame(owner.view)) {
			requestFrame(owner.win);
		}
		if (retiredViews.length > 0) {
			const retired = retiredViews;
			retiredViews = [];
			for (const view of retired) { viewDestroy(view); }
		}
	});
	onPointer((e: PointerEvent): void => {
		const a = areaOfWindow(e.window);
		if (a === null) { return; }
		if (e.kind === PointerKind.Wheel && (e.phase !== ScrollPhase.None || e.momentumPhase !== ScrollPhase.None)) {
			const phase = trackpadPhase(e);
			if (phase !== null) {
				a.touch.trackpadScroll(phase as TrackpadPhase, e.momentumPhase !== ScrollPhase.None, e.x, e.y, e.dx, e.dy, (e.mods as uint16) as BitSet<AreaKeyMod>);
			}
			return;
		}
		deliverPointer(a.area, areaPointer(e));
	});
	onDrop((e: DropEvent): void => {
		const a = areaOfWindow(e.window);
		if (a !== null) { deliverDrop(a.area, e.x, e.y, e.paths, e.text); }
	});
	onKey((e: KeyEvent): void => {
		when (voidProfiler) { voidProfileInput(); }
		const a = areaOfWindow(e.window);
		if (a !== null) { deliverKey(a.area, areaKey(e), keyName(e.key)); }
	});
	onEditCommand((window: int32, command: MenuRole): void => {
		const a = areaOfWindow(window);
		for (const i of EDIT_ITEMS) {
			if (a !== null && i.role === command) { deliverEditCommand(a.area, i.action); }
		}
	});
	onText((window: int32, text: string): void => {
		when (voidProfiler) { voidProfileInput(); }
		const a = areaOfWindow(window);
		if (a !== null) { deliverText(a.area, text); }
	});
	onImePreedit((window: int32, text: string, cursor: int32): void => {
		const a = areaOfWindow(window);
		if (a !== null) { deliverPreedit(a.area, text, cursor); }
	});
	onFocus((window: int32, focused: boolean): void => {
		const a = areaOfWindow(window);
		if (a !== null) { deliverFocus(a.area, focused); }
	});
}

interface EditItem {
	action: EditAction;
	role: MenuRole;
}

const EDIT_ITEMS: EditItem[] = [
	{ action: EditAction.Undo, role: MenuRole.Undo },
	{ action: EditAction.Redo, role: MenuRole.Redo },
	{ action: EditAction.Cut, role: MenuRole.Cut },
	{ action: EditAction.Copy, role: MenuRole.Copy },
	{ action: EditAction.Paste, role: MenuRole.Paste },
	{ action: EditAction.SelectAll, role: MenuRole.SelectAll },
];

function owe(win: Window): void {
	const a = areaOfWindow(win.id);
	if (a !== null) { a.owed = true; }
}

function ionWindowHost(win: Window): Host {
	return windowHost({
		name: "Ion window",
		font: hostFont,
		family: hostFamily,
		pixelWidth: (): int32 => pixelWidth(win),
		pixelHeight: (): int32 => pixelHeight(win),
		requestFrame: (): void => {
			owe(win);
			requestFrame(win);
		},
		dirty: (): void => {
			owe(win);
			if (firing) { return; }
			requestedFrames = requestedFrames + 1;
			requestFrame(win);
		},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {
			setImeRect(win, pixelX, pixelY, pixelW, pixelH);
		},
		setCursor: (cursor: Cursor): void => { showCursorOn(win, cursor); },
		clipboard: { read: readClipboardText, write: writeClipboardText },
		setEditCommands: (commands: EditAction[]): void => {
			setEditCommands(win, EDIT_ITEMS.filter((i: EditItem): boolean => commands.includes(i.action)).map((i: EditItem): MenuRole => i.role));
		},
		opened: (area: WindowArea): void => {
			setFramePolicy(win, FrameOnDemand);
			const owner: Area = { win, view: ViewInvalid, visual: null, area, touch: new TouchGesture(area), owed: true, shown: false };
			areas.push(owner);
			if (pixelWidth(win) > (0 as int32) && pixelHeight(win) > (0 as int32)) {
				attachView(owner, pixelWidth(win), pixelHeight(win));
			}
		},
		released: (area: WindowArea): void => {
			for (let i = 0; i < areas.length; i += 1) {
				const owner = areas[i];
				if (owner.area !== area) { continue; }
				areas.splice(i, 1);
				owner.touch.stop();
				when (linux) {
					if (owner.view !== ViewInvalid) { viewDestroy(owner.view); }
				} else {
					if (owner.visual !== null) {
						voidVisualDetach(windowRoot(win), owner.visual);
						owner.visual = null;
						commit(win);
					}
					if (owner.view === ViewInvalid) { return; }
					if (currentView() === owner.view) {
						retiredViews.push(owner.view);
					} else {
						viewDestroy(owner.view);
					}
				}
				return;
			}
		},
	});
}

export function windowOptionsOf(opts: DesktopOptions): WindowOptions {
	const hidden: WindowOptions = {
		...defaultOptions(opts.title, opts.width as int32, opts.height as int32),
		visible: false,
		titleBar: opts.titleBar === "overlay" ? TitleBarOverlay : TitleBarStandard,
	};
	const x = opts.x;
	const y = opts.y;
	if (x === null || y === null) { return hidden; }
	return { ...hidden, x: x as int32, y: y as int32 };
}

export function runWindow(opts: DesktopOptions, app: () => NeonNode): int32 {
	when (linux) {
		if (!requestX11()) {
			console.log("neon: Void draws only on an X11 display (XWayland included); this display is not X11");
			return EXIT_NOT_X11;
		}
	}
	const win = createWindow("main", windowOptionsOf(opts));
	if (win === null) { return EXIT_NO_WINDOW; }
	const frameWin: Window = win;
	mainWindow = frameWin;
	applyOptionAsAlt(frameWin);
	setFaceResolver(systemFace);
	registerFace(opts.font, opts.font, 400, FaceStyle.Normal);
	const family = opts.fontFamily !== null ? opts.fontFamily : opts.font;
	const font = opts.fontFamily !== null ? familyFont(family, 400, false) : addFont(opts.font);
	if (!font.ok) {
		console.log(`neon: cannot load the font ${family}: ${font.error.toString()}`);
		return EXIT_FONT_FAILED;
	}
	hostFont = font.value;
	hostFamily = family;
	wireInput();
	installCaptureServices(ionCaptureServices);
	installAppServices(ionAppServices);
	if (!frameDriverChosen()) {
		installFrameDriver({
			now: (): number => performance.now(),
			schedule: (fire: (target: number) => void): void => {
				frameFires.push(fire);
				requestFrame(frameWin);
			},
			wakeAt: wallClockWake,
		});
	}
	const host = ionWindowHost(win);
	const dispose = render((h: Host, p: HostNode, b: HostNode | null): void => { app()(h, p, b); }, host, windowNode("window"));
	showWithFirstFrame(win);
	when (hcr) {
		setInterval(pollReload, RELOAD_POLL_MS);
	}
	runLoop();
	reportProfile();
	dispose();
	mainWindow = null;
	return 0;
}

function reportProfile(): void {
	when (voidProfiler) {
		profilerCollect();
		console.log(`neon.window.profileFrames ${frameStats.frames}`);
		reportRing("Draw", frameStats.draws);
		reportRing("DirtyToPresent", frameStats.dirtyToPresent);
		reportRing("InputLatency", frameStats.inputLatency);
	}
}

when (voidProfiler) {
	function milliseconds(ns: int64): float64 { return (ns as float64) / 1000000.0; }

	function reportRing(name: string, ring: DurationRing): void {
		if (ring.ringCount() == 0) { return; }
		console.log(`neon.window.profile${name}P50.ms ${milliseconds(ring.ringPercentile(50))}`);
		console.log(`neon.window.profile${name}P99.ms ${milliseconds(ring.ringPercentile(99))}`);
	}
}
