// A guest's RenderTexture on a Mesh draws, pixel for pixel, what the same component compiled draws, before and after its words
// and its size change; the words stand the right way up, the second line at the right.
//   msc build tests/device/raiserPicture.ms --output=out/raiserPicture && out/raiserPicture   (from the Neon checkout, beside ../void)
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { render } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { AreaFrame } from "../../src/devtools/scope";
import { AreaWindow, WindowArea, windowHost, windowNode, captureNextFrame, deliverResize, drawArea, readDrawnFrame } from "../../src/platform/void/windowHost";
import { GuestProgram, GuestSlot, openGuest, loadGuest, callGuest, hostString, hostValue, boxInt } from "../../src/platform/raiser/native";
import { PictureScene } from "../platform/raiser/scene3dViews";
import { DEFAULT_FONT } from "../../../void/src/void2d/font";
import { setup2d, preparePipelines } from "../../../void/src/void2d/draw";
import { BlendMode } from "../../../void/src/gpu/state";
import { gfxSetup, fbWidth, fbHeight } from "../../../void/src/host/gpu";

@include("../../../void/src/host/bridge.h");
extern function voidRunConfigured(w: int32, h: int32, sampleCount: int32, highDpi: int32, init: () => void, frame: () => void): void;

interface Stage {
	guest: boolean;
	words: string;
	width: int32;
}

const STAGES: Stage[] = [
	{ guest: false, words: "words", width: 128 },
	{ guest: true, words: "words", width: 128 },
	{ guest: true, words: "others", width: 256 },
	{ guest: false, words: "others", width: 256 },
];

const [guest, setGuest] = createSignal(false);
const [words, setWords] = createSignal("words");
const [width, setWidth] = createSignal<int32>(128);
const areas: WindowArea[] = [];
const errors: string[] = [];
const pictures: Vec<uint8>[] = [];
let program: GuestProgram = null as unknown as GuestProgram;
let frames: int32 = 0;

function fail(message: string): void {
	console.log("FAIL raiserPicture device:", message);
	process.exit(1);
}

function init(): void {
	gfxSetup();
	setup2d();
	preparePipelines([BlendMode.Alpha]);
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { fail(opened.error); return; }
	program = opened.value;
	program.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(program, "tests/platform/raiser/scene3d.ms");
	if (!loaded.ok) { fail(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); return; }
	const window: AreaWindow = {
		name: "raiser picture device", font: DEFAULT_FONT, family: null,
		pixelWidth: (): int32 => fbWidth(), pixelHeight: (): int32 => fbHeight(),
		requestFrame: (): void => {}, dirty: (): void => {},
		setImeRect: (x: int32, y: int32, w: int32, h: int32): void => {}, setCursor: null,
		opened: (area: WindowArea): void => { areas.push(area); }, released: (area: WindowArea): void => {},
	};
	render(element(<Void style={{ backgroundColor: "#ffffff" }}>
		<Show when={guest()} fallback={PictureScene(words, width)}><GuestSlot program={program} view="picture" args={[]} /></Show>
	</Void>), windowHost(window), windowNode("window"));
}

function dark(pixels: Vec<uint8>, frame: AreaFrame, lower: boolean, right: boolean): int32 {
	let count: int32 = 0;
	for (let y: int32 = 0; y < frame.pixelHeight; y += 1) {
		for (let x: int32 = 0; x < frame.pixelWidth; x += 1) {
			if ((y >= frame.pixelHeight / 2) === lower && (x >= frame.pixelWidth / 2) === right && pixels[(y * frame.pixelWidth + x) * 4] < 128) { count += 1; }
		}
	}
	return count;
}

function differing(a: Vec<uint8>, b: Vec<uint8>): int32 {
	let count: int32 = 0;
	for (let i = 0; i < a.length; i += 1) { if (a[i] !== b[i]) { count += 1; } }
	return count;
}

function check(frame: AreaFrame): void {
	let pixels: Vec<uint8> = new Array(frame.pixelWidth * frame.pixelHeight * 4);
	const refused = readDrawnFrame(areas[0], pixels);
	if (refused !== null) { fail(`the frame was not read: ${refused}`); return; }
	const at = STAGES[pictures.length];
	const inked = [dark(pixels, frame, false, false), dark(pixels, frame, false, true), dark(pixels, frame, true, false), dark(pixels, frame, true, true)];
	// The words wrap at 128, so in a wider picture they stand in its left part.
	if (at.width === 128 && (inked[0] < 20 || inked[1] < 20 || inked[2] !== 0 || inked[3] < 20)) {
		fail(`${at.guest ? "guest" : "compiled"} "${at.words}": dark pixels by quarter ${inked.join(", ")}; the first line is centred above, the second at the right below`);
	}
	if (inked[0] < 20) { fail(`${at.guest ? "guest" : "compiled"} "${at.words}": no words in the picture`); }
	pictures.push(pixels);
}

function frame(): void {
	if (errors.length > 0) { fail(errors.join(" | ")); return; }
	const area = areas[0];
	if (frames === 0) { deliverResize(area, fbWidth(), fbHeight(), 1.0); }
	const turn = frames % 4;
	if (turn === 0) {
		const at = STAGES[frames / 4];
		setWords(at.words);
		setWidth(at.width);
		setGuest(at.guest);
		const told = callGuest(program, "setWords", [hostString(at.words), hostValue(boxInt(at.width))]);
		if (!told.ok) { fail(told.error); return; }
		flush();
	}
	if (turn === 2) {
		captureNextFrame(area, { drawn: check, committed: (): void => {}, dropped: (why: string): void => { fail(why); } }, (): void => {});
	}
	drawArea(area);
	frames += 1;
	if (frames < STAGES.length * 4) { return; }
	const same = [differing(pictures[0], pictures[1]), differing(pictures[2], pictures[3])];
	if (same[0] !== 0 || same[1] !== 0) { fail(`the guest and its compiled twin differ in ${same.join(" and ")} bytes`); return; }
	if (differing(pictures[0], pictures[2]) === 0) { fail("other words drew the same picture"); return; }
	console.log("PASS raiserPicture device: a guest's RenderTexture draws what its compiled twin draws, and follows its words and its size");
	process.exit(0);
}

voidRunConfigured(320, 240, 1, 0, init, frame);
