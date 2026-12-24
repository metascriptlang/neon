// A Gltf node's morph weights through the Scene3D layer of a Void area, on the GPU.
//   msc build tests/device/gltfMorph.ms --output=out/gltfMorph && out/gltfMorph   (from the Neon checkout, beside ../void)

import { element } from "../../src/macros/ui/element";
import { Host, HostNode, NeonNode } from "../../src/render/hostTypes";
import { useContext } from "../../src/render/context";
import { mockNode, mockHost, render } from "../../src/render/host";
import { View, Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Center, Gltf, GltfGraph, GltfMorph } from "../../src/components/scene3d";
import { Centered } from "../../src/components/scene3d/center";
import { SceneState, sceneScope, runBeforeRefresh } from "../../src/components/scene3d/core";
import { GltfData, loadGltf } from "../../../void/src/void3d/gltf";
import { DrawItem, localBounds } from "../../../void/src/void3d/draw";
import { refreshChecked } from "../../../void/src/void3d/scene";
import { gfxSetup } from "../../../void/src/host/gpu";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";

@include("../../../void/src/host/bridge.h");
extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

function bitsOf(value: float32): uint32 {
	if (value == 0.0) { return 0; }
	if (value == 1.0) { return 0x3f800000; }
	if (value == 2.0) { return 0x40000000; }
	throw new Error(`bitsOf: no bits for ${value}`);
}

function pushFloats(ref bytes: Vec<uint8>, values: Readonly<Span<float32>>): void {
	for (const value of values) {
		const bits: uint32 = bitsOf(value);
		for (let shift = 0; shift < 32; shift += 8) { bytes.push(((bits >> (shift as uint32)) & 255) as uint8); }
	}
}

function view(offset: int32): string {
	return `{"buffer":0,"byteOffset":${offset},"byteLength":36}`;
}

function vec3Accessor(index: int32): string {
	return `{"bufferView":${index},"componentType":5126,"count":3,"type":"VEC3"}`;
}

// A triangle at x 0..1, y 0..1 named "flag"; target 0 moves it +2 in x, target 1 +2 in y. "pole" has no mesh.
function flag(weights: string): GltfData {
	let bytes: Vec<uint8> = [];
	pushFloats(bytes, [0, 0, 0, 1, 0, 0, 0, 1, 0]);
	pushFloats(bytes, [0, 0, 1, 0, 0, 1, 0, 0, 1]);
	pushFloats(bytes, [2, 0, 0, 2, 0, 0, 2, 0, 0]);
	pushFloats(bytes, [0, 2, 0, 0, 2, 0, 0, 2, 0]);
	const json = `{"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0,1]}],`
		+ `"nodes":[{"name":"flag","mesh":0},{"name":"pole"}],`
		+ `"meshes":[{"weights":${weights},"primitives":[{"attributes":{"POSITION":0,"NORMAL":1},"targets":[{"POSITION":2},{"POSITION":3}]}]}],`
		+ `"buffers":[{"byteLength":144}],"bufferViews":[${view(0)},${view(36)},${view(72)},${view(108)}],`
		+ `"accessors":[${vec3Accessor(0)},${vec3Accessor(1)},${vec3Accessor(2)},${vec3Accessor(3)}]}`;
	const loaded = loadGltf(json, bytes);
	if (!loaded.ok) { throw new Error(`flag: ${loaded.error}`); }
	return loaded.value;
}

function messageOf(run: () => void): string {
	try { run(); } catch (error) { return error.message; }
	return "";
}

let handle: Scene3DHandle = null as unknown as Scene3DHandle;
let graph: GltfGraph | null = null;
let cleanup: (() => void) | null = null;
const centered: SceneState[] = [];
const measures: Centered[] = [];
let frames: int32 = 0;

function fail(message: string): void {
	console.log("FAIL gltfMorph device:", message);
	process.exit(1);
}

function bounds(): string {
	let items: Vec<DrawItem> = [];
	const refreshed = refreshChecked(handle.scene, items);
	if (!refreshed.ok) { return `refresh failed: ${refreshed.error}`; }
	const b = items[0].localBounds(handle.context.meshData);
	return `${b.min.x},${b.min.y}..${b.max.x},${b.max.y}`;
}

function CaptureCentered(): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = useContext(sceneScope);
		if (scope !== null) { centered.push(scope.state); }
	};
}

function init(): void {
	gfxSetup();
	const data = flag("[0,0]");
	const moved = flag("[1,0]");
	cleanup = render(element(<View>
		<Void><Scene3D ref={(value: Scene3DHandle): void => { handle = value; }}>
			<Gltf data={data} graph={(g: GltfGraph): void => { graph = g; }} />
		</Scene3D></Void>
		<Void><Scene3D>
			{CaptureCentered()}
			<Center onCentered={(measured: Centered): void => { measures.push(measured); }}><Gltf data={moved} /></Center>
		</Scene3D></Void>
	</View>), mockHost(), mockNode("root") as unknown as HostNode);
}

function checks(): void {
	if (graph === null) { fail("the Gltf handed out no graph"); return; }
	const g = graph as GltfGraph;
	const morph: GltfMorph = g.morph("flag");
	if (morph.targets() !== 2) { fail(`flag has ${morph.targets()} targets, want 2`); return; }
	if (bounds() !== "0,0..1,1") { fail(`base bounds ${bounds()}`); return; }
	morph.setWeights([1, 0]);
	if (bounds() !== "2,0..3,1") { fail(`weights [1, 0] give ${bounds()}`); return; }
	morph.setWeights([0, 1]);
	if (bounds() !== "0,2..1,3") { fail(`weights [0, 1] give ${bounds()}`); return; }
	runBeforeRefresh(centered[0], 320, 240);
	if (measures.length !== 1) { fail(`Center measured ${measures.length} times`); return; }
	const middle = measures[0].center;
	if (middle.x !== 2.5 || middle.y !== 0.5) { fail(`Center measured a mesh its file moved by 2 around ${middle.x},${middle.y}`); return; }
	const pole = messageOf((): void => { g.morph("pole"); });
	if (pole !== `Gltf: morph("pole"): the node's mesh has no morph targets`) { fail(pole); return; }
	const sail = messageOf((): void => { g.morph("sail"); });
	if (sail !== `Gltf: morph("sail"): the graph has no node of that name`) { fail(sail); return; }
	const short = messageOf((): void => { morph.setWeights([1]); });
	if (!short.startsWith(`Gltf: morph("flag").setWeights:`) || !short.endsWith("(1 weights for 2 targets)")) { fail(short); return; }
}

function frame(): void {
	if (frames === 0) { checks(); }
	beginScreenPass({ x: 0.02, y: 0.04, z: 0.1, w: 1.0 });
	endPass(); commit();
	frames += 1;
	if (frames === 2) {
		const dispose = cleanup;
		if (dispose !== null) { dispose(); }
		console.log("PASS gltfMorph device: a Gltf node's morph weights move its mesh, and Center measures it moved; a node without targets, an unknown name and a wrong weight count are refused by name");
		process.exit(0);
	}
}

voidRun(320, 240, init, frame);
