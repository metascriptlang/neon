// A Scene3D or Scene2D in a <Void> nested in the window's area fills that box alone, follows a zoom, a clip, a filter,
// round corners and a 3D tilt around it, takes a press where it is drawn, and precompiles there.
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { render } from "../../src/render/host";
import { Style } from "../../src/render/style";
import { NeonNode } from "../../src/render/node";
import { Void, View } from "../../src/components/primitives";
import { Scene2D } from "../../src/components/scene2d";
import { Scene3D, Mesh, Pointer3DEvent } from "../../src/components/scene3d";
import { AreaPointerKind } from "../../src/render/voidAreaHandle";
import { AreaFrame } from "../../src/devtools/scope";
import { AreaWindow, WindowArea, windowHost, windowNode, captureNextFrame, deliverPointer, deliverResize, drawArea, readDrawnFrame } from "../../src/platform/void/windowHost";
import { MeshData, Rgba, addQuad } from "../../../void/src/void3d/meshData";
import { vec3 } from "../../../void/src/math/math3d";
import { rgba } from "../../../void/src/void2d/types";
import { DEFAULT_FONT } from "../../../void/src/void2d/font";
import { setup2d, preparePipelines } from "../../../void/src/void2d/draw";
import { BlendMode } from "../../../void/src/gpu/state";
import { gfxSetup, fbWidth, fbHeight } from "../../../void/src/host/gpu";

@include("../../../void/src/host/bridge.h");
extern function voidRunConfigured(
	w: int32, h: int32, sampleCount: int32, highDpi: int32,
	init: () => void, frame: () => void,
): void;

interface Stage {
	name: string;
	pane: Style;
	inside: [int32, int32];
	outside: [int32, int32] | null;
	flat: boolean;
	overScreen: boolean;
	middle?: int32;
}

const WHOLE: Style = { position: "absolute", left: 0, top: 0, right: 0, bottom: 0 };

const STAGES: Stage[] = [
	{ name: "plain", pane: { flex: 1 }, inside: [110, 60], outside: [50, 60], flat: false, overScreen: false },
	{ name: "zoomed and clipped", pane: { flex: 1, overflow: "hidden", transform: "scale(0.5)" }, inside: [130, 36], outside: [110, 60], flat: false, overScreen: false },
	{ name: "filtered", pane: { flex: 1, filter: "drop-shadow(0px 0px 1px #000000)" }, inside: [110, 60], outside: [50, 60], flat: false, overScreen: false },
	{ name: "rounded", pane: { flex: 1, overflow: "hidden", borderRadius: 40 }, inside: [110, 60], outside: [104, 4], flat: false, overScreen: false },
	{ name: "tilted", pane: { flex: 1, transform: "perspective(400px) rotateY(60deg)" }, inside: [150, 8], outside: [110, 60], flat: false, overScreen: false },
	{ name: "grown to the window", pane: { ...WHOLE, filter: "drop-shadow(0px 0px 1px #000000)" }, inside: [190, 60], outside: null, flat: false, overScreen: false },
	{ name: "shrunk", pane: { position: "absolute", left: 0, top: 0, bottom: 0, width: 60 }, inside: [30, 10], outside: [80, 60], flat: false, overScreen: false, middle: 30 },
	{ name: "a Scene2D", pane: { flex: 1 }, inside: [110, 60], outside: [50, 60], flat: true, overScreen: false },
	{ name: "the whole window", pane: WHOLE, inside: [10, 60], outside: null, flat: false, overScreen: true },
	{ name: "the whole window, filtered", pane: { ...WHOLE, filter: "drop-shadow(0px 0px 1px #000000)" }, inside: [10, 60], outside: null, flat: false, overScreen: false },
	{ name: "the whole window again", pane: WHOLE, inside: [10, 60], outside: null, flat: false, overScreen: true },
	{ name: "the whole window, in a clip around it", pane: { ...WHOLE, overflow: "hidden" }, inside: [10, 60], outside: null, flat: false, overScreen: true },
	{ name: "the whole window, in round corners", pane: { ...WHOLE, overflow: "hidden", borderRadius: 40 }, inside: [10, 60], outside: [2, 2], flat: false, overScreen: false },
	{ name: "the whole window, in two round bottom corners", pane: { ...WHOLE, overflow: "hidden", borderBottomLeftRadius: 40, borderBottomRightRadius: 40 }, inside: [2, 2], outside: [2, 118], flat: false, overScreen: false },
	{ name: "a Scene2D over the whole window", pane: WHOLE, inside: [10, 60], outside: null, flat: true, overScreen: true },
];

const [stage, setStage] = createSignal(0);
const [warming, setWarming] = createSignal(false);
const areas: WindowArea[] = [];
const pressed: string[] = [];
const progress: float64[] = [];
let frames: int32 = 0;

function fail(message: string): void {
	console.log("FAIL nested scene device:", message);
	process.exit(1);
}

function square(): MeshData {
	let data: MeshData = MeshData.empty();
	const white: Rgba = { red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0 };
	const made = addQuad(data, vec3(-1.0, -1.0, 0.0), vec3(1.0, -1.0, 0.0), vec3(1.0, 1.0, 0.0), vec3(-1.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0), white);
	if (!made.ok) { fail(made.error.toString()); }
	return data;
}

