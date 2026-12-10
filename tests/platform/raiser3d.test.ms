import { DirShadowMap, ShadowSamplingKind } from "../../../void/src/void3d/dirShadowMap";
import { render, mockHost, mockNode, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View, Void } from "../../src/components/primitives";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { Scene3D, Scene3DHandle } from "../../src/components/scene3d";
import {
	GuestProgram, GuestSlot, openGuest, loadGuest, callGuest, hostString, hostValue, boxFloat,
} from "../../src/platform/raiser/native";
import { guestScenes } from "../../src/platform/raiser/scene3dHost";
import { GraphContent, TABLE_FOV_Y, shadowDescription } from "./raiser/scene3dViews";
import { Material } from "../../../void/src/void3d/material";
import { ShadowCasting } from "../../../void/src/void3d/materialDescription";
import { NO_TEXTURE } from "../../../void/src/void3d/texture";
import { MATERIAL_COLOR } from "../../../void/src/void3d/gpu3d";
import { ProjectionKind } from "../../../void/src/void3d/camera";
import { vec3 } from "../../../void/src/math/math3d";
import {
	AreaWindow, WindowArea, windowHost, windowNode, deliverResize, deliverPointer, deliverFocus,
} from "../../src/platform/void/windowHost";
import { AreaPointerKind, AreaPointerEvent, AreaKeyMod } from "../../src/render/voidAreaHandle";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { Scene3D as VoidScene3D } from "../../../void/src/void3d/scene";

const errors: string[] = [];
let shared: GuestProgram | null = null;

function program(): GuestProgram {
	if (shared !== null) { return shared as GuestProgram; }
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/scene3d.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	shared = p;
	return p;
}

function setItems(p: GuestProgram, list: string): void {
	const got = callGuest(p, "setItems", [hostString(list)]);
	if (!got.ok) { throw new Error(`setItems: ${got.error}`); }
	flush();
}

function setHeight(p: GuestProgram, y: number): void {
	const got = callGuest(p, "setHeight", [hostValue(boxFloat(y))]);
	if (!got.ok) { throw new Error(`setHeight: ${got.error}`); }
	flush();
}

function describe(scene: VoidScene3D, row: int32): string {
	let out = "";
	for (const child of scene.nodes[row].children) {
		const n = scene.nodes[child];
		const at = scene.locals[child].position;
		out = out + `${n.kind as int32}:${n.name}@${at.x.toFixed(1)},${at.y.toFixed(1)},${at.z.toFixed(1)}`;
		if (n.children.length > 0) { out = out + "[" + describe(scene, child) + "]"; }
		out = out + " ";
	}
	return out;
}

function described(handle: Scene3DHandle): string {
	return describe(handle.scene, handle.scene.root);
}

function only(): Scene3DHandle {
	const scenes = guestScenes();
	if (scenes.length !== 1) { throw new Error(`${scenes.length} guest scenes are mounted, not one`); }
	return scenes[0];
}

function compiled(list: string[], y: float32): string {
	const [items, setItems] = createSignal<string[]>(list);
	const [height, setHeight] = createSignal<float32>(y);
	const refs: Scene3DHandle[] = [];
	const dispose = render(element(<Void>
		<Scene3D ambient={vec3(0.2, 0.2, 0.3)} ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
			{GraphContent(items, height)}
		</Scene3D>
	</Void>), mockHost(), mockNode("root") as unknown as HostNode);
	const out = described(refs[0]);
	dispose();
	return out;
}

function bridged(p: GuestProgram): () => void {
	return render(element(<View>
		<GuestSlot program={p} view="orbit" args={[]} />
	</View>), mockHost(), mockNode("root") as unknown as HostNode);
}

