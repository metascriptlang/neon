// A backgroundImage's gradients on the GPU, read back from the window: the boxes of examples/macosNative/ionGradient.ms.

import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { HostNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { Style } from "../../src/render/style";
import { NeonNode } from "../../src/render/node";
import { View } from "../../src/components/primitives";
import { createVoidHost } from "../../src/platform/void/host";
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

const WIDTH: int32 = 360;
const HEIGHT: int32 = 140;
const NEAR: int32 = 6;

const vh = createVoidHost();
let drawn: int32 = 0;
let failures: int32 = 0;

function box(left: float64, top: float64, css: string): Style {
	return { position: "absolute", left, top, width: 100, height: 50, backgroundImage: css };
}

function expect(name: string, x: int32, y: int32, r: int32, g: int32, b: int32): void {
	const pixel = voidCapturePixel(0, x, y) as int64;
	const red = ((pixel >> 24) & 255) as int32;
	const green = ((pixel >> 16) & 255) as int32;
	const blue = ((pixel >> 8) & 255) as int32;
	const ok = Math.abs(red - r) <= NEAR && Math.abs(green - g) <= NEAR && Math.abs(blue - b) <= NEAR;
	if (!ok) { failures += 1; }
	console.log(`${ok ? "ok  " : "FAIL"} ${name} (${x},${y}) = ${red} ${green} ${blue}, want ${r} ${g} ${b}`);
}

function App(): NeonNode {
	return <View style={{ width: 360, height: 140 }}>
		<View style={box(10, 10, "linear-gradient(to right, red, blue)")} />
		<View style={box(130, 10, "linear-gradient(45deg, red 60%, blue 60%)")} />
		<View style={box(250, 10, "linear-gradient(to bottom right, red 50%, blue 50%)")} />
		<View style={box(10, 80, "radial-gradient(closest-side, red 50%, blue 50%)")} />
		<View style={box(130, 80, "radial-gradient(circle 40px at left top, red 50%, blue 50%)")} />
		<View style={{
			position: "absolute", left: 250, top: 80, width: 100, height: 50, borderRadius: 20, backgroundColor: "#00ff00",
			backgroundImage: "linear-gradient(to right, transparent 75%, red 75%), linear-gradient(to right, transparent 50%, blue 50%)",
		}}><View style={{ position: "absolute", left: 40, top: 20, width: 20, height: 10, zIndex: -1, backgroundColor: "#ffffff" }} /></View>
	</View>;
}

function init(): void {
	gfxSetup(); setup2d(); preparePipelines([BlendMode.Alpha]);
	render(element(<App />), vh.host, vh.root as HostNode);
}

function frame(): void {
	if (fbWidth() !== WIDTH || fbHeight() !== HEIGHT) { console.log(`FAIL framebuffer ${fbWidth()}x${fbHeight()}`); process.exit(1); }
	flush();
	vh.layout(WIDTH as float32, HEIGHT as float32, 1.0);
	vh.scene.prepare(WIDTH as float32, HEIGHT as float32, 1.0);
	beginScreenPass({ x: 0.0, y: 0.0, z: 0.0, w: 1.0 });
	vh.scene.drawScreen();
	endPass(); commit();
	drawn += 1;
	if (drawn < 3) { return; }
	if (voidCaptureGrab(0) === 0) { console.log("FAIL readback"); process.exit(1); }
	expect("to right, a quarter along", 35, 35, 190, 0, 65);
	expect("to right, three quarters along", 85, 35, 64, 0, 191);
	expect("45deg, before its stop across", 192, 35, 255, 0, 0);
	expect("45deg, past its stop across", 197, 35, 0, 0, 255);
	expect("45deg, before its stop up", 180, 23, 255, 0, 0);
	expect("45deg, past its stop up", 180, 17, 0, 0, 255);
	expect("to a corner, above the other diagonal", 270, 47, 255, 0, 0);
	expect("to a corner, below the other diagonal", 270, 52, 0, 0, 255);
	expect("ellipse, inside across", 80, 105, 255, 0, 0);
	expect("ellipse, outside across", 90, 105, 0, 0, 255);
	expect("ellipse, inside down", 60, 115, 255, 0, 0);
	expect("ellipse, outside down", 60, 121, 0, 0, 255);
	expect("circle at a corner, inside", 145, 85, 255, 0, 0);
	expect("circle at a corner, outside", 150, 100, 0, 0, 255);
	expect("the colour under a clear part", 270, 105, 0, 255, 0);
	expect("the second layer where the first is clear", 315, 85, 0, 0, 255);
	expect("the first layer on top", 340, 105, 255, 0, 0);
	expect("a child over the gradient", 295, 105, 255, 255, 255);
	expect("cut to the corner", 348, 82, 0, 0, 0);
	process.exit(failures === 0 ? 0 : 1);
}

voidRunConfigured(WIDTH, HEIGHT, 1, 0, init, frame);
