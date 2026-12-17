// glTFs whose emissive, normal-mapped, occlusion-uv-B and PBR materials are all edited unlit mount on the GPU: the edit
// leaves the base colour only and its meshes the matching layout, as KHR_materials_unlit loads, so addGltfAssets refuses
// neither a map nor a vertex layout.
//   msc run tests/device/gltfUnlitEdit.ms   (from the Neon checkout, beside ../void)

import { accessor } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Gltf, GltfMaterialEdit, useGltf, editGltf } from "../../src/components/scene3d";
import { NeonNode, Host } from "../../src/render/hostTypes";
import { env } from "std/process";
import { gfxSetup } from "../../../void/src/host/gpu";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";

@include("../../../void/src/host/bridge.h");
extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

// UNLIT_EDIT_EXTRA names one more .glb to mount the same way, an app's own model.
const MODELS = ["tests/render/fixtures/emissive.glb", "tests/render/fixtures/mappedTile.glb"];
const EXTRA = env.get("UNLIT_EDIT_EXTRA");

let handle: Scene3DHandle | null = null;
let cleanup: (() => void) | null = null;
let frames: int32 = 0;

function fail(message: string): void {
	console.log("FAIL gltfUnlitEdit device:", message);
	process.exit(1);
}

function Board(path: string): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const model = useGltf(path, { pbr: true });
		const edits: GltfMaterialEdit[] = [];
		for (let i = 0; i < model.materials.length; i++) { edits.push({ index: i as int32, unlit: true }); }
		Gltf({ data: accessor(() => editGltf(model, edits)) })(host, parent, before);
	};
}

function init(): void {
	gfxSetup();
	try {
		cleanup = render(element(<Void><Scene3D ref={(value: Scene3DHandle): void => { handle = value; }}>
			{Board(MODELS[0])}
			{Board(MODELS[1])}
			{EXTRA !== null && EXTRA !== "" ? Board(EXTRA as string) : null}
		</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	} catch (error) {
		fail(`mounting the unlit board threw: ${error.message}`);
	}
}

function frame(): void {
	if (frames === 0 && handle === null) { fail("the Scene3D handed out no handle"); return; }
	beginScreenPass({ x: 0.02, y: 0.04, z: 0.1, w: 1.0 });
	endPass(); commit();
	frames += 1;
	if (frames === 2) {
		const dispose = cleanup;
		if (dispose !== null) { dispose(); }
		const extra = EXTRA !== null && EXTRA !== "" ? " (+ " + (EXTRA as string) + ")" : "";
		console.log("PASS gltfUnlitEdit device" + extra + ": every material of the PBR glTFs with emissive, normal, occlusion-uv-B and MASK, edited unlit, mounts");
		process.exit(0);
	}
}

voidRun(320, 240, init, frame);
