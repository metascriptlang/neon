import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { HostNode, MockNode, mockNode, mockHost, render, mockAreaHub } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Camera3D, Group } from "../../src/components/scene3d";
import { NodeId3D, setLocal, worldOf } from "../../../void/src/void3d/scene";
import { endPrepared } from "../../../void/src/void3d/forwardRenderer";
import { Vec3, Quat, vec3, identityQuat } from "../../../void/src/math/math3d";

when (voidDummy) {
	import { doorSetup, doorShutdown } from "../../../void/src/gpu/doorGpu.ms";


	test "a 3D scene nobody asked to redraw keeps its frame, and is prepared again once its area is asked, resized or changed" {
		doorSetup(null, null, 2, 0, 1);
		const root: MockNode = mockNode("root");
		const [at, setAt] = createSignal<Vec3>(vec3(0.0, 0.0, 0.0));
		const handles: Scene3DHandle[] = [];
		const nodes: NodeId3D[] = [];
		const dispose = render(element(<Void>
			<Scene3D ref={(h: Scene3DHandle): void => { handles.push(h); }}>
				<Camera3D active={true} position={vec3(0.0, 0.0, 5.0)} />
				<Group position={at()} />
				<Group ref={(node: NodeId3D): void => { nodes.push(node); }} />
			</Scene3D>
		</Void>), mockHost(), root as unknown as HostNode);
		const hub = mockAreaHub(root.children[0]);
		const paint = (width: int32): void => {
			hub.prepareLayers(hub.layers().slice(0), width, 64);
			endPrepared(handles[0].renderer);
		};
		const scene = handles[0].scene;
		const one: Vec3 = vec3(1.0, 1.0, 1.0);
		const turn: Quat = identityQuat();
		// A write that asks for no frame shows which paints prepared the scene: only those place the node in the world.
		const mark = (x: float32): void => { setLocal(scene, nodes[0], { position: vec3(x, 0.0, 0.0), rotation: turn, scale: one }); };
		const placed = (): float32 => {
			const world = worldOf(scene, nodes[0]);
			return world.ok ? world.value.m41 : -1.0;
		};
		paint(64);
		mark(1.0);
		for (let i = 0; i < 10; i++) { paint(64); }
		assert placed() === 0.0, `ten paints beside a still scene prepared it: ${placed()}`;
		handles[0].invalidate();
		paint(64);
		assert placed() === 1.0, `an asked frame prepares it: ${placed()}`;
		mark(2.0);
		paint(80);
		assert placed() === 2.0, `a new size prepares it: ${placed()}`;
		mark(3.0);
		setAt(vec3(0.0, 1.0, 0.0));
		flush();
		paint(80);
		assert placed() === 3.0, `a changed prop prepares it: ${placed()}`;
		dispose();
		doorShutdown();
	}
}
