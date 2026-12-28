// An effect whose simTarget is Gpu draws through Particles as the same effect on the CPU does, as points and as sheet
// quads whose sheet changes with its frames while mounted, and leaves no buffer behind.
//   msc build tests/device/scene3dParticlesGpu.ms --output=out/device/scene3dParticlesGpu && out/device/scene3dParticlesGpu
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { useManualFrames } from "../../src/animation/frame";
import { render } from "../../src/render/host";
import { NeonNode } from "../../src/render/node";
import { Void } from "../../src/components/primitives";
import { Scene3DHandle } from "../../src/components/scene3d/core";
import { Scene3D } from "../../src/components/scene3d/scene";
import { Camera3D } from "../../src/components/scene3d/camera";
import { Particles } from "../../src/components/scene3d/particles";
import { AreaFrame } from "../../src/devtools/scope";
import { AreaWindow, WindowArea, windowHost, windowNode, captureNextFrame, deliverResize, drawArea, readDrawnFrame } from "../../src/platform/void/windowHost";
import { ParticleSystemAsset, ParticleEffect, SimTarget, ShapeType, defaults } from "../../../void/src/particles/asset";
import { constantCurve } from "../../../void/src/particles/curve";
import { MaterialId, NO_MATERIAL, addMaterial, addTexture } from "../../../void/src/void3d/draw";
import { Material, MaterialKind } from "../../../void/src/void3d/material";
import { MaterialDescription } from "../../../void/src/void3d/materialDescription";
import { addDescribedMaterial } from "../../../void/src/void3d/describedMaterial";
import { FilterMode, Wrap } from "../../../void/src/gpu/state";
import { Program } from "../../../void/src/void3d/gpu3d";
import { AtlasTile } from "../../../void/src/void3d/billboard";
import { vec3, vec4 } from "../../../void/src/math/math3d";
import { DEFAULT_FONT } from "../../../void/src/void2d/font";
import { setup2d } from "../../../void/src/void2d/draw";
import { gfxSetup, fbWidth, fbHeight } from "../../../void/src/host/gpu";
import { liveBuffers } from "../../../void/src/gpu/door";

@include("../../../void/src/host/bridge.h");
extern function voidRunConfigured(
	w: int32, h: int32, sampleCount: int32, highDpi: int32,
	init: () => void, frame: () => void,
): void;

const WHOLE: Vec<AtlasTile> = [{ u: 0.0, v: 0.0, u2: 1.0, v2: 1.0 }];
const HALVES: Vec<AtlasTile> = [{ u: 0.0, v: 0.0, u2: 0.5, v2: 1.0 }, { u: 0.5, v: 0.0, u2: 1.0, v2: 1.0 }];
const STEPS = 20;
const clock = useManualFrames();
const areas: WindowArea[] = [];
const shots: Vec<uint8>[] = [];
const [run, setRun] = createSignal(0);
const [shown, setShown] = createSignal(false);
const [sheet, setSheet] = createSignal(false);
let points: MaterialId = NO_MATERIAL;
let quads: MaterialId = NO_MATERIAL;
let frames: int32 = 0;
let firstLeft: int32 = 0;

function fail(message: string): void {
	console.log("FAIL Particles on the GPU:", message);
	process.exit(1);
}

function nameOf(at: int32): string { return `${at < 2 ? "points" : "quads"} on the ${at % 2 === 0 ? "CPU" : "GPU"}`; }

function sparks(target: SimTarget): ParticleEffect {
	const base = ParticleSystemAsset.defaults();
	return { systems: [{
		...base, simTarget: target,
		main: {
			...base.main, duration: 5.0, startLifetime: constantCurve(2.0), startSpeed: constantCurve(1.0),
			startSizeX: constantCurve(0.3), maxParticles: 64,
		},
		emission: { ...base.emission, rateOverTime: constantCurve(100.0) },
		shape: { ...base.shape, shapeType: ShapeType.Sphere, radius: 0.5 },
		textureSheetAnimation: { ...base.textureSheetAnimation, enabled: sheet(), numTilesX: sheet() ? 2 : 1, frameOverTime: constantCurve(0.75) },
	}] };
}

function pointMaterial(handle: Scene3DHandle): MaterialId {
	const added = addMaterial(handle.context, Material.ofKind(Program.Particle, MaterialKind.Add));
	if (!added.ok) { fail(`the point material was refused: ${added.error.toString()}`); return NO_MATERIAL; }
	return added.value;
}

// A sheet of two tiles, red then green, so a quad that shows the wrong tile is the wrong colour.
function sheetMaterial(handle: Scene3DHandle): MaterialId {
	const texels: uint32[] = [0xFF0000FF, 0xFF00FF00];
	const atlas = addTexture(handle.context, { pixels: texels, width: 2, height: 1, filter: FilterMode.Nearest, wrap: Wrap.Clamp });
	if (!atlas.ok) { fail(`the sheet was refused: ${atlas.error.toString()}`); return NO_MATERIAL; }
	const made = addDescribedMaterial(handle.context, {
		...MaterialDescription.of(Program.ParticleVisual, MaterialKind.Add), uniforms: [1, 1, 1, 1, 1, 0, 1, 0],
	}, atlas.value);
	if (!made.ok) { fail(`the sheet material was refused: ${made.error}`); return NO_MATERIAL; }
	return made.value.material;
}

