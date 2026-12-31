import { DirShadowMap, ShadowSamplingKind } from "../../../void/src/void3d/dirShadowMap";
import { render, mockHost, mockNode, mockAreaHub, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View, Void } from "../../src/components/primitives";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { Scene3D, Scene3DHandle, Camera3D, OrbitControls, OrbitAction } from "../../src/components/scene3d";
import { Show } from "../../src/macros/ui/flow";
import { NeonEvent, neonEvent } from "../../src/render/event";
import {
	GuestProgram, GuestSlot, openGuest, loadGuest, saveGuest, loadSavedGuest, closeGuest, callGuest, hostString, hostValue, boxFloat,
} from "../../src/platform/raiser/native";
import { guestScenes } from "../../src/platform/raiser/scene3dHost";
import { GraphContent, TABLE_FOV_Y } from "./raiser/scene3dViews";
import { ProjectionKind } from "../../../void/src/void3d/camera";
import { vec3 } from "../../../void/src/math/math3d";
import {
	AreaWindow, WindowArea, windowHost, windowNode, deliverResize, deliverPointer, deliverRawPointer, deliverFocus,
} from "../../src/platform/void/windowHost";
import { AreaLayer, AreaPointerDevice, AreaPointerKind, AreaPointerEvent, AreaKeyMod } from "../../src/render/voidAreaHandle";
import { FontId, addFont, fontFace } from "../../../void/src/void2d/font";
import { labelTexts } from "../../../void/src/void2d/labelText";
import { LoadState } from "../../../void/src/loader/load";
import { RemoteFile, readRemoteFilesWith } from "../../../void/src/loader/file";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { sleepAsync } from "std/core/promise";
import { NodeId3D, Scene3D as VoidScene3D } from "../../../void/src/void3d/scene";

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

test "a guest Scene3D's renderScale reaches the host, which refuses one outside (0, 1] by name" {
	const p = program();
	const before = errors.length;
	let thrown = "";
	let dispose: (() => void) | null = null;
	try {
		dispose = render(element(<View>
			<GuestSlot program={p} view="scaledScene" args={[]} />
		</View>), mockHost(), mockNode("root") as unknown as HostNode);
		flush();
	} catch (e) { thrown = String(e); }
	const seen = thrown + errors.slice(before).join("\n");
	errors.splice(before, errors.length - before);
	if (dispose !== null) { (dispose as () => void)(); }
	flush();
	assert seen.includes("renderScale 2 is outside (0, 1]"), seen;
}

test "a guest Mesh whose material is refused reports the refusal, not a mesh that did not mount" {
	const p = program();
	const before = errors.length;
	const dispose = render(element(<View>
		<GuestSlot program={p} view="glowing" args={[]} />
	</View>), mockHost(), mockNode("root") as unknown as HostNode);
	flush();
	const seen = errors.slice(before).join("\n");
	errors.splice(before, errors.length - before);
	dispose();
	flush();
	assert seen.includes("createMaterial: emissive and emissiveIntensity need an emissiveTexture"), seen;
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
	return { kind, pixelX: x, pixelY: y, button: 0, pressed, dx: 0.0, dy: 0.0, deltaMode: 0, mods: NO_MODS, device: AreaPointerDevice.Mouse };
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
	deliverRawPointer(areas[0], { ...pointerAt(AreaPointerKind.Button, 50.0, 60.0, true), device: AreaPointerDevice.Touch });
	deliverFocus(areas[0], false);
	flush();
	const heard = areaLog(p);
	for (const want of ["motion 100,80", "press 100,80", "release 120,90", "leave", "press touch 50,60", "focus false"]) {
		assert heard.includes(want), `${want} missing from ${heard}`;
	}
	assert errors.length === 0, errors.join("\n");
	dispose();
}

