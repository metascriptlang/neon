import { gfxSetup, fbWidth, fbHeight, dpiScale } from "../../../../void/src/host/gpu";
import { setup2d, preparePipelines } from "../../../../void/src/void2d/draw";
import { BlendMode } from "../../../../void/src/gpu/state";
import {
	AppEvent, onAppEvent, setTextInput, setImeRect, safeArea, keyboardHeight, setClipboard, clipboard, lockMouse, mouseLocked, mouseLockRefused,
	setStatusBar, StatusBarStyle,
} from "../../../../void/src/host/window";
import { publishKeyboard, publishSafeArea } from "../../render/environment";
import { canvasFont } from "./canvasFont";
import { AreaFace } from "../void/areaFace";
import { Host, HostNode, NeonNode, render } from "../../render/host";
import { NeonEvent } from "../../render/event";
import { flush } from "../../core/runtime";
import { frameDriverChosen, installFrameDriver, wallClockWake } from "../../animation/frame";
import { TextClipboard } from "../void/host";
import { WindowPointerLock } from "../void/pointerLock";
import { PointerLockOptions } from "../../render/pointerLock";
import {
	WindowArea,
	windowHost,
	drawArea,
	windowNode,
	deliverResize,
	logicalWidth,
	logicalHeight,
	syncTextInput,
	syncStatusBar,
} from "../void/windowHost";
import { SokolInput, sokolInput, deliverAppEvent, flushKey } from "./input";
when (hcr) {
	import { pollReload, RELOAD_POLL_MS } from "../reloadPoll";
}
import { androidLibrary } from "../../../../ion/src/android";

@include("../../../../void/src/host/bridge.h");

when (android) {
	@compile("../../../../void/src/host/androidAppEntry.c");
	@compile("../android/canvasApp.c");
	androidLibrary("../../../../void/src/host/android/app");
}

when (ios && !voidWatch) {
	@compile("../ios/canvasUrls.m", "-fobjc-arc");
	@compile("../ios/linking.m", "-fobjc-arc");
	@compile("../ios/wire.m", "-fobjc-arc");
}

// A URL that opens the running app reaches Linking through Void's own handler, as the Ion window host's deeplink does.
when ((ios && !voidWatch) || android) {
	import { urlEvent } from "../../api/linkingServices";
	import { niCanvasOpenedUrl } from "./canvasUrls.h";

	extern function niCanvasWatchUrls(handler: () => void): void;

	function watchUrls(): void {
		niCanvasWatchUrls((): void => {
			urlEvent(niCanvasOpenedUrl() as string);
			running().owed = true;
		});
	}
} else {
	function watchUrls(): void {}
}

extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;
extern function voidRunConfigured(w: int32, h: int32, sampleCount: int32, highDpi: int32, init: () => void, frame: () => void): void;
extern function msRunOnce(timeoutMs: int32): boolean;

when (emcc || voidCpu || (windows && !voidGlCore)) {
	function skippedFrameKeepsPicture(): boolean { return true; }
} else when ((macos || linux || ios || android) && !voidDummy) {
	import { skipFrame } from "../../../../void/src/host/gpu";

	function skippedFrameKeepsPicture(): boolean { return skipFrame(); }
} else {
	function skippedFrameKeepsPicture(): boolean { return false; }
}

when ((ios && !voidWatch) || android) {
	function startTextInput(): void {}
	function followTextFocus(area: WindowArea): void { syncTextInput(area, setTextInput); }
} else {
	function startTextInput(): void { setTextInput(true); }
	function followTextFocus(area: WindowArea): void {}
}

function showStatusBar(hidden: boolean, barStyle: string): void {
	setStatusBar(hidden, barStyle === "light-content" ? StatusBarStyle.LightContent
		: barStyle === "dark-content" ? StatusBarStyle.DarkContent : StatusBarStyle.Default);
}

function writeClipboard(text: string): boolean {
	setClipboard(text);
	return true;
}

when ((ios && !voidWatch) || android) {
	function canvasClipboard(): TextClipboard | null { return null; }
} else when (emcc) {
	function canvasClipboard(): TextClipboard | null { return { write: writeClipboard, read: null }; }
} else {
	function canvasClipboard(): TextClipboard | null { return { write: writeClipboard, read: clipboard }; }
}

when ((ios && !voidWatch) || android) {
	function canvasPointerLock(): WindowPointerLock | null { return null; }
} else {
	function canvasPointerLock(): WindowPointerLock | null {
		return {
			request: (options: PointerLockOptions): Result<void, string> => {
				if (options.unadjustedMovement === true) { return Result.err("requestPointerLock: this window has no unadjusted movement"); }
				lockMouse(true);
				return Result.ok(null);
			},
			release: (): void => { lockMouse(false); },
			held: (): boolean => mouseLocked(),
			refused: (): boolean => mouseLockRefused(),
		};
	}
}

export interface CanvasOptions {
	width: number;
	height: number;
	// A font file. null draws in Void's own font, which needs no file beside the app.
	font: string | null;
	fontFamily: string | null;
	fontBytes: uint8[] | null;
	defaultFontBytes: uint8[] | null;
	// MSAA samples of the canvas's swapchain; null keeps the host's own default (4 on the web, 1 in the macOS window).
	samples: int32 | null;
	// Hears each key before the views do, whether or not one is focused. A key it stops goes to no view nor, on a page, to the browser.
	onKey: ((e: NeonEvent) => void) | null;
}