test "a guest Scene3D mounts the scene graph its compiled twin mounts" {
	const p = program();
	setItems(p, "a,b");
	setHeight(p, 1.0);
	const dispose = bridged(p);
	flush();
	assert errors.length === 0, errors.join("\n");
	const want = compiled(["a", "b"], 1.0);
	assert described(only()) === want, `bridged ${described(only())} compiled ${want}`;
	const cameras = only().scene.cameras;
	assert cameras.length === 1, `${cameras.length} cameras`;
	const projection = cameras[0].camera.projection;
	assert projection.kind == ProjectionKind.Perspective && projection.fovY === TABLE_FOV_Y, "the guest camera keeps its 31-degree projection";
	const sun = only().renderer.core.shadow;
	assert sun !== null && (sun as DirShadowMap).samplingKind == ShadowSamplingKind.Pcf5 && (sun as DirShadowMap).pcfScale === 1.0,
		"the guest sun keeps its five-tap filter";
	dispose();
}

test "a guest signal moves its 3D node, and a For change adds and drops nodes in order" {
	const p = program();
	setItems(p, "a,b");
	setHeight(p, 1.0);
	const dispose = bridged(p);
	flush();
	setHeight(p, 2.5);
	assert described(only()) === compiled(["a", "b"], 2.5), described(only());
	setItems(p, "a,b,c");
	assert described(only()) === compiled(["a", "b", "c"], 2.5), described(only());
	setItems(p, "a,c");
	assert described(only()) === compiled(["a", "c"], 2.5), described(only());
	setItems(p, "c,a");
	assert described(only()) === compiled(["c", "a"], 2.5), described(only());
	setItems(p, "");
	assert described(only()) === compiled([], 2.5), described(only());
	assert errors.length === 0, errors.join("\n");
	dispose();
}

test "closing the guest's slot closes its scene" {
	const p = program();
	setItems(p, "a");
	const dispose = bridged(p);
	flush();
	assert guestScenes().length === 1, "one scene while the slot is open";
	dispose();
	flush();
	assert guestScenes().length === 0, `${guestScenes().length} scenes left after the slot closed`;
	assert errors.length === 0, errors.join("\n");
}

function testWindow(areas: WindowArea[]): AreaWindow {
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font did not load from ../void/assets/font.ttf"); }
	return {
		name: "guest in a Void window",
		font: font.value,
		family: null,
		pixelWidth: (): int32 => 640 as int32,
		pixelHeight: (): int32 => 360 as int32,
		requestFrame: (): void => {},
		dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		setCursor: null,
		opened: (area: WindowArea): void => { areas.push(area); },
		released: (area: WindowArea): void => {},
	};
}

test "a guest's Void inside a Void window, as in an editor's HostPlace, opens a sub-area and mounts its scene" {
	const p = program();
	setItems(p, "a,b");
	setHeight(p, 1.0);
	const areas: WindowArea[] = [];
	const dispose = render(element(<Void>
		<View style={{ width: 400, height: 300 }}><GuestSlot program={p} view="orbit" args={[]} /></View>
	</Void>), windowHost(testWindow(areas)), windowNode("window"));
	deliverResize(areas[0], 640 as int32, 360 as int32, 1.0);
	areas[0].vh.layout(areas[0].logicalWidth(), areas[0].logicalHeight());
	flush();
	assert errors.length === 0, errors.join("\n");
	assert areas.length === 1, "the guest's Void opened no window area of its own";
	assert described(only()) === compiled(["a", "b"], 1.0), described(only());
	dispose();
}

function areaLog(p: GuestProgram): string {
	const got = callGuest(p, "takeAreaLog", []);
	if (!got.ok) { throw new Error(`takeAreaLog: ${got.error}`); }
	return got.value.text();
}

const NO_MODS = 0 as BitSet<AreaKeyMod>;

function pointerAt(kind: AreaPointerKind, x: float64, y: float64, pressed: boolean): AreaPointerEvent {
	return { kind, pixelX: x, pixelY: y, button: 0, pressed, dx: 0.0, dy: 0.0, deltaMode: 0, mods: NO_MODS };
}

