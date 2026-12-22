import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { render, mockHost, mockNode, HostNode } from "../../src/render/host";
import { View } from "../../src/components/primitives";
import { Scene3DHandle } from "../../src/components/scene3d";
import { GuestProgram, GuestSlot, openGuest, loadGuest } from "../../src/platform/raiser/native";
import { guestScenes } from "../../src/platform/raiser/scene3dHost";
import { GLOW_WEIGHT } from "../platform/raiser/scene3dViews";
import { gfxSetup } from "../../../void/src/host/gpu";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";
import { takeArrivedImages } from "../../../void/src/void3d/draw";
import { settleLoads } from "../../../void/src/loader/load";
import { FilterMode, Wrap } from "../../../void/src/gpu/state";

@include("../../../void/src/host/bridge.h");
extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

const errors: string[] = [];
let cleanup: (() => void) | null = null;
let frames: int32 = 0;
let arrivalFrames = 0;

function fail(message: string): void {
	console.log("FAIL raiserTable device:", message);
	process.exit(1);
}

function init(): void {
	gfxSetup();
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { fail(opened.error); return; }
	const p: GuestProgram = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/scene3d.ms");
	if (!loaded.ok) { fail(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); return; }
	cleanup = render(element(<View><GuestSlot program={p} view="table" args={[]} /></View>),
		mockHost(), mockNode("root") as unknown as HostNode);
	flush();
}

function clear(): void {
	beginScreenPass({ x: 0.02, y: 0.04, z: 0.1, w: 1.0 });
	endPass(); commit();
}

function frame(): void {
	if (frames === 0) {
		if (errors.length > 0) { fail(errors.join(" | ")); return; }
		const scenes = guestScenes();
		if (scenes.length !== 1) { fail(`${scenes.length} guest scenes are mounted, not one`); return; }
		const handle: Scene3DHandle = scenes[0];
		const _waiting = settleLoads();
		takeArrivedImages(handle.context);
		if (errors.length === 0 && (handle.context.awaitedImages.length > 0 || !handle.scene.nodes.some((node): boolean => node.name === "board"))) {
			arrivalFrames += 1;
			if (arrivalFrames > 300) { fail("the guest card's tile and board did not arrive in 300 frames"); return; }
			clear();
			return;
		}
		let tiles = 0;
		for (const data of handle.context.textureData) {
			if (data.width === 8 && data.height === 8 && data.filter == FilterMode.Nearest && data.wrap == Wrap.Repeat) { tiles += 1; }
		}
		if (tiles !== 1) { fail(`the guest card uploaded ${tiles} 8x8 tiles with the Nearest filter and Repeat wrap its useTexture named, not one`); return; }
		let named = "";
		for (const child of handle.scene.nodes[handle.scene.root].children) { named = named + handle.scene.nodes[child].name + " "; }
		if (named.indexOf("card") < 0 || named.indexOf("board") < 0 || named.indexOf("glow") < 0) { fail(`the guest scene holds [${named}]`); return; }
		const scene = handle.scene;
		let glow = -1;
		for (let i = 0; i < scene.nodes.length; i += 1) {
			if (scene.nodes[i].name === "glow") { glow = i; }
		}
		const material = scene.meshes[scene.nodes[glow].payload].material;
		const block = handle.context.materials[material.index].appBlock;
		const weight = handle.context.uniforms.values[block.offset + 3];
		if (weight !== GLOW_WEIGHT) { fail(`the guest's appMaterial block reads ${weight} where the guest wrote ${GLOW_WEIGHT}`); return; }
	}
	clear();
	frames += 1;
	if (frames === 3) {
		const dispose = cleanup;
		if (dispose !== null) { dispose(); }
		if (guestScenes().length !== 0) { fail("closing the slot left its scene mounted"); return; }
		console.log("PASS raiserTable device: a guest's textured card uploads its tile on the GPU with the sampling its useTexture named, its appMaterial glow links with the block the guest wrote, its glTF board mounts, and closing the slot closes the scene");
		process.exit(0);
	}
}

voidRun(320, 240, init, frame);
