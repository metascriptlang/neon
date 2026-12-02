import { Accessor, accessor } from "../../../src/core/signal";
import { NeonNode } from "../../../src/render/hostTypes";
import { element } from "../../../src/macros/ui/element";
import { For } from "../../../src/macros/ui/flow";
import { Void } from "../../../src/components/primitives";
import { Scene3D, Camera3D, DirectionalLight, Mesh, Group, Label3D } from "../../../src/components/scene3d";
import { vec3, eulerQuat } from "../../../../void/src/math/math3d";
import { MeshData, addBox, addPlane } from "../../../../void/src/void3d/meshData";

function cube(): MeshData {
	let data = MeshData.empty();
	const made = addBox(data, { base: vec3(0.0, -0.3, 0.0), size: vec3(0.6, 0.6, 0.6), yaw: 0.0, tilt: 0.0,
		color: { red: 1.0, green: 0.5, blue: 0.25, alpha: 1.0 } });
	if (!made.ok) { throw new Error("cube: " + made.error.toString()); }
	return data;
}

function floor(): MeshData {
	let data = MeshData.empty();
	const made = addPlane(data, 10.0, { red: 0.08, green: 0.09, blue: 0.14, alpha: 1.0 });
	if (!made.ok) { throw new Error("floor: " + made.error.toString()); }
	return data;
}

export function OrbitContent(items: Accessor<string[]>, height: Accessor<float32>): NeonNode {
	const box = cube();
	const ground = floor();
	return element(<>
		<Camera3D position={vec3(0.0, 4.0, 9.0)} pitch={0.4} />
		<DirectionalLight name={"sun"} rotation={eulerQuat(1.0, 2.4, 0.0)} castShadow={true} />
		<Mesh name={"floor"} geometry={ground} receiveShadow={true} />
		{For({ each: items, children: (item: string, index: Accessor<number>): NeonNode => element(
			<Group name={item} position={vec3(index() as float32, height(), 0.0)}>
				<Mesh name={item + "-cube"} geometry={box} castShadow={true} />
			</Group>
		) })}
		<Label3D name={"title"} text="Alloium" position={vec3(0.0, 2.6, 0.0)} billboard={true} />
	</>);
}

export function Orbit(items: Accessor<string[]>, height: Accessor<float32>): NeonNode {
	return element(<Void>
		<Scene3D ambient={vec3(0.2, 0.2, 0.3)}>{OrbitContent(items, height)}</Scene3D>
	</Void>);
}