test "of two guests side by side, pointerEvents none around one silences its Void area alone, and a press it holds still ends" {
	const left = program();
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const right = opened.value;
	right.onError = (message: string): void => { errors.push(message); };
	const saved = saveGuest(left, "tests/platform/raiser/scene3d.ms");
	if (!saved.ok) { throw new Error(saved.error.map((d) => d.message).join("\n")); }
	const loaded = loadSavedGuest(right, saved.value);
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => d.message).join("\n")); }
	const [mode, setMode] = createSignal<string>("none");
	const areas: WindowArea[] = [];
	const dispose = render(element(<Void>
		<View style={{ width: 600, height: 200, flexDirection: "row" }}>
			<View style={{ width: 300, height: 200, pointerEvents: mode() }}><GuestSlot program={left} view="areaProbe" args={[]} /></View>
			<View style={{ width: 300, height: 200 }}><GuestSlot program={right} view="areaProbe" args={[]} /></View>
		</View>
	</Void>), windowHost(testWindow(areas)), windowNode("window"));
	deliverResize(areas[0], 600 as int32, 200 as int32, 1.0);
	areas[0].vh.layout(areas[0].logicalWidth(), areas[0].logicalHeight());
	flush();
	const pointed = (x: float64): string => {
		areaLog(left);
		areaLog(right);
		deliverPointer(areas[0], pointerAt(AreaPointerKind.Motion, x, 80.0, false));
		deliverPointer(areas[0], pointerAt(AreaPointerKind.Button, x, 80.0, true));
		deliverPointer(areas[0], pointerAt(AreaPointerKind.Button, x, 80.0, false));
		flush();
		return `left[${areaLog(left)}] right[${areaLog(right)}]`;
	};
	const heard = "motion 100,80 | press 100,80 | release 100,80";
	assert pointed(100.0) === "left[] right[]", pointed(100.0);
	assert pointed(400.0) === `left[] right[${heard}]`, pointed(400.0);
	setMode("auto");
	flush();
	assert pointed(100.0) === `left[${heard}] right[]`, pointed(100.0);
	assert pointed(400.0) === `left[] right[${heard}]`, pointed(400.0);
	deliverPointer(areas[0], pointerAt(AreaPointerKind.Button, 100.0, 80.0, true));
	setMode("none");
	flush();
	areaLog(left);
	areaLog(right);
	deliverPointer(areas[0], pointerAt(AreaPointerKind.Button, 100.0, 80.0, false));
	flush();
	assert areaLog(left) === "release 100,80", "a press under way in the silenced guest hears its release";
	assert areaLog(right) === "", "and the other guest hears none of it";
	assert errors.length === 0, errors.join("\n");
	dispose();
	closeGuest(right);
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

function pressesHeard(p: GuestProgram, of: string = "pressesHeard"): string {
	const got = callGuest(p, of, []);
	if (!got.ok) { throw new Error(`${of}: ${got.error}`); }
	return got.value.text();
}

test "a guest Scene3D's precompileBudgetMs reaches the host, which refuses a negative one by name" {
	const p = program();
	const before = errors.length;
	const dispose = render(element(<View>
		<GuestSlot program={p} view="warmedBadBudget" args={[]} />
	</View>), mockHost(), mockNode("root") as unknown as HostNode);
	flush();
	const seen = errors.slice(before).join("\n");
	errors.splice(before, errors.length - before);
	dispose();
	flush();
	assert seen.includes("precompileBudgetMs -1 is not a finite count"), seen;
}

