import { eulerQuat } from "../../../void/src/math/math3d";
// A Raiser guest's Mesh and its described material in a guest Scene3D, on the GPU, on thread 0.
//   msc build tests/device/raiserMesh.ms --output=out/raiserMesh && out/raiserMesh   (from the Neon checkout, beside ../void)
// Exits 0 once a guest mesh mounts with the material its MaterialDescription makes, and a uniform change rewrites it in place.

import { element } from "../../src/macros/ui/element";
import { render, mockHost, mockNode, HostNode } from "../../src/render/host";
import { View } from "../../src/components/primitives";
import { flush } from "../../src/core/runtime";
import { Scene3DHandle } from "../../src/components/scene3d";
import { GuestProgram, GuestSlot, openGuest, loadGuest, callGuest, hostValue, boxFloat } from "../../src/platform/raiser/native";
import { guestScenes } from "../../src/platform/raiser/scene3dHost";
import { shadowDescription } from "../platform/raiser/scene3dViews";
import { Material } from "../../../void/src/void3d/material";
import { Compare } from "../../../void/src/gpu/state";
import { ShadowCasting } from "../../../void/src/void3d/materialDescription";
import { NO_TEXTURE } from "../../../void/src/void3d/texture";
import { MATERIAL_COLOR } from "../../../void/src/void3d/materialBlock";
import { settleLoads } from "../../../void/src/loader/load";
import { sleepAsync } from "std/core/promise";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";
import { gfxSetup } from "../../../void/src/host/gpu";

@include("../../../void/src/host/bridge.h");
extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

const errors: string[] = [];

function fail(message: string): void {
	console.log("FAIL raiserMesh device:", message);
	process.exit(1);
}

function program(): GuestProgram {
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/scene3d.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return p;
}

function only(): Scene3DHandle {
	const scenes = guestScenes();
	if (scenes.length !== 1) { throw new Error(`${scenes.length} guest scenes are mounted, not one`); }
	return scenes[0];
}

function meshNamed(handle: Scene3DHandle, name: string): int32 {
	for (let i = 0; i < handle.scene.nodes.length; i++) {
		if (handle.scene.nodes[i].name === name) { return i as int32; }
	}
	throw new Error(`no node named ${name} in the guest scene`);
}

function mountedNode(name: string): boolean {
	const scenes = guestScenes();
	return scenes.length === 1 && scenes[0].scene.nodes.some((node): boolean => node.name === name);
}

async function until(what: string, done: () => boolean): Promise<void> {
	for (let turn = 0; turn < 1000 && !done(); turn += 1) {
		await sleepAsync(5);
		flush();
	}
	if (!done()) { fail(`${what} did not come: ${errors.join(" | ")}`); }
}

