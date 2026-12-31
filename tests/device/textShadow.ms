// A Text's textShadow on the GPU, read back from the window: a copy of the glyphs in the shadow's colour at its offset,
// sharp without a blur and wider with one.

import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { HostNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { Style } from "../../src/render/style";
import { Text, View } from "../../src/components/primitives";
import { createVoidHostWith } from "../../src/platform/void/host";
import { Scene2D } from "../../../void/src/void2d/node";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { rgba } from "../../../void/src/void2d/types";
import { create, prepare, drawScreen } from "../../../void/src/void2d/scene";
import { setup2d, preparePipelines } from "../../../void/src/void2d/draw";
import { BlendMode } from "../../../void/src/gpu/state";
import { gfxSetup, fbWidth, fbHeight } from "../../../void/src/host/gpu";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";
import { voidCaptureGrab, voidCapturePixel } from "../../../void/tests/capture/capture.h";

@include("../../../void/src/host/bridge.h");
extern function voidRunConfigured(
	w: int32, h: int32, sampleCount: int32, highDpi: int32,
	init: () => void, frame: () => void,
): void;

const WIDTH: int32 = 200;
const HEIGHT: int32 = 240;
const DROP = 100;

interface Ink { count: int32; top: int32; bottom: int32; left: int32; }

function fail(message: string): void {
	console.log("FAIL textShadow device:", message);
	process.exit(1);
}

function testFont(): FontId {
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font did not load"); }
	return font.value;
}

const vh = createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), testFont());
const [look, setLook] = createSignal<Style>({ fontSize: 60, color: "#00ff00", textShadow: null });
let step: int32 = 0;
let drawn: int32 = 0;
let sharp: Ink = { count: 0, top: 0, bottom: 0, left: 0 };

function ink(lane: int32): Ink {
	const found: Ink = { count: 0, top: HEIGHT, bottom: -1, left: WIDTH };
	for (let y: int32 = 0; y < HEIGHT; y += 1) {
		for (let x: int32 = 0; x < WIDTH; x += 1) {
			const pixel = voidCapturePixel(0, x, y);
			if (pixel < 0) { fail(`pixel ${x},${y} outside the capture`); }
			if (((pixel >> ((24 - lane * 8) as int64)) & 255) < 24) { continue; }
			found.count += 1;
			if (y < found.top) { found.top = y; }
			if (y > found.bottom) { found.bottom = y; }
			if (x < found.left) { found.left = x; }
		}
	}
	return found;
}

function say(i: Ink): string { return `${i.count} pixels, rows ${i.top} to ${i.bottom}, from column ${i.left}`; }

function init(): void {
	gfxSetup(); setup2d(); preparePipelines([BlendMode.Alpha]);
	render(element(<View style={{ width: 200, height: 240, paddingLeft: 40 }}><Text style={look()}>HI</Text></View>), vh.host, vh.root as HostNode);
}

function frame(): void {
	if (fbWidth() !== WIDTH || fbHeight() !== HEIGHT) { fail(`framebuffer ${fbWidth()}x${fbHeight()}, asked ${WIDTH}x${HEIGHT}`); }
	flush();
	vh.layout(WIDTH as float32, HEIGHT as float32, 1.0);
	vh.scene.prepare(WIDTH as float32, HEIGHT as float32, 1.0);
	beginScreenPass({ x: 0.0, y: 0.0, z: 0.0, w: 1.0 });
	vh.scene.drawScreen();
	endPass(); commit();
	drawn += 1;
	if (drawn < 3) { return; }
	drawn = 0;
	if (voidCaptureGrab(0) === 0) { fail(`readback of step ${step}`); }
	const red = ink(0);
	const green = ink(1);
	console.log(`step ${step}: red ${say(red)}; green ${say(green)}`);
	if (step === 0) {
		if (green.count < 100 || red.count !== 0) { fail("a Text without a shadow draws its own colour alone"); }
		setLook({ fontSize: 60, color: "#00ff00", textShadow: `0 ${DROP}px 0 #ff0000` });
	} else if (step === 1) {
		if (Math.abs(red.top - green.top - DROP) > 1 || Math.abs(red.bottom - green.bottom - DROP) > 1 || Math.abs(red.left - green.left) > 1) { fail("a sharp shadow is the glyphs at the offset"); }
		if (Math.abs(red.count - green.count) > green.count / 10) { fail("a sharp shadow is as large as the glyphs"); }
		sharp = red;
		setLook({ fontSize: 60, color: "#00ff00", textShadow: `0 ${DROP}px 12px #ff0000` });
	} else if (step === 2) {
		if (red.top > sharp.top - 3 || red.bottom < sharp.bottom + 3 || red.left > sharp.left - 3) { fail("a blurred shadow reaches past the sharp one"); }
		if (red.top < sharp.top - 24 || red.bottom > sharp.bottom + 24) { fail("a blurred shadow stays near its glyphs"); }
		setLook({ fontSize: 60, color: "#00ff00", textShadow: `0 ${DROP}px 0 #ff0000`, filter: "invert(1)" });
	} else if (step === 3) {
		if (Math.abs(ink(2).bottom - sharp.bottom) > 1 || Math.abs(green.bottom - sharp.bottom) > 1 || red.bottom > sharp.top) { fail("the Text's own filter covers its shadow"); }
		setLook({ fontSize: 60, color: "#00ff00", textShadow: "none" });
	} else {
		if (red.count !== 0) { fail("none takes the shadow away"); }
		console.log("PASS textShadow device: a sharp shadow is the glyphs at its offset, a blurred one reaches past them, the Text's filter covers both, and none clears it");
		process.exit(0);
	}
	step += 1;
}

voidRunConfigured(WIDTH, HEIGHT, 1, 0, init, frame);