when (voidDummy) {
	import { doorSetup, doorShutdown } from "../../../void/src/gpu/doorGpu.ms";

	test "a guest's precompiling Scene3D builds a frame at a time, tells the guest how far it is, and may be unmounted by the guest at 1" {
		doorSetup(null, null, 2, 0, 1);
		const p = program();
		const root = mockNode("root");
		const dispose = render(element(<View>
			<GuestSlot program={p} view="warmed" args={[]} />
		</View>), mockHost(), root as unknown as HostNode);
		flush();
		const area = root.children[0].children.find((n) => n.tag === "void");
		if (area === undefined) { throw new Error("the guest opened no Void in the slot: " + errors.join("\n")); }
		const hub = mockAreaHub(area);
		for (let frame = 0; frame < 8 && guestScenes().length > 0; frame++) {
			hub.prepareLayers(hub.layers().slice(0), 64, 64);
			hub.drawLayers((layer: AreaLayer): void => {});
			flush();
		}
		const got = callGuest(p, "takePrecompiled", []);
		if (!got.ok) { throw new Error(`takePrecompiled: ${got.error}`); }
		const heard = got.value.text().split(",").map((s: string): number => parseFloat(s));
		assert errors.length === 0, errors.join("\n");
		assert heard.length >= 2 && heard[0] === 0 && heard[heard.length - 1] === 1, `progress ${heard.join(",")}`;
		for (let i = 1; i < heard.length; i++) { assert heard[i] > heard[i - 1], `progress ${heard.join(",")}`; }
		assert guestScenes().length === 0, "the guest unmounted its scene once it heard 1";
		dispose();
		doorShutdown();
	}

	test "a slot's sceneView shows a guest's Scene3D from the editor's camera and turns it, and the guest's node still presses" {
		doorSetup(null, null, 2, 0, 1);
		const p = program();
		const [shown, setShown] = createSignal<boolean>(true);
		const outside: NodeId3D[] = [];
		const sceneView = element(<Show when={shown()}>
			<Camera3D position={vec3(0.0, 0.0, 5.0)} ref={(node: NodeId3D): void => { outside.push(node); }} />
			<OrbitControls mouseButtons={{ left: OrbitAction.None, middle: OrbitAction.Pan, right: OrbitAction.Rotate }} />
		</Show>);
		const root = mockNode("root");
		const dispose = render(element(<View>
			<GuestSlot program={p} view="ownCamera" args={[]} sceneView={sceneView} />
		</View>), mockHost(), root as unknown as HostNode);
		flush();
		assert errors.length === 0, errors.join("\n");
		const scene = only().scene;
		assert scene.activeCamera === outside[0], "the editor's camera draws over the guest's active one";
		const moved = callGuest(p, "setCameraX", [hostValue(boxFloat(3.0))]);
		flush();
		assert moved.ok && scene.activeCamera === outside[0], "a change of the guest's camera does not take the view back";
		const area = root.children[0].children.find((n) => n.tag === "void");
		if (area === undefined) { throw new Error("the guest opened no Void in the slot"); }
		const hub = mockAreaHub(area);
		hub.resize({ pixelWidth: 200, pixelHeight: 200, scale: 1.0 });
		const send = (kind: AreaPointerKind, button: number, pressed: boolean, x: float32): void => {
			const e: NeonEvent = neonEvent("pointer");
			e.button = button;
			e.pressed = pressed;
			const hit = hub.layers()[0].hit;
			if (hit === null) { throw new Error("the guest's Scene3D takes no pointer"); }
			(hit as (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent) => boolean)(x, 100.0, kind, e);
		};
		send(AreaPointerKind.Button, 2, true, 100.0);
		send(AreaPointerKind.Motion, 2, true, 130.0);
		send(AreaPointerKind.Button, 2, false, 130.0);
		assert scene.locals[outside[0].index].position.x < -0.1, "a right drag from the guest's node turns the editor's camera";
		assert pressesHeard(p) === "", "and does not press the node";
		send(AreaPointerKind.Button, 1, true, 100.0);
		send(AreaPointerKind.Button, 1, false, 100.0);
		flush();
		assert pressesHeard(p) === "on its ray", `a left press tells the guest's node where it hit: ${pressesHeard(p)}; ${errors.join("; ")}`;
		send(AreaPointerKind.Motion, 0, false, 100.0);
		send(AreaPointerKind.Motion, 0, false, 100.0);
		flush();
		const moves = pressesHeard(p, "movesHeard");
		assert moves === "card | around it | card", `a move climbs to the group around until the guest's handler stops it: ${moves}; ${errors.join("; ")}`;
		setShown(false);
		flush();
		const back = scene.activeCamera;
		assert back !== null && scene.locals[(back as NodeId3D).index].position.x === 3.0, "the guest's camera draws once the editor's is gone";
		assert errors.length === 0, errors.join("\n");
		dispose();
		doorShutdown();
	}
}

test "a guest's Scene2D outside a RenderTexture is refused by name" {
	const p = program();
	errors.length = 0;
	const dispose = render(element(<View><GuestSlot program={p} view="looseScene" args={[]} /></View>), mockHost(), mockNode("root") as unknown as HostNode);
	flush();
	const said = errors.join("\n");
	dispose();
	errors.length = 0;
	assert said.includes("<scene2d> mounts inside a <RenderTexture> in a guest"), said;
}

when (voidDummy) {
	test "a guest's Label3D takes the slot's font once its file is in" {
		doorSetup(null, null, 2, 0, 1);
		errors.length = 0;
		const late = new RemoteFile();
		readRemoteFilesWith((url, queued, revalidate, request): RemoteFile => late);
		const face = (): int32 => {
			for (const entry of labelTexts) {
				if (entry.text === "plain label") { return fontFace(entry.style.font); }
			}
			throw new Error("the guest's label is not mounted");
		};
		const dispose = render(element(<View>
			<GuestSlot program={program()} view="plainLabel" args={[]} font="https://fonts.test/scene.ttf" />
		</View>), mockHost(), mockNode("root") as unknown as HostNode);
		flush();
		assert errors.length === 0, errors.join("\n");
		const before = face();
		late.read = readFileBytes("../void/tests/fonts/cascadiaSubset.ttf");
		late.state = LoadState.Ready;
		for (let turn = 0; turn < 200 && face() === before; turn += 1) {
			await sleepAsync(5);
			flush();
		}
		assert face() !== before, `the label kept face ${before}`;
		assert errors.length === 0, errors.join("\n");
		dispose();
		flush();
		doorShutdown();
	}
}
