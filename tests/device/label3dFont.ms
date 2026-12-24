// Label3D in a window's Void takes the window's font, on the GPU.
//   msc build tests/device/label3dFont.ms --output=out/label3dFont && out/label3dFont   (from the Neon checkout, beside ../void)
// Exits 0 once a label without textStyle is shaped in the window font, one naming a FontFaces family in that declared file, and one
// whose file comes late in the window font first, counted as loading, and in its own once it is in.

import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3D, Label3D } from "../../src/components/scene3d";
import { AreaWindow, WindowArea, windowHost, windowNode } from "../../src/platform/void/windowHost";
import { FontId, DEFAULT_FONT, addFont, fontFace } from "../../../void/src/void2d/font";
import { FontFaces } from "../../src/render/fontFaces";
import { imagesLoading } from "../../src/render/imageLoads";
import { labelTexts } from "../../../void/src/void2d/labelText";
import { setup2d, preparePipelines } from "../../../void/src/void2d/draw";
import { BlendMode } from "../../../void/src/gpu/state";
import { gfxSetup } from "../../../void/src/host/gpu";
import { LoadState, settleLoads } from "../../../void/src/loader/load";
import { RemoteFile, readRemoteFilesWith } from "../../../void/src/loader/file";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { flush } from "../../src/core/runtime";

@include("../../../void/src/host/bridge.h");
extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

const FONT_PATH = "../void/assets/font.ttf";
const LATE_URL = "https://fonts.test/late.ttf";
const LATE_FILE = "../void/tests/fonts/cascadiaSubset.ttf";
const FRAMES_TO_ARRIVE = 200;
let font: FontId = DEFAULT_FONT;
const late = new RemoteFile();
let frames = 0;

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
	readRemoteFilesWith((url, queued, revalidate, request): RemoteFile => late);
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
	render(element(<Void><FontFaces faces={[{ family: "Stat", src: "../void/tests/fonts/NotoSansSC-subset.ttf", weight: "700" }, { family: "Late", src: LATE_URL }]}><Scene3D>
		<Label3D text="window font" />
		<Label3D text="declared font" fontFamily="Stat" fontWeight="bold" />
		<Label3D text="late font" fontFamily="Late" />
	</Scene3D></FontFaces></Void>), windowHost(window), windowNode("window"));
}

function frame(): void {
	const shaped = fontOf("window font");
	if (shaped !== font) { fail("a Label3D without textStyle shaped in font " + (shaped as int32).toString() + ", not the window's " + (font as int32).toString()); }
	const declared = fontOf("declared font");
	if (fontFace(declared) === fontFace(font)) { fail("a Label3D naming the declared family \"Stat\" shaped in the window's face"); }
	frames += 1;
	const arrived = fontFace(fontOf("late font")) !== fontFace(font);
	if (frames === 1) {
		if (arrived) { fail("a Label3D whose file has not arrived did not shape in the window's face"); }
		if (imagesLoading() !== 1) { fail(`${imagesLoading()} counted as loading beside a Label3D whose file is on its way`); }
		late.read = readFileBytes(LATE_FILE);
		late.state = LoadState.Ready;
	}
	if (!arrived) {
		if (frames > FRAMES_TO_ARRIVE) { fail("a Label3D kept the window's face after its file arrived"); }
		settleLoads();
		flush();
		return;
	}
	if (imagesLoading() !== 0) { fail(`${imagesLoading()} counted as loading after the file arrived`); }
	console.log("PASS Label3D font device: the label takes the window font, a declared family its own file, and a late one once it is in");
	process.exit(0);
}

voidRun(320, 240, init, frame);
