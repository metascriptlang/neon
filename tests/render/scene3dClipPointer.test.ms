import { accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Gltf, Clip, ClipHandle } from "../../src/components/scene3d";
import { useManualFrames, setFrameDriver } from "../../src/animation/frame";
import { GltfData, GltfMaterialImport, describe, loadGltfDetailed } from "../../../void/src/void3d/gltf";
import { NodeFlag, NodeKind, findByName } from "../../../void/src/void3d/scene";
import { usePhysicalMaterials } from "../../../void/src/void3d/physicalMaterial";
import { GltfParts, QUAD_ATTRIBUTES, quadParts } from "../../../void/src/test/gltfPartsHelpers";

when (voidDummy) {
	import { doorSetup } from "../../../void/src/gpu/doorGpu.ms";
	doorSetup(null, null, 2, 0, 1);
}

function clip(name: string, channels: [string, int32, string][]): string {
	const samplers = channels.map((channel) => `{"input":5,"output":${channel[1]},"interpolation":"${channel[2]}"}`);
	const targets = channels.map((channel, at) => `{"sampler":${at},"target":{"path":"pointer","extensions":{"KHR_animation_pointer":{"pointer":"${channel[0]}"}}}}`);
	return `{"name":"${name}","samplers":[${samplers.join(",")}],"channels":[${targets.join(",")}]}`;
}

const POWER = "/extensions/KHR_lights_punctual/lights/0/intensity";
const COLOR = "/materials/0/pbrMetallicRoughness/baseColorFactor";
const SHOWN = "/nodes/0/extensions/KHR_node_visibility/visible";

// A white sign and a lamp of power 4. Over a second Glow takes the lamp to 8, Dim to 0; Fade makes the sign green and hides it at the end.
function sign(): GltfData {
	const parts: GltfParts = quadParts();
	parts.floats([0.0, 1.0], 1);
	const up = parts.floats([4.0, 8.0], 1);
	const down = parts.floats([4.0, 0.0], 1);
	const green = parts.floats([1.0, 1.0, 1.0, 1.0, 0.0, 1.0, 0.0, 1.0], 4);
	const hidden = parts.flags([1, 0]);
	usePhysicalMaterials();
	const loaded = loadGltfDetailed(parts.document(`"extensionsRequired":["KHR_animation_pointer"],"materials":[{}],`
		+ `"meshes":[{"primitives":[{${QUAD_ATTRIBUTES},"material":0}]}],`
		+ `"extensions":{"KHR_lights_punctual":{"lights":[{"type":"point","intensity":4.0}]}},`
		+ `"nodes":[{"name":"sign","mesh":0},{"name":"lamp","extensions":{"KHR_lights_punctual":{"light":0}}}],"scenes":[{"nodes":[0,1]}],`
		+ `"animations":[${clip("Glow", [[POWER, up, "LINEAR"]])},${clip("Dim", [[POWER, down, "LINEAR"]])},${clip("Fade", [[COLOR, green, "LINEAR"], [SHOWN, hidden, "STEP"]])}]`),
		parts.bytes, "sign.gltf", GltfMaterialImport.Pbr);
	if (!loaded.ok) { throw new Error("sign: " + loaded.error.describe()); }
	return loaded.value;
}

function power(handle: Scene3DHandle): string {
	const lamp = handle.scene.nodes.find((node) => node.kind === NodeKind.Light);
	return lamp === null ? "no lamp" : handle.scene.lights[lamp.payload].power.toFixed(2);
}

function signShown(handle: Scene3DHandle): boolean {
	const found = handle.scene.findByName(handle.scene.rootId(), "sign");
	if (!found.ok) { throw new Error("no sign"); }
	return handle.scene.flags[found.value.index].has(NodeFlag.Visible);
}

test "a Clip moves a light by its pointer track, and the file's value returns with the last clip" {
	const frames = useManualFrames();
	let handle: Scene3DHandle = null as unknown as Scene3DHandle;
	const [shown, setShown] = createSignal(true);
	const data = sign();
	const dispose = render(element(<Void><Scene3D ref={(value: Scene3DHandle): void => { handle = value; }}>
		<Gltf data={data}>{Show({ when: accessor(() => shown()), children: element(<Clip name={"Glow"} loop={false} />) })}</Gltf>
	</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	try {
		assert power(handle) === "4.00", "at the start: " + power(handle);
		frames.advance(500);
		assert power(handle) === "6.00", "half way: " + power(handle);
		setShown(false); flush();
		assert power(handle) === "4.00", "the file's own: " + power(handle);
	} finally { dispose(); setFrameDriver(null); }
}

test "Clips blend one pointer by weight, and a clip that has no track for it takes no share" {
	const frames = useManualFrames();
	let handle: Scene3DHandle = null as unknown as Scene3DHandle;
	const clips: ClipHandle[] = [];
	const held = (clip: ClipHandle): void => { clips.push(clip); };
	const data = sign();
	const dispose = render(element(<Void><Scene3D ref={(value: Scene3DHandle): void => { handle = value; }}>
		<Gltf data={data}>
			<Clip name={"Glow"} time={1.0} loop={false} ref={held} />
			<Clip name={"Dim"} time={1.0} loop={false} ref={held} />
			<Clip name={"Fade"} time={0.5} playing={false} ref={held} />
		</Gltf>
	</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	try {
		assert power(handle) === "4.00" && signShown(handle), "8 and 0 at equal weight, Fade aside: " + power(handle);
		clips[1].setWeight(0.0); flush();
		assert power(handle) === "8.00", "Glow alone: " + power(handle);
		clips[0].setWeight(0.5); flush();
		assert power(handle) === "6.00", "half Glow, half the file's: " + power(handle);
	} finally { dispose(); setFrameDriver(null); }
}

test "a Clip hides a node by its pointer track, stop shows it again, and a replaced Gltf is followed" {
	const frames = useManualFrames();
	let handle: Scene3DHandle = null as unknown as Scene3DHandle;
	let fade: ClipHandle = null as unknown as ClipHandle;
	const [data, setData] = createSignal<GltfData>(sign());
	const [time, setTime] = createSignal(1.0);
	const dispose = render(element(<Void><Scene3D ref={(value: Scene3DHandle): void => { handle = value; }}>
		<Gltf data={data()}><Clip name={"Fade"} time={time()} loop={false} ref={(clip: ClipHandle): void => { fade = clip; }} /></Gltf>
	</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	try {
		assert !signShown(handle), "hidden at the end";
		fade.stop(); flush();
		assert signShown(handle), "shown as in the file";
		setTime(0.5); setData(sign()); flush();
		fade.play(); flush();
		assert signShown(handle), "the new graph, half way";
		setTime(1.0); flush();
		assert !signShown(handle), "the new graph, at its end";
	} finally { dispose(); setFrameDriver(null); }
}
