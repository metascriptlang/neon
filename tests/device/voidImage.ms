// An Image in a Void area draws its file in its flex box beside a View, on the GPU, read back from the window.

import { accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { HostNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { NeonEvent } from "../../src/render/event";
import { imagesLoading } from "../../src/render/imageLoads";
import { settleLoads } from "../../../void/src/loader/load";
import { View } from "../../src/components/primitives";
import { Image, ImageSource } from "../../src/components/image";
import { createVoidHost } from "../../src/platform/void/host";
import { imageCache } from "../../../void/src/assets/imageLoad";
import { prepare, drawScreen } from "../../../void/src/void2d/scene";
import { setup2d, preparePipelines } from "../../../void/src/void2d/draw";
import { BlendMode } from "../../../void/src/gpu/state";
import { gfxSetup, fbWidth, fbHeight } from "../../../void/src/host/gpu";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";
import { voidCaptureBackend, voidCaptureGrab, voidCapturePixel } from "../../../void/tests/capture/capture.h";

@include("../../../void/src/host/bridge.h");
extern function voidRunConfigured(
	w: int32, h: int32, sampleCount: int32, highDpi: int32,
	init: () => void, frame: () => void,
): void;

const WIDTH: int32 = 320;
const HEIGHT: int32 = 240;
const METAL_WINDOW_BACKEND: int32 = 5;
const GREEN = "tests/device/assets/green.png";
const MISSING = "tests/device/assets/missing.png";

const vh = createVoidHost();
let step: int32 = 0;
let quiet = 0;
let waited = 0;
const loads: string[] = [];
const errors: string[] = [];
const [source, setSource] = createSignal<string>(GREEN);
const [shown, setShown] = createSignal(true);
const [twinShown, setTwinShown] = createSignal(true);

function fail(message: string): void {
	console.log("FAIL voidImage device:", message);
	process.exit(1);
}

function channel(pixel: int64, lane: int32): int64 {
	return (pixel >> ((24 - lane * 8) as int64)) & 255;
}

function describe(pixel: int64): string {
	return `rgb(${channel(pixel, 0)}, ${channel(pixel, 1)}, ${channel(pixel, 2)})`;
}

function pixelAt(x: int32, y: int32): int64 {
	const pixel = voidCapturePixel(0, x, y);
	if (pixel < 0) { fail(`pixel ${x},${y} outside the capture`); }
	return pixel;
}

function expect(x: int32, y: int32, label: string, red: boolean, green: boolean, blue: boolean): void {
	const pixel = pixelAt(x, y);
	const lit = (lane: int32): boolean => channel(pixel, lane) > 128;
	if (lit(0) !== red || lit(1) !== green || lit(2) !== blue) { fail(`${label}: ${describe(pixel)} at ${x},${y}`); }
}

function holdersOf(url: string): int32 {
	const entry = imageCache().peek(url);
	return entry === null ? 0 : entry.holders;
}

function init(): void {
	if (voidCaptureBackend() !== METAL_WINDOW_BACKEND) { fail(`readback backend ${voidCaptureBackend()}, expected the Metal window`); }
	gfxSetup(); setup2d(); preparePipelines([BlendMode.Alpha]);
	render(element(<View style={{ flexDirection: "row", width: 320, height: 240, backgroundColor: "#0000ff" }}>
		<View style={{ width: 100, height: 100, backgroundColor: "#ff0000" }} />
		{Show({ when: accessor((): boolean => shown()), children: element(
			<Image source={{ uri: source() }} resizeMode="stretch" style={{ width: 100, height: 100 }}
				onLoad={(e: NeonEvent): void => { loads.push(source()); }}
				onError={(e: NeonEvent): void => { errors.push(e.value); }} />
		) })}
		{Show({ when: accessor((): boolean => twinShown()), children: element(
			<Image source={{ uri: GREEN }} resizeMode="stretch" style={{ width: 100, height: 100 }} />
		) })}
	</View>), vh.host, vh.root as HostNode);
}

function frame(): void {
	const _waiting = settleLoads();
	if (fbWidth() !== WIDTH || fbHeight() !== HEIGHT) { fail(`framebuffer ${fbWidth()}x${fbHeight()}, asked ${WIDTH}x${HEIGHT}`); }
	flush();
	vh.layout(WIDTH as float32, HEIGHT as float32, 1.0);
	vh.scene.prepare(WIDTH as float32, HEIGHT as float32, 1.0);
	beginScreenPass({ x: 0.0, y: 0.0, z: 0.0, w: 1.0 });
	vh.scene.drawScreen();
	endPass(); commit();
	waited += 1;
	quiet = imagesLoading() === 0 ? quiet + 1 : 0;
	if (waited > 600) { fail(`step ${step}: an Image is still loading after 600 frames`); }
	if (quiet < 2) { return; }
	quiet = 0;
	waited = 0;
	if (voidCaptureGrab(0) === 0) { fail(`readback of step ${step}`); }
	if (step === 0) {
		if (loads.join(",") !== GREEN) { fail(`onLoad heard ${loads.join(",")}`); }
		expect(50, 50, "the red View", true, false, false);
		expect(150, 50, "the green Image beside it", false, true, false);
		expect(250, 50, "a second Image of the same file", false, true, false);
		expect(310, 50, "the blue background past the Images", false, false, true);
		if (holdersOf(GREEN) !== 2) { fail(`two Images of one file hold it ${holdersOf(GREEN)} times`); }
		setSource(MISSING);
	}
	if (step === 1) {
		if (errors.length !== 1 || !errors[0].includes(MISSING)) { fail(`onError heard ${errors.join(" | ")}`); }
		expect(150, 50, "the Image whose file is missing draws nothing", false, false, true);
		setSource(GREEN);
	}
	if (step === 2) {
		expect(150, 50, "the Image loads again", false, true, false);
		setShown(false);
	}
	if (step === 3) {
		expect(150, 50, "the second Image, moved into the removed one's box, still draws the shared texture", false, true, false);
		expect(250, 50, "the removed Image left the background", false, false, true);
		if (holdersOf(GREEN) !== 1) { fail(`after one of its two Images left, the file is held ${holdersOf(GREEN)} times`); }
		setTwinShown(false);
	}
	if (step === 4) {
		expect(150, 50, "the last Image of the file left", false, false, true);
		if (holdersOf(GREEN) !== 0) { fail(`the last Image of a file left ${holdersOf(GREEN)} holds`); }
		console.log("PASS voidImage device: an Image draws its file in its flex box beside a View, reports a missing file through onError, reloads, and leaves when removed; two Images of one file share one texture, which the last of them lets go");
		process.exit(0);
	}
	step += 1;
}

voidRunConfigured(WIDTH, HEIGHT, 1, 0, init, frame);