test "a guest's Void area hears its scale and size, pointer motion, release and leave, and focus from the window" {
	const p = program();
	const areas: WindowArea[] = [];
	const dispose = render(element(<Void>
		<View style={{ width: 400, height: 300 }}><GuestSlot program={p} view="areaProbe" args={[]} /></View>
	</Void>), windowHost(testWindow(areas)), windowNode("window"));
	deliverResize(areas[0], 800 as int32, 600 as int32, 2.0);
	areas[0].vh.layout(areas[0].logicalWidth(), areas[0].logicalHeight());
	flush();
	assert errors.length === 0, errors.join("\n");
	const sized = areaLog(p);
	assert sized.includes("resize 600x400@2"), sized;
	deliverPointer(areas[0], pointerAt(AreaPointerKind.Motion, 100.0, 80.0, false));
	deliverPointer(areas[0], pointerAt(AreaPointerKind.Button, 100.0, 80.0, true));
	deliverPointer(areas[0], pointerAt(AreaPointerKind.Button, 120.0, 90.0, false));
	deliverPointer(areas[0], pointerAt(AreaPointerKind.Leave, 0.0, 0.0, false));
	deliverFocus(areas[0], false);
	flush();
	const heard = areaLog(p);
	for (const want of ["motion 100,80", "press 100,80", "release 120,90", "leave", "focus false"]) {
		assert heard.includes(want), `${want} missing from ${heard}`;
	}
	assert errors.length === 0, errors.join("\n");
	dispose();
}

test "a guest's Void with no pointer listener leaves the window's area without one, so agent input is not refused for it" {
	const p = program();
	const areas: WindowArea[] = [];
	const dispose = render(element(<Void>
		<View style={{ width: 400, height: 300 }}><GuestSlot program={p} view="areaQuiet" args={[]} /></View>
	</Void>), windowHost(testWindow(areas)), windowNode("window"));
	deliverResize(areas[0], 800 as int32, 600 as int32, 2.0);
	areas[0].vh.layout(areas[0].logicalWidth(), areas[0].logicalHeight());
	flush();
	assert areas[0].hub.pointerListeners() === 0, `${areas[0].hub.pointerListeners()} pointer listeners`;
	assert areas[0].hub.textListeners() === 0, `${areas[0].hub.textListeners()} text listeners`;
	dispose();
}

function meshNamed(handle: Scene3DHandle, name: string): int32 {
	for (let i = 0; i < handle.scene.nodes.length; i++) {
		if (handle.scene.nodes[i].name === name) { return i as int32; }
	}
	throw new Error(`no node named ${name} in the guest scene`);
}

test "a guest mesh's described material is the material the description makes, and a uniform change rewrites it in place" {
	const p = program();
	const dispose = render(element(<View>
		<GuestSlot program={p} view="shadowCard" args={[]} />
	</View>), mockHost(), mockNode("root") as unknown as HostNode);
	flush();
	assert errors.length === 0, errors.join("\n");
	const handle = only();
	const context = handle.context;
	const row = meshNamed(handle, "shadow");
	const first = handle.scene.meshes[handle.scene.nodes[row].payload].material;
	const made = context.materials[first.index];
	const want = Material.described(shadowDescription(1.0), NO_TEXTURE, made.uniforms);
	assert made.program == want.program, "the program key the description names, receiving no shadows";
	assert made.castShadows == ShadowCasting.Only && made.shadowCulling == want.shadowCulling, "shadow casting only, with no culling";
	assert context.uniforms.values[made.uniforms.offset + MATERIAL_COLOR] === 1.0;
	const set = callGuest(p, "setShadowRed", [hostValue(boxFloat(0.25))]);
	if (!set.ok) { throw new Error(`setShadowRed: ${set.error}`); }
	flush();
	const after = handle.scene.meshes[handle.scene.nodes[row].payload].material;
	assert after === first, "a uniform change keeps the material";
	assert context.uniforms.values[context.materials[after.index].uniforms.offset + MATERIAL_COLOR] === 0.25, "and rewrites its block in place";
	assert errors.length === 0, errors.join("\n");
	dispose();
}
