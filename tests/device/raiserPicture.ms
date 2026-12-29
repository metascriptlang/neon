// A guest's RenderTexture on a Mesh draws, pixel for pixel, what the same component compiled draws, before and after its words
// and its size change; the words stand the right way up, the second line at the right. Hidden, shown again and moved in a
// list, it leaves with its Mesh and says nothing; taken away from under a Mesh, it tells the guest and the host draws on.
//   msc build tests/device/raiserPicture.ms --output=out/raiserPicture && out/raiserPicture   (from the Neon checkout, beside ../void)
import { Accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { For } from "../../src/macros/ui/flow";
import { render } from "../../src/render/host";
import { NeonNode } from "../../src/render/node";
import { Void } from "../../src/components/primitives";
import { AreaFrame } from "../../src/devtools/scope";
import { AreaWindow, WindowArea, windowHost, windowNode, captureNextFrame, deliverResize, drawArea, readDrawnFrame } from "../../src/platform/void/windowHost";
import { GuestProgram, GuestSlot, openGuest, loadGuest, callGuest, hostString, hostValue, boxBool, boxInt, RaiserHostValue } from "../../src/platform/raiser/native";
import { PictureScene } from "../platform/raiser/scene3dViews";
import { DEFAULT_FONT } from "../../../void/src/void2d/font";
import { setup2d, preparePipelines } from "../../../void/src/void2d/draw";
import { BlendMode } from "../../../void/src/gpu/state";
import { gfxSetup, fbWidth, fbHeight } from "../../../void/src/host/gpu";

@include("../../../void/src/host/bridge.h");
extern function voidRunConfigured(w: int32, h: int32, sampleCount: int32, highDpi: int32, init: () => void, frame: () => void): void;

interface Stage {
	name: string;
	view: string;
	act?: () => void;
	// The stage whose picture this one equals.
	same?: int32;
	dark?: (quarters: int32[]) => boolean;
	says?: string;
}

const COMPILED = "";
const [view, setView] = createSignal(COMPILED);
const [words, setWords] = createSignal("words");
const [width, setWidth] = createSignal<int32>(128);

function guest(name: string, args: RaiserHostValue[]): void {
	const told = callGuest(program, name, args);
	if (!told.ok) { fail(`${name}: ${told.error}`); }
}

function write(text: string, wide: int32): void {
	setWords(text);
	setWidth(wide);
	guest("setWords", [hostString(text), hostValue(boxInt(wide))]);
}

function show(shown: boolean): void { guest("showPicture", [hostValue(boxBool(shown))]); }

const upright = (q: int32[]): boolean => q[0] > 20 && q[1] > 20 && q[2] === 0 && q[3] > 20;
const inked = (q: int32[]): boolean => q[0] > 20;
const blank = (q: int32[]): boolean => q[0] + q[1] + q[2] + q[3] === 0;

const STAGES: Stage[] = [
	{ name: "compiled", view: COMPILED, dark: upright },
	{ name: "its guest", view: "picture", same: 0 },
	{ name: "other words in a wider picture", view: "picture", act: (): void => { write("others", 256); }, dark: inked },
	{ name: "the same, compiled", view: COMPILED, same: 2 },
	{ name: "in a Show", view: "shownPicture", act: (): void => { write("words", 128); }, same: 0 },
	{ name: "hidden", view: "shownPicture", act: (): void => { show(false); }, dark: blank },
	{ name: "shown again", view: "shownPicture", act: (): void => { show(true); }, same: 0 },
	{ name: "two in a list", view: "pictureList", act: (): void => { guest("setItems", [hostString("a,b")]); }, dark: (q: int32[]): boolean => q[0] > 0 && q[2] > 0 },
	{ name: "the list turned round", view: "pictureList", act: (): void => { guest("setItems", [hostString("b,a")]); }, same: 7 },
	{ name: "one of them gone", view: "pictureList", act: (): void => { guest("setItems", [hostString("b")]); }, dark: (q: int32[]): boolean => q[0] + q[1] === 0 && q[2] > 0 },
	{ name: "beside a Mesh of its own", view: "orphanedPicture", same: 0 },
	{ name: "gone from under the Mesh", view: "orphanedPicture", act: (): void => { show(false); }, same: 0, says: "RenderTexture: a Mesh still shows its material" },
	{ name: "and a frame later", view: "orphanedPicture", same: 0 },
	{ name: "after that scene closed", view: "picture", act: (): void => { show(true); }, same: 0 },
];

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
		<For each={[view()]}>{(name: string, at: Accessor<number>): NeonNode => name === COMPILED ? PictureScene(words, width) : <GuestSlot program={program} view={name} args={[]} />}</For>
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
	const quarters = [dark(pixels, frame, false, false), dark(pixels, frame, false, true), dark(pixels, frame, true, false), dark(pixels, frame, true, true)];
	if (at.dark !== null && !(at.dark as (quarters: int32[]) => boolean)(quarters)) { fail(`${at.name}: dark pixels by quarter ${quarters.join(", ")}`); }
	if (at.same !== null) {
		const other = at.same as int32;
		const off = differing(pictures[other], pixels);
		if (off !== 0) { fail(`${at.name}: ${off} bytes differ from "${STAGES[other].name}", dark pixels by quarter ${quarters.join(", ")}`); }
	}
	pictures.push(pixels);
}

function frame(): void {
	const area = areas[0];
	if (frames === 0) { deliverResize(area, fbWidth(), fbHeight(), 1.0); }
	const at = STAGES[frames / 4];
	const turn = frames % 4;
	if (turn === 0) {
		setView(at.view);
		flush();
		if (at.act !== null) { (at.act as () => void)(); }
		flush();
	}
	if (turn === 2) {
		captureNextFrame(area, { drawn: check, committed: (): void => {}, dropped: (why: string): void => { fail(why); } }, (): void => {});
	}
	drawArea(area);
	if (turn === 3) {
		const said = errors.join(" | ");
		errors.length = 0;
		const wanted = at.says;
		if (wanted === null ? said !== "" : !said.includes(wanted as string)) { fail(`${at.name}: the guest heard "${said}"`); }
	}
	frames += 1;
	if (frames < STAGES.length * 4) { return; }
	console.log(`PASS raiserPicture device: a guest's RenderTexture draws what its compiled twin draws, and leaves in step with its Mesh, ${STAGES.length} stages`);
	process.exit(0);
}

voidRunConfigured(320, 240, 1, 0, init, frame);