async function check(): Promise<void> {
	const p = program();
	const bare = render(element(<View><GuestSlot program={p} view="bare" args={[]} /></View>), mockHost(), mockNode("bare") as unknown as HostNode);
	flush();
	if (errors.length > 0) { fail(`a bare guest Mesh: ${errors.join(" | ")}`); }
	meshNamed(only(), "bare");
	bare();
	const edited = render(element(<View><GuestSlot program={p} view="editedModel" args={[]} /></View>), mockHost(), mockNode("edited") as unknown as HostNode);
	flush();
	await until("the edited model", (): boolean => errors.length > 0 || mountedNode("cube"));
	if (errors.length > 0) { fail(`a guest glTF loaded with the PBR import and edited: ${errors.join(" | ")}`); }
	const scene = only().scene;
	const cube = meshNamed(only(), "cube");
	const cubeMesh = scene.meshes[scene.nodes[cube].payload];
	if (!cubeMesh.notShadowCaster || !cubeMesh.notShadowReceiver) { fail("the guest's node edit did not turn the cube's shadows off"); }
	if (scene.locals[cube].position.y !== 2.0) { fail(`the guest's node edit did not move the cube: y ${scene.locals[cube].position.y}`); }
	const turned = callGuest(p, "setCubeTurn", [hostValue(boxFloat(1.0))]);
	if (!turned.ok) { throw new Error(`setCubeTurn: ${turned.error}`); }
	flush();
	const wantTurn = eulerQuat(0.0, 1.0, 0.0);
	if (Math.abs(scene.locals[cube].rotation.y - wantTurn.y) > 1e-6) { fail("a guest signal change did not turn the cube"); }
	edited();
	const bad = render(element(<View><GuestSlot program={p} view="editedModelBadIndex" args={[]} /></View>), mockHost(), mockNode("bad") as unknown as HostNode);
	flush();
	await until("the refusal of a missing material", (): boolean => errors.length > 0);
	const refused = errors.join(" | ");
	if (!refused.includes("editGltf: material 9 is not in the model, which has 5")) { fail(`an edit of a missing material was not refused by name: ${refused}`); }
	errors.length = 0;
	bad();
	const sparked = render(element(<View><GuestSlot program={p} view="sparks" args={[]} /></View>), mockHost(), mockNode("sparks") as unknown as HostNode);
	flush();
	if (errors.length > 0) { fail(`a guest Particles with a described particle material: ${errors.join(" | ")}`); }
	meshNamed(only(), "sparks");
	sparked();
	const labelled = render(element(<View><GuestSlot program={p} view="fontLabel" args={[]} /></View>), mockHost(), mockNode("label") as unknown as HostNode);
	flush();
	if (errors.length > 0) { fail(`a guest Label3D in a declared family: ${errors.join(" | ")}`); }
	meshNamed(only(), "titled");
	labelled();
	const undeclared = render(element(<View><GuestSlot program={p} view="fontLabelUndeclared" args={[]} /></View>), mockHost(), mockNode("nope") as unknown as HostNode);
	flush();
	const unnamed = errors.join(" | ");
	if (!unnamed.includes("Label3D: font family \"Nope\" has no registered face")) { fail(`a guest Label3D in an undeclared family was not refused by name: ${unnamed}`); }
	errors.length = 0;
	undeclared();
	const ribboned = render(element(<View><GuestSlot program={p} view="ribbonOverCards" args={[]} /></View>), mockHost(), mockNode("ribbon") as unknown as HostNode);
	flush();
	if (errors.length > 0) { fail(`a guest material with no depth test: ${errors.join(" | ")}`); }
	const over = only();
	const ribbon = over.scene.meshes[over.scene.nodes[meshNamed(over, "ribbon")].payload].material;
	const test = over.context.materials[ribbon.index].pass.depthTest;
	if (test !== Compare.Always) { fail(`a guest material with depthTest false tests depth with ${test.toString()}`); }
	ribboned();
	const dispose = render(element(<View><GuestSlot program={p} view="shadowCard" args={[]} /></View>), mockHost(), mockNode("root") as unknown as HostNode);
	flush();
	if (errors.length > 0) { fail(`a described material: ${errors.join(" | ")}`); }
	const handle = only();
	const context = handle.context;
	const row = meshNamed(handle, "shadow");
	const first = handle.scene.meshes[handle.scene.nodes[row].payload].material;
	const made = context.materials[first.index];
	const want = Material.described(shadowDescription(1.0), NO_TEXTURE, made.uniforms);
	if (made.program != want.program) { fail("the material's program key is not the one the description names"); }
	if (made.castShadows != ShadowCasting.Only || made.shadowCulling != want.shadowCulling) { fail("the material's shadow casting is not the description's"); }
	if (context.uniforms.values[made.uniforms.offset + MATERIAL_COLOR] !== 1.0) { fail("the material's colour is not the description's"); }
	const set = callGuest(p, "setShadowRed", [hostValue(boxFloat(0.25))]);
	if (!set.ok) { throw new Error(`setShadowRed: ${set.error}`); }
	flush();
	const after = handle.scene.meshes[handle.scene.nodes[row].payload].material;
	if (after !== first) { fail("a uniform change made a new material"); }
	if (context.uniforms.values[context.materials[after.index].uniforms.offset + MATERIAL_COLOR] !== 0.25) { fail("a uniform change did not rewrite the block in place"); }
	dispose();
}

async function run(): Promise<void> {
	try { await check(); } catch (error) { fail(error.message); }
	console.log("PASS raiserMesh device: a guest Mesh mounts, its described material is made and rewritten in place, and a guest glTF loads with the PBR import, its material edits and its node edits, a guest Label3D takes a family its FontFaces declares, and a guest Particles mounts with a described particle material");
	process.exit(0);
}

function init(): void {
	gfxSetup();
	const _run = run();
}

function frame(): void {
	const _waiting = settleLoads();
	beginScreenPass({ x: 0.0, y: 0.0, z: 0.0, w: 1.0 });
	endPass(); commit();
}

voidRun(320, 240, init, frame);
