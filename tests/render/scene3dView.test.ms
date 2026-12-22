import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { HostNode, mockNode, mockHost, render, mockAreaHub } from "../../src/render/host";
import { NeonEvent, neonEvent } from "../../src/render/event";
import { AreaLayer, AreaPointerKind } from "../../src/render/voidAreaHandle";
import { Void } from "../../src/components/primitives";
import {
	Scene3DHandle, Camera3D, Mesh, OrbitControls, OrbitAction, OrbitMouseButtons, Pointer3DEvent,
} from "../../src/components/scene3d";
import { sceneWithView } from "../../src/components/scene3d/scene";
import { NodeId3D } from "../../../void/src/void3d/scene";
import { MeshId, NO_MESH } from "../../../void/src/void3d/draw";
import { MeshData, Rgba, addQuad } from "../../../void/src/void3d/meshData";
import { added, litShape } from "../../../void/src/test/drawHelpers";
import { Vec3, vec3 } from "../../../void/src/math/math3d";

const LEFT: number = 1;
const RIGHT: number = 2;
const MIDDLE: number = 3;
const EDITOR_BUTTONS: OrbitMouseButtons = { left: OrbitAction.None, middle: OrbitAction.Pan, right: OrbitAction.Rotate };

function square(): MeshData {
	let data: MeshData = MeshData.empty();
	const white: Rgba = { red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0 };
	const made = addQuad(data, vec3(-0.5, -0.5, 0.0), vec3(0.5, -0.5, 0.0), vec3(0.5, 0.5, 0.0), vec3(-0.5, 0.5, 0.0), vec3(0.0, 0.0, 1.0), white);
	if (!made.ok) { throw new Error("square: " + made.error.toString()); }
	return data;
}

function squareMesh(handle: Scene3DHandle): MeshId {
	const mesh = added(handle.context, litShape());
	handle.context.meshData[mesh.index] = square();
	return mesh;
}

function event(type: string, button: number, pressed: boolean, x: float32, y: float32): NeonEvent {
	const e = neonEvent(type);
	e.button = button;
	e.pressed = pressed;
	e.x = x;
	e.y = y;
	return e;
}

function hits(layer: AreaLayer, x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent): boolean {
	const hit = layer.hit;
	if (hit === null) { throw new Error("the Scene3D layer has no hit hook"); }
	return (hit as (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent) => boolean)(x, y, kind, e);
}

function dragRight(layer: AreaLayer, button: number): void {
	hits(layer, 100.0, 100.0, AreaPointerKind.Button, event("pointerdown", button, true, 100.0, 100.0));
	hits(layer, 130.0, 100.0, AreaPointerKind.Motion, event("pointermove", button, true, 130.0, 100.0));
	hits(layer, 130.0, 100.0, AreaPointerKind.Button, event("pointerup", button, false, 130.0, 100.0));
}

function click(layer: AreaLayer, button: number): void {
	hits(layer, 100.0, 100.0, AreaPointerKind.Button, event("pointerdown", button, true, 100.0, 100.0));
	hits(layer, 100.0, 100.0, AreaPointerKind.Button, event("pointerup", button, false, 100.0, 100.0));
}

function wheel(layer: AreaLayer): void {
	const e = event("wheel", 0, false, 100.0, 100.0);
	e.deltaY = 1.0;
	hits(layer, 100.0, 100.0, AreaPointerKind.Wheel, e);
}

interface Rig {
	handle: Scene3DHandle;
	app: NodeId3D;
	outside: NodeId3D[];
	layer: AreaLayer;
	log: string[];
	moveApp: (x: float32) => void;
	showOutside: (shown: boolean) => void;
}