export function canvasOptions(width: number, height: number): CanvasOptions {
	return { width, height, font: null, fontFamily: null, fontBytes: null, defaultFontBytes: null, samples: null, onKey: null };
}

interface Canvas {
	app: () => NeonNode;
	face: AreaFace;
	onKey: ((e: NeonEvent) => void) | null;
	area: WindowArea | null;
	input: SokolInput | null;
	owed: boolean;
	dispose: (() => void) | null;
	frameFires: ((target: number) => void)[];
}

let _canvas: Canvas | null = null;
let _ticks = 0;
let _requested = 0;
let _drawn = 0;

export function canvasFrameCounts(): number[] { return [_ticks, _requested, _drawn]; }

function running(): Canvas {
	if (_canvas === null) { throw new Error("canvas: sokol called back before runCanvas started it"); }
	return _canvas as Canvas;
}

function canvasHost(c: Canvas): Host {
	return windowHost({
		name: "sokol canvas",
		font: c.face.font,
		family: c.face.family,
		pixelWidth: (): int32 => fbWidth(),
		pixelHeight: (): int32 => fbHeight(),
		requestFrame: (): void => { c.owed = true; },
		dirty: (): void => {
			_requested = _requested + 1;
			c.owed = true;
		},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {
			setImeRect(pixelX, pixelY, pixelW, pixelH);
		},
		clipboard: canvasClipboard(),
		pointerLock: canvasPointerLock(),
		onKey: c.onKey,
		opened: (area: WindowArea): void => {
			if (c.input !== null) { (c.input as SokolInput).touch.stop(); }
			c.area = area;
			c.input = sokolInput(area);
			c.owed = true;
		},
		released: (area: WindowArea): void => {
			if (c.area !== area) { return; }
			if (c.input !== null) { (c.input as SokolInput).touch.stop(); }
			c.area = null;
			c.input = null;
		},
	});
}

function initCanvas(): void {
	const c = running();
	gfxSetup();
	setup2d();
	preparePipelines([BlendMode.Alpha]);
	if (!frameDriverChosen()) {
		installFrameDriver({
			now: (): number => performance.now(),
			schedule: (fire: (target: number) => void): void => {
				c.frameFires.push(fire);
				c.owed = true;
			},
			wakeAt: wallClockWake,
		});
	}
	const app = c.app;
	c.dispose = render((h: Host, p: HostNode, b: HostNode | null): void => { app()(h, p, b); }, canvasHost(c), windowNode("window"));
	onAppEvent((e: AppEvent): void => {
		if (c.input !== null) { deliverAppEvent(c.input as SokolInput, e); }
	});
	startTextInput();
	when (hcr) {
		setInterval(pollReload, RELOAD_POLL_MS);
	}
}

function frameCanvas(): void {
	_ticks = _ticks + 1;
	msRunOnce(0 as int32);
	const c = running();
	if (c.input !== null) { flushKey(c.input as SokolInput); }
	const due = c.frameFires;
	c.frameFires = [];
	const time = performance.now();
	for (const fire of due) { fire(time); }
	flush();
	if (c.area === null) { return; }
	const area = c.area as WindowArea;
	flush((): void => { area.vh.pointerLock(); });
	followTextFocus(area);
	syncStatusBar(area, showStatusBar);
	const width = fbWidth();
	const height = fbHeight();
	const scale = dpiScale();
	if (width !== area.width || height !== area.height || scale !== area.scale) {
		deliverResize(area, width, height, scale as float64);
		c.owed = true;
	}
	const inset = safeArea();
	publishSafeArea(inset.top / scale, inset.right / scale, inset.bottom / scale, inset.left / scale);
	publishKeyboard(keyboardHeight() / scale);
	if ((!c.owed && skippedFrameKeepsPicture()) || width <= (0 as int32) || height <= (0 as int32)) { return; }
	c.owed = false;
	_drawn = _drawn + 1;
	if (!drawArea(area)) { return; }
	const r = area.vh.imeRect();
	if (r !== null) {
		const s = area.scale;
		setImeRect((r.x * s) as int32, (r.y * s) as int32, (r.w * s) as int32, (r.h * s) as int32);
	}
}

export function runCanvas(opts: CanvasOptions, app: () => NeonNode): int32 {
	if (_canvas !== null) { throw new Error("runCanvas: this process already runs a canvas; sokol_app has one window"); }
	const font = canvasFont(opts.font, opts.fontFamily, opts.fontBytes, opts.defaultFontBytes);
	if (!font.ok) {
		console.log(`neon: ${font.error}`);
		return 3;
	}
	_canvas = { app, face: font.value, onKey: opts.onKey, area: null, input: null, owed: true, dispose: null, frameFires: [] };
	watchUrls();
	if (opts.samples === null) {
		voidRun(opts.width as int32, opts.height as int32, initCanvas, frameCanvas);
	} else {
		voidRunConfigured(opts.width as int32, opts.height as int32, opts.samples as int32, 1, initCanvas, frameCanvas);
	}
	const c = running();
	if (c.dispose !== null) { (c.dispose as () => void)(); }
	return 0;
}
