// A Clip turns a glTF material green by its KHR_animation_pointer track, and the file's red returns when it stops.
//   msc run tests/device/scene3dClipPointer.ms

import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { HostNode, MockNode, mockNode, mockHost, render, mockAreaHub } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3D, Light, Camera3D, Gltf, Clip, ClipHandle } from "../../src/components/scene3d";
import { LightKind } from "../../../void/src/void3d/scene";
import { GltfData, GltfMaterialImport, describe, loadGltfDetailed } from "../../../void/src/void3d/gltf";
import { usePhysicalMaterials } from "../../../void/src/void3d/physicalMaterial";
import { QUAD_ATTRIBUTES, quadParts } from "../../../void/src/test/gltfPartsHelpers";
import { vec3, quatBetween } from "../../../void/src/math/math3d";
import { gfxSetup } from "../../../void/src/host/gpu";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";
import { voidCaptureGrab, voidCapturePixel, voidCaptureExit } from "../../../void/tests/capture/capture.h";

@include("../../../void/src/host/bridge.h");
extern function voidRunConfigured(
	w: int32, h: int32, sampleCount: int32, highDpi: int32,
	init: () => void, frame: () => void,
): void;

const SIZE: int32 = 200;
const MARGIN: int64 = 40;

let root: MockNode = mockNode("root");
let turn: ClipHandle | null = null;
let cleanup: (() => void) | null = null;
let frames: int32 = 0;

function fail(message: string): void {
	console.log("FAIL scene3dClipPointer device:", message);
	voidCaptureExit(1);
}

function redSign(): GltfData {
	const parts = quadParts();
	const times = parts.floats([0.0, 1.0], 1);
	const colors = parts.floats([1.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0], 4);
	usePhysicalMaterials();
	const loaded = loadGltfDetailed(parts.document(`"extensionsRequired":["KHR_animation_pointer"],`
		+ `"materials":[{"pbrMetallicRoughness":{"baseColorFactor":[1,0,0,1],"metallicFactor":0}}],`
		+ `"meshes":[{"primitives":[{${QUAD_ATTRIBUTES},"material":0}]}],"nodes":[{"mesh":0}],"scenes":[{"nodes":[0]}],`
		+ `"animations":[{"name":"Turn","samplers":[{"input":${times},"output":${colors}}],"channels":[{"sampler":0,"target":{"path":"pointer",`
		+ `"extensions":{"KHR_animation_pointer":{"pointer":"/materials/0/pbrMetallicRoughness/baseColorFactor"}}}}]}]`),
		parts.bytes, "sign.gltf", GltfMaterialImport.Pbr);
	if (!loaded.ok) { throw new Error("sign: " + loaded.error.describe()); }
	return loaded.value;
}

function init(): void {
	gfxSetup();
	const data = redSign();
	cleanup = render(element(<Void><Scene3D ambient={vec3(0.4, 0.4, 0.4)}>
		<Camera3D active={true} position={vec3(0.5, 0.5, 2.0)} />
		<Light kind={LightKind.Directional} rotation={quatBetween(vec3(0.0, 0.0, 1.0), vec3(0.0, 0.0, -1.0))} />
		<Gltf data={data}><Clip name={"Turn"} time={1.0} loop={false} ref={(clip: ClipHandle): void => { turn = clip; }} /></Gltf>
	</Scene3D></Void>), mockHost(), root as unknown as HostNode);
}

function middle(): [int64, int64] {
	const pixel = voidCapturePixel(0, SIZE / 2, SIZE / 2);
	return [(pixel >> 24) & 255, (pixel >> 16) & 255];
}

function frame(): void {
	const layer = mockAreaHub(root.children[0]).layers()[0];
	layer.prepare(SIZE, SIZE);
	beginScreenPass({ x: 0.0, y: 0.0, z: 0.2, w: 1.0 });
	layer.draw();
	endPass(); commit();
	if (voidCaptureGrab(0) === 0) { fail(`readback of frame ${frames}`); }
	const [red, green] = middle();
	if (frames === 1) {
		if (green < red + MARGIN) { fail(`at the clip's end the sign is ${red},${green}, not green`); }
		(turn as ClipHandle).stop();
		flush();
	}
	if (frames === 3) {
		if (red < green + MARGIN) { fail(`with the clip stopped the sign is ${red},${green}, not the file's red`); }
		const dispose = cleanup;
		if (dispose !== null) { dispose(); }
		console.log("PASS scene3dClipPointer device: a Clip turns a glTF material green, and the file's red returns when it stops");
		voidCaptureExit(0);
	}
	frames += 1;
}

voidRunConfigured(SIZE, SIZE, 1, 0, init, frame);