function init(): void {
	gfxSetup();
	setup2d();
	preparePipelines([BlendMode.Alpha]);
	const window: AreaWindow = {
		name: "nested scene device", font: DEFAULT_FONT, family: null,
		pixelWidth: (): int32 => fbWidth(), pixelHeight: (): int32 => fbHeight(),
		requestFrame: (): void => {}, dirty: (): void => {},
		setImeRect: (x: int32, y: int32, w: int32, h: int32): void => {}, setCursor: null,
		opened: (area: WindowArea): void => { areas.push(area); }, released: (area: WindowArea): void => {},
	};
	const shape = square();
	const flat: NeonNode = element(<Scene2D clear={rgba(1.0, 0.0, 0.0, 1.0)} />);
	const solid: NeonNode = element(
		<Scene3D background={{ x: 1.0, y: 0.0, z: 0.0, w: 1.0 }}>
			<Mesh geometry={shape} onPress={(e: Pointer3DEvent): void => { pressed.push("mesh"); }} />
		</Scene3D>
	);
	render(element(
		<Void style={{ backgroundColor: "#000000" }}>
			<View style={{ flex: 1, flexDirection: "row" }}>
				<View style={{ flex: 1 }} />
				<View style={STAGES[stage()].pane}>
					<Void style={{ flex: 1 }}>
						<Show when={STAGES[stage()].flat} fallback={solid}>{flat}</Show>
						<Show when={warming()}>
							<Scene3D precompile={true} precompileBudgetMs={0.0} onPrecompile={(done: float64): void => { progress.push(done); }}>
								<Mesh geometry={shape} />
							</Scene3D>
						</Show>
					</Void>
				</View>
			</View>
		</Void>
	), windowHost(window), windowNode("window"));
}

function press(x: int32, y: int32): string {
	pressed.length = 0;
	for (const down of [true, false]) {
		deliverPointer(areas[0], { kind: AreaPointerKind.Button, pixelX: x as float64, pixelY: y as float64, button: 1, pressed: down, dx: 0.0, dy: 0.0 });
	}
	flush();
	return pressed.join(",");
}

function middleOf(at: Stage): int32 {
	return at.middle ?? (at.pane.position === "absolute" ? 100 : 150);
}

function check(frame: AreaFrame): void {
	const at = STAGES[stage()];
	let pixels: Vec<uint8> = new Array(frame.pixelWidth * frame.pixelHeight * 4);
	const refused = readDrawnFrame(areas[0], pixels);
	if (refused !== null) { fail(`the frame was not read: ${refused}`); return; }
	const seen = (x: int32, y: int32): string => {
		const i = (y * frame.pixelWidth + x) * 4;
		return `${pixels[i]},${pixels[i + 1]},${pixels[i + 2]}`;
	};
	const inside = seen(at.inside[0], at.inside[1]);
	const outside = at.outside === null ? "0,0,0" : seen(at.outside[0], at.outside[1]);
	const centre = seen(middleOf(at), 60);
	const over = areas[0].subs.some((s): boolean => s.overScreen);
	if (over !== at.overScreen) { fail(`${at.name}: drawn ${over ? "over the screen" : "as an image"}`); }
	if (inside !== "255,0,0") { fail(`${at.name}: ${at.inside[0]},${at.inside[1]} in the box is ${inside}, not the scene's red`); }
	if (outside !== "0,0,0") { fail(`${at.name}: a pixel outside the box is ${outside}, not the window's black`); }
	if (at.flat !== (centre === "255,0,0")) { fail(`${at.name}: the box's centre is ${centre}`); }
}

function frame(): void {
	const area = areas[0];
	if (frames === 0) { deliverResize(area, fbWidth(), fbHeight(), 1.0); }
	const turn = frames % 4;
	if (turn === 2) {
		captureNextFrame(area, { drawn: check, committed: (): void => {}, dropped: (why: string): void => { fail(why); } }, (): void => {});
	}
	if (turn === 3) {
		const at = STAGES[stage()];
		if (!at.flat && press(middleOf(at), 60) !== "mesh") { fail(`${at.name}: a press on the mesh was not heard`); }
		if (at.outside !== null && press(at.outside[0], at.outside[1]) !== "") { fail(`${at.name}: a press outside the box reached the mesh`); }
		if (at.name === "filtered") {
			if (!warming()) { setWarming(true); flush(); }
			if (progress.length === 0 || progress[progress.length - 1] < 1.0) {
				if (frames > 200) { fail(`a scene precompiling in a filtered pane reported [${progress.join(",")}]`); }
				drawArea(area);
				frames += 4;
				return;
			}
			setWarming(false);
		}
		if (stage() === STAGES.length - 1) {
			console.log("PASS nested scene device: a Scene3D fills its nested <Void>'s box alone, plain, grown, shrunk, zoomed and clipped, filtered, rounded and tilted, takes a press there and precompiles there; a Scene2D does too; one that fills a plain window draws over the screen, in a clip around it too, and as an image while a filter is on");
			process.exit(0);
		}
		setStage(stage() + 1);
		flush();
	}
	if (!drawArea(area)) { fail("the area did not draw"); return; }
	frames += 1;
}

voidRunConfigured(200, 120, 1, 0, init, frame);
