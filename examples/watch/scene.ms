// A Scene3D that Void draws with Metal in a SwiftUI app: a drag orbits it, and the host's own text and button lie over it.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { useSafeAreaInsets } from "../../src/render/environment";
import { Pressable, Text, View, Void } from "../../src/components/primitives";
import { Camera3D, DirectionalLight, Mesh, OrbitControls, Scene3D } from "../../src/components/scene3d";
import "../../src/platform/native/voidArea";
import { eulerQuat, vec3 } from "../../../void/src/math/math3d";
import { MeshData, Rgba, addBox, addPlane } from "../../../void/src/void3d/meshData";

function box(color: Rgba): MeshData {
	let data = MeshData.empty();
	const made = addBox(data, { base: vec3(0.0, -0.5, 0.0), size: vec3(1.0, 1.0, 1.0), yaw: 0.0, tilt: 0.0, color });
	if (!made.ok) { throw new Error(`box: ${made.error}`); }
	return data;
}

function ground(): MeshData {
	let data = MeshData.empty();
	const made = addPlane(data, 4.0, { red: 0.35, green: 0.4, blue: 0.5, alpha: 1.0 });
	if (!made.ok) { throw new Error(`ground: ${made.error}`); }
	return data;
}

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const [turned, setTurned] = createSignal(0);
	const floor = ground();
	const orange = box({ red: 0.95, green: 0.55, blue: 0.2, alpha: 1.0 });
	const blue = box({ red: 0.2, green: 0.5, blue: 0.95, alpha: 1.0 });
	return element(
		<View style={{ flex: 1, backgroundColor: "#11111b" }}>
			<Void style={{ flex: 1, backgroundColor: "#11111b" }}>
				<Scene3D ambient={vec3(0.25, 0.25, 0.3)}>
					<Camera3D position={vec3(0.0, 3.0, 7.0)} pitch={0.35} />
					<OrbitControls target={vec3(0.0, 0.7, 0.0)} />
					<DirectionalLight rotation={eulerQuat(1.0, 2.6, 0.0)} castShadow={true} />
					<Mesh geometry={floor} receiveShadow={true} />
					<Mesh geometry={orange} position={vec3(-0.9, 1.0, 0.0)} rotation={eulerQuat(0.0, (0.5 + turned() * 0.4) as float32, 0.0)} castShadow={true} receiveShadow={true} />
					<Mesh geometry={blue} position={vec3(0.9, 0.6, 0.4)} castShadow={true} receiveShadow={true} />
				</Scene3D>
			</Void>
			<View style={{ position: "absolute", top: insets().top, left: 12 }}>
				<Text style={{ color: "#ffffff", fontSize: 18 }}>{`turned ${turned()}`}</Text>
				<Pressable accessibilityLabel="Turn" style={{ marginTop: 6, padding: 8, borderRadius: 10, backgroundColor: "#89b4fa" }} onPress={(): void => { setTurned(turned() + 1); }}>
					<Text style={{ color: "#11111b", fontSize: 14 }}>Turn</Text>
				</Pressable>
			</View>
		</View>
	);
}

when (macos) {
	import { nativeWindowOptions, runNativeWindow } from "../../src/platform/macos/ion";
	runNativeWindow(nativeWindowOptions("A 3D scene in a Neon app", 560, 480), App, null);
} else {
	import { runApp } from "../../src/platform/native/host";
	runApp(App);
}
