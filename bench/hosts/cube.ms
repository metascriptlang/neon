// One spinning cube that Void draws, above a list that driver.m scrolls: what a <Void> costs a host's main thread
// (APP=cube bash bench/hosts/run.sh build, then run). driver.m's "idle" is the cube alone, "scroll" is both.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { For } from "../../src/macros/ui/flow";
import { NeonNode } from "../../src/render/node";
import { ScrollView, Text, View, Void } from "../../src/components/primitives";
import { Camera3D, DirectionalLight, Mesh, Scene3D, useFrame } from "../../src/components/scene3d";
import { runApp } from "../../src/platform/native/host";
import "../../src/platform/native/voidArea";
import { eulerQuat, vec3 } from "../../../void/src/math/math3d";
import { MeshData, addBox } from "../../../void/src/void3d/meshData";

when (ios) { @compile("./driver.m", "-fobjc-arc"); }

function box(): MeshData {
	let data = MeshData.empty();
	const made = addBox(data, { base: vec3(0.0, -0.5, 0.0), size: vec3(1.0, 1.0, 1.0), yaw: 0.0, tilt: 0.0, color: { red: 0.95, green: 0.55, blue: 0.2, alpha: 1.0 } });
	if (!made.ok) { throw new Error(`box: ${made.error}`); }
	return data;
}

function Cube(): NeonNode {
	const [angle, setAngle] = createSignal<float32>(0.0);
	const cube = box();
	useFrame((dt: number): void => { setAngle(angle() + (dt as float32)); });
	return element(
		<Scene3D ambient={vec3(0.25, 0.25, 0.3)}>
			<Camera3D position={vec3(0.0, 0.0, 3.0)} />
			<DirectionalLight rotation={eulerQuat(1.0, 2.6, 0.0)} />
			<Mesh geometry={cube} rotation={eulerQuat(0.4, angle(), 0.0)} />
		</Scene3D>
	);
}

function App(): NeonNode {
	const rows: number[] = [];
	for (let i = 0; i < 100; i++) { rows.push(i); }
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000" }}>
			<View style={{ height: 300 }}><Void style={{ flex: 1, backgroundColor: "#11111b" }}><Cube /></Void></View>
			<ScrollView style={{ flex: 1 }}>
				<For each={rows}>{(i: number): NeonNode => element(
					<View style={{ marginBottom: 6, padding: 10, borderRadius: 14, backgroundColor: "#212633" }}>
						<Text style={{ fontSize: 15, color: "#ffffff" }}>Row {String(i + 1)}</Text>
						<Text style={{ fontSize: 13, color: "#a8b2c7" }}>beside a cube that spins</Text>
					</View>
				)}</For>
			</ScrollView>
		</View>
	);
}

runApp(App);