function effectOfRun(): ParticleEffect { return sparks(run() % 2 === 0 ? SimTarget.Cpu : SimTarget.Gpu); }

function init(): void {
	gfxSetup();
	setup2d();
	const window: AreaWindow = {
		name: "particles on the gpu", font: DEFAULT_FONT,
		pixelWidth: (): int32 => fbWidth(), pixelHeight: (): int32 => fbHeight(),
		requestFrame: (): void => {}, dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		opened: (area: WindowArea): void => { areas.push(area); }, released: (area: WindowArea): void => {},
	};
	const asPoints = (): NeonNode => element(<Particles effect={effectOfRun()} material={points} seed={7} />);
	const asQuads = (): NeonNode => element(<Particles effect={effectOfRun()} material={quads} frames={sheet() ? HALVES : WHOLE} seed={7} />);
	render(element(<Void>
		<Scene3D background={vec4(0.0, 0.0, 0.0, 1.0)} ref={(value: Scene3DHandle): void => {
			points = pointMaterial(value);
			quads = sheetMaterial(value);
		}}>
			<Camera3D active={true} position={vec3(0.0, 0.0, 4.0)} />
			<Show when={shown() && run() < 2}>{asPoints()}</Show>
			<Show when={shown() && run() >= 2}>{asQuads()}</Show>
		</Scene3D>
	</Void>), windowHost(window), windowNode("window"));
}

function keep(frame: AreaFrame): void {
	let pixels: Vec<uint8> = new Array(frame.pixelWidth * frame.pixelHeight * 4);
	const refused = readDrawnFrame(areas[0], pixels);
	if (refused !== null) { fail(`the frame was not read: ${refused}`); return; }
	shots.push(pixels);
}

function compare(cpu: Vec<uint8>, gpu: Vec<uint8>, what: string): void {
	let lit = 0;
	let apart = 0;
	for (let i = 0; i < cpu.length; i += 4) {
		let shows = false;
		let differs = false;
		for (let c = i; c < i + 3; c += 1) {
			if (cpu[c] > 16 || gpu[c] > 16) { shows = true; }
			if (Math.abs((cpu[c] as int32) - (gpu[c] as int32)) > 24) { differs = true; }
		}
		if (shows) { lit += 1; }
		if (differs) { apart += 1; }
	}
	console.log(`${what}: ${lit} pixels lit, ${apart} apart`);
	if (lit < 400) { fail(`${what}: only ${lit} pixels are lit, so the pictures say nothing`); }
	if (apart * 50 > lit) { fail(`${what}: ${apart} of ${lit} lit pixels differ between the CPU and the GPU`); }
}

// The quads show the sheet's second tile, the green one; red and blue may trade places in the bytes, green cannot. A
// sample on the line between the tiles may take the first, so up to 2 % may be another colour, as compare allows.
function checkSecondTile(picture: Vec<uint8>): void {
	let green = 0;
	let other = 0;
	for (let i = 0; i < picture.length; i += 4) {
		const side: uint8 = picture[i] > picture[i + 2] ? picture[i] : picture[i + 2];
		if (picture[i + 1] > side) { green += 1; } else if (side > 16) { other += 1; }
	}
	console.log(`the sheet's second tile: ${green} pixels green, ${other} another colour`);
	if (green < 400 || other * 50 > green) { fail(`the quads do not show the sheet's green second tile: ${green} pixels green, ${other} another colour`); }
}

function frame(): void {
	const area = areas[0];
	if (frames === 0) { deliverResize(area, fbWidth(), fbHeight(), 1.0); }
	const turn = frames % (STEPS + 4);
	if (turn === 1) {
		setShown(true);
		flush();
	}
	if (turn === 3 && run() >= 2) {
		setSheet(true);
		flush();
	}
	if (turn === STEPS) {
		captureNextFrame(area, { drawn: keep, committed: (): void => {}, dropped: (why: string): void => { fail(why); } }, (): void => {});
	}
	if (turn === STEPS + 1) {
		if (shots.length !== run() + 1) { fail(`${nameOf(run())}: no picture was taken`); }
		setShown(false);
		setSheet(false);
		flush();
	}
	if (turn === STEPS + 3) {
		// The first draw makes the buffer that every stream's quads share, so the runs after it are held to its count.
		if (run() === 0) { firstLeft = liveBuffers(); }
		if (run() === 3) {
			compare(shots[0], shots[1], "points");
			compare(shots[2], shots[3], "quads");
			checkSecondTile(shots[2]);
			const left = liveBuffers();
			if (left > firstLeft) { fail(`${left} buffers live after four effects came and went, ${firstLeft} after the first`); }
			console.log("PASS Particles on the GPU: an effect whose simTarget is Gpu draws as on the CPU, as points and as sheet quads, and leaves no buffer behind");
			process.exit(0);
		}
		setRun(run() + 1);
		flush();
	}
	clock.advance(16.0);
	if (!drawArea(area)) { fail("the area did not draw"); return; }
	frames += 1;
}

voidRunConfigured(240, 240, 1, 0, init, frame);
