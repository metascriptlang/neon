// Label3D in a window's Void takes the window's font, on the GPU.
//   msc build tests/device/label3dFont.ms --output=out/label3dFont && out/label3dFont   (from the Neon checkout, beside ../void)
// Exits 0 once a label without textStyle is shaped in the window font, and one naming a FontFaces family in that declared file.

import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3D, Label3D } from "../../src/components/scene3d";
import { AreaWindow, WindowArea, windowHost, windowNode } from "../../src/platform/void/windowHost";
import { FontId, DEFAULT_FONT, addFont, fontFace } from "../../../void/src/void2d/font";
import { FontFaces } from "../../src/render/fontFaces";
import { labelTexts } from "../../../void/src/void2d/labelText";
import { setup2d, preparePipelines } from "../../../void/src/void2d/draw";
import { BlendMode } from "../../../void/src/gpu/state";
import { gfxSetup } from "../../../void/src/host/gpu";

@include("../../../void/src/host/bridge.h");
extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

const FONT_PATH = "../void/assets/font.ttf";
let font: FontId = DEFAULT_FONT;

function fail(message: string): void {
	console.log("FAIL Label3D font device:", message);
	process.exit(1);
}

function fontOf(text: string): FontId {
	for (const entry of labelTexts) {
		if (entry.text === text) { return entry.style.font; }
	}
	fail("no label shaped \"" + text + "\"");
	return DEFAULT_FONT;
}

function init(): void {
	gfxSetup();
	setup2d();
	preparePipelines([BlendMode.Alpha]);
	const loaded = addFont(FONT_PATH);
	if (!loaded.ok) { fail("the test font did not load from " + FONT_PATH); return; }
	font = loaded.value;
	const window: AreaWindow = {
		name: "label3d font window",
		font: font,
		family: null,
		pixelWidth: (): int32 => 320 as int32,
		pixelHeight: (): int32 => 240 as int32,
		requestFrame: (): void => {},
		dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		opened: (area: WindowArea): void => {},
		released: (area: WindowArea): void => {},
	};
	render(element(<Void><FontFaces faces={[{ family: "Stat", src: "../void/tests/fonts/NotoSansSC-subset.ttf", weight: "700" }]}><Scene3D>
		<Label3D text="window font" />
		<Label3D text="declared font" fontFamily="Stat" fontWeight="bold" />
	</Scene3D></FontFaces></Void>), windowHost(window), windowNode("window"));
}

function frame(): void {
	const shaped = fontOf("window font");
	if (shaped !== font) { fail("a Label3D without textStyle shaped in font " + (shaped as int32).toString() + ", not the window's " + (font as int32).toString()); }
	const declared = fontOf("declared font");
	if (fontFace(declared) === fontFace(font)) { fail("a Label3D naming the declared family \"Stat\" shaped in the window's face"); }
	console.log("PASS Label3D font device: the label takes the window font, and a declared family its own file");
	process.exit(0);
}

voidRun(320, 240, init, frame);