function rig(appControls: boolean): Rig {
	const refs: Scene3DHandle[] = [];
	const app: NodeId3D[] = [];
	const outside: NodeId3D[] = [];
	const log: string[] = [];
	const [appX, setAppX] = createSignal<float32>(0.0);
	const [shown, setShown] = createSignal<boolean>(true);
	let mesh = NO_MESH;
	const view = element(<Show when={shown()}>
		<Camera3D position={vec3(0.0, 0.0, 5.0)} ref={(value: NodeId3D): void => { outside.push(value); }} />
		<OrbitControls mouseButtons={EDITOR_BUTTONS} />
	</Show>);
	const children = element(<>
		<Camera3D active={true} position={vec3(appX(), 0.0, 9.0)} ref={(value: NodeId3D): void => { app.push(value); }} />
		<Mesh mesh={mesh} onPress={(e: Pointer3DEvent): void => { log.push("press"); }}
			onPointerMove={(e: Pointer3DEvent): void => { log.push("move"); }}
			onWheel={(e: Pointer3DEvent): void => { log.push("wheel"); }} />
		{appControls ? element(<OrbitControls target={vec3(3.0, 0.0, 0.0)} />) : element(<></>)}
	</>);
	const scene = sceneWithView({ ref: (value: Scene3DHandle): void => { refs.push(value); mesh = squareMesh(value); }, children }, view);
	const root = mockNode("root");
	render(element(<Void>{scene}</Void>), mockHost(), root as unknown as HostNode);
	flush();
	const hub = mockAreaHub(root.children[0]);
	hub.resize({ pixelWidth: 200, pixelHeight: 200, scale: 1.0 });
	return {
		handle: refs[0], app: app[0], outside, layer: hub.layers()[0], log,
		moveApp: (x: float32): void => { setAppX(x); flush(); },
		showOutside: (value: boolean): void => { setShown(value); flush(); },
	};
}

function drawsFrom(r: Rig, node: NodeId3D): boolean {
	const active = r.handle.scene.activeCamera;
	return active !== null && (active as NodeId3D) === node;
}

function at(r: Rig, node: NodeId3D): Vec3 { return r.handle.scene.locals[node.index].position; }

test "the scene draws from the view's camera over the app's active one, also after the app's changes, until the view's unmounts" {
	const r = rig(false);
	assert drawsFrom(r, r.outside[0]), "the view's camera draws";
	r.moveApp(2.0);
	assert drawsFrom(r, r.outside[0]), "a change of the app's camera does not take the view back";
	r.showOutside(false);
	assert drawsFrom(r, r.app), "the app's camera draws once the view's is gone";
	r.showOutside(true);
	assert drawsFrom(r, r.outside[1]), "the view's camera draws again";
}

test "the view's controls take a drag and the wheel that start on a pressable node, and the button they decline presses it" {
	const r = rig(false);
	dragRight(r.layer, RIGHT);
	const turned = at(r, r.outside[0]);
	assert turned.x < -0.1, `the right drag turns the view: ${turned.x}`;
	assert at(r, r.app) == vec3(0.0, 0.0, 9.0), "the app's camera stays";
	wheel(r.layer);
	assert Math.abs(at(r, r.outside[0]).length() - 4.75) < 0.01, `the wheel dollies the view: ${at(r, r.outside[0]).length()}`;
	assert r.log.length === 0, "the node heard " + r.log.join("|");
	click(r.layer, LEFT);
	assert r.log.join("|") === "press", "the left press reaches the node: " + r.log.join("|");
}

test "the middle button pans where mouseButtons says so" {
	const r = rig(false);
	dragRight(r.layer, MIDDLE);
	const panned = at(r, r.outside[0]);
	assert panned.x < -0.1 && Math.abs(panned.z - 5.0) < 0.01, `a pan keeps the depth: ${panned.x},${panned.z}`;
}

function untouched(r: Rig): boolean {
	const pose = r.handle.scene.locals[r.outside[0].index];
	return (pose.position - vec3(0.0, 0.0, 5.0)).length() < 0.001 && Math.abs(pose.rotation.y) < 0.001;
}

function poseText(r: Rig): string {
	const pose = r.handle.scene.locals[r.outside[0].index];
	return `${pose.position.x},${pose.position.y},${pose.position.z} turned ${pose.rotation.y}`;
}

test "the app's own controls keep driving the app's camera, never the view's" {
	const r = rig(true);
	assert untouched(r), `mounting the app's controls does not aim the view's camera: ${poseText(r)}`;
	hits(r.layer, 5.0, 5.0, AreaPointerKind.Button, event("pointerdown", LEFT, true, 5.0, 5.0));
	hits(r.layer, 45.0, 5.0, AreaPointerKind.Motion, event("pointermove", LEFT, true, 45.0, 5.0));
	hits(r.layer, 45.0, 5.0, AreaPointerKind.Button, event("pointerup", LEFT, false, 45.0, 5.0));
	assert at(r, r.app).x < -0.1, `the app's camera turns: ${at(r, r.app).x}`;
	assert untouched(r), `the view's camera stays: ${poseText(r)}`;
}
