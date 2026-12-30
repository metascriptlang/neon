import { accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Gltf, Clip, ClipHandle } from "../../src/components/scene3d";
import { useManualFrames, setFrameDriver, framePending } from "../../src/animation/frame";
import { GltfAnimation, GltfData, loadGltf } from "../../../void/src/void3d/gltf";
import { GltfCurveMode, GltfWeightCurve, forWeightValues } from "../../../void/src/void3d/gltfCurve";
import { DrawItem, localBounds } from "../../../void/src/void3d/draw";
import { refreshChecked } from "../../../void/src/void3d/scene";

when (voidDummy) {
	import { doorSetup } from "../../../void/src/gpu/doorGpu.ms";
	doorSetup(null, null, 2, 0, 1);
}

const ZERO: uint32 = 0;
const ONE: uint32 = 0x3f800000;
const TWO: uint32 = 0x40000000;

function floats(ref bytes: Vec<uint8>, bits: Readonly<Span<uint32>>): void {
	for (const value of bits) {
		for (let shift = 0; shift < 32; shift += 8) { bytes.push(((value >> (shift as uint32)) & 255) as uint8); }
	}
}

function view(offset: int32): string {
	return `{"buffer":0,"byteOffset":${offset},"byteLength":36}`;
}

function vec3Accessor(index: int32): string {
	return `{"bufferView":${index},"componentType":5126,"count":3,"type":"VEC3"}`;
}

function weightClip(name: string, x: float32, y: float32): GltfAnimation {
	const curve = GltfWeightCurve.forWeightValues(GltfCurveMode.Linear, 2, [0.0, 1.0], [0.0, 0.0, x, y]);
	if (!curve.ok) { throw new Error("fixture curve"); }
	return { name, tracks: [], weightTracks: [{ sourceNode: 0, curve: curve.value }] };
}

// A triangle whose lower corner is at 0,0: target 0 moves it by 2 in x, target 1 by 2 in y. It rests at 0,1.
function flag(): GltfData {
	let bytes: Vec<uint8> = [];
	floats(bytes, [ZERO, ZERO, ZERO, ONE, ZERO, ZERO, ZERO, ONE, ZERO]);
	floats(bytes, [ZERO, ZERO, ONE, ZERO, ZERO, ONE, ZERO, ZERO, ONE]);
	floats(bytes, [TWO, ZERO, ZERO, TWO, ZERO, ZERO, TWO, ZERO, ZERO]);
	floats(bytes, [ZERO, TWO, ZERO, ZERO, TWO, ZERO, ZERO, TWO, ZERO]);
	const json = `{"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"name":"flag","mesh":0}],`
		+ `"meshes":[{"weights":[0,0.5],"primitives":[{"attributes":{"POSITION":0,"NORMAL":1},"targets":[{"POSITION":2},{"POSITION":3}]}]}],`
		+ `"buffers":[{"byteLength":144}],"bufferViews":[${view(0)},${view(36)},${view(72)},${view(108)}],`
		+ `"accessors":[${vec3Accessor(0)},${vec3Accessor(1)},${vec3Accessor(2)},${vec3Accessor(3)}]}`;
	const loaded = loadGltf(json, bytes);
	if (!loaded.ok) { throw new Error(`flag: ${loaded.error}`); }
	let data = loaded.value;
	data.animations = [weightClip("Open", 1.0, 0.0), weightClip("Lift", 0.0, 1.0)];
	return data;
}

function corner(handle: Scene3DHandle): string {
	let items: Vec<DrawItem> = [];
	const refreshed = refreshChecked(handle.scene, items);
	if (!refreshed.ok) { return `refresh failed: ${refreshed.error}`; }
	const low = items[0].localBounds(handle.context.meshData).min;
	return `${low.x.toFixed(2)},${low.y.toFixed(2)}`;
}

test "a Clip plays the morph weights of its animation, and the file's own weights return with the last clip" {
	const frames = useManualFrames();
	let handle: Scene3DHandle = null as unknown as Scene3DHandle;
	const [shown, setShown] = createSignal(true);
	const data = flag();
	const root = mockNode("root");
	const dispose = render(element(<Void><Scene3D ref={(value: Scene3DHandle): void => { handle = value; }}>
		<Gltf data={data}>{Show({ when: accessor(() => shown()), children: element(<Clip name={"Open"} loop={false} />) })}</Gltf>
	</Scene3D></Void>), mockHost(), root as unknown as HostNode);
	try {
		frames.advance(500);
		assert corner(handle) === "1.00,0.00", "half way: " + corner(handle);
		frames.advance(600);
		assert corner(handle) === "2.00,0.00" && !framePending(), "the end, held: " + corner(handle);
		setShown(false); flush();
		assert corner(handle) === "0.00,1.00", "rest: " + corner(handle);
	} finally { dispose(); setFrameDriver(null); }
}

test "Clips blend their morph weights by weight, and a stopped one leaves the rest share" {
	const frames = useManualFrames();
	let handle: Scene3DHandle = null as unknown as Scene3DHandle;
	const clips: ClipHandle[] = [];
	const data = flag();
	const root = mockNode("root");
	const dispose = render(element(<Void><Scene3D ref={(value: Scene3DHandle): void => { handle = value; }}>
		<Gltf data={data}>
			<Clip name={"Open"} time={1.0} loop={false} ref={(clip: ClipHandle): void => { clips.push(clip); }} />
			<Clip name={"Lift"} time={1.0} loop={false} ref={(clip: ClipHandle): void => { clips.push(clip); }} />
		</Gltf>
	</Scene3D></Void>), mockHost(), root as unknown as HostNode);
	try {
		assert corner(handle) === "1.00,1.00", "equal weights: " + corner(handle);
		clips[1].setWeight(0.0); flush();
		assert corner(handle) === "2.00,0.00", "Open alone: " + corner(handle);
		clips[0].setWeight(0.5); flush();
		assert corner(handle) === "1.00,0.50", "half Open, half rest: " + corner(handle);
	} finally { dispose(); setFrameDriver(null); }
}
