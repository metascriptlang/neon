// A glTF whose emissive, normal-mapped and PBR materials are all edited unlit mounts on the GPU: the edit leaves the
// base colour only, as KHR_materials_unlit loads, so addGltfAssets has no map the unlit program refuses.
//   msc run tests/device/gltfUnlitEdit.ms   (from the Neon checkout, beside ../void)

import { accessor } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Gltf, GltfMaterialEdit, useGltf, editGltf } from "../../src/components/scene3d";
import { NeonNode, Host } from "../../src/render/hostTypes";
import { gfxSetup } from "../../../void/src/host/gpu";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";

@include("../../../void/src/host/bridge.h");
extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

const EMISSIVE = "tests/render/fixtures/emissive.glb";

let handle: Scene3DHandle | null = null;
let cleanup: (() => void) | null = null;
let frames: int32 = 0;

function fail(message: string): void {
	console.log("FAIL gltfUnlitEdit device:", message);
	process.exit(1);
}

function Board(): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const model = useGltf(EMISSIVE, { pbr: true });
		const edits: GltfMaterialEdit[] = [];
		for (let i = 0; i < model.materials.length; i++) { edits.push({ index: i as int32, unlit: true }); }
		Gltf({ data: accessor(() => editGltf(model, edits)) })(host, parent, before);
	};
}

function init(): void {
	gfxSetup();
	try {
		cleanup = render(element(<Void><Scene3D ref={(value: Scene3DHandle): void => { handle = value; }}>
			{Board()}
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
		console.log("PASS gltfUnlitEdit device: every material of a PBR glTF with emissive and normal maps, edited unlit, mounts");
		process.exit(0);
	}
}

voidRun(320, 240, init, frame);
