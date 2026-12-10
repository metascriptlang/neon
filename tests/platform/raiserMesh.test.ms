import { render, mockHost, mockNode, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { flush } from "../../src/core/runtime";
import { Scene3DHandle } from "../../src/components/scene3d";
import { GuestProgram, GuestSlot, openGuest, loadGuest, callGuest, hostValue, boxFloat } from "../../src/platform/raiser/native";
import { guestScenes } from "../../src/platform/raiser/scene3dHost";
import { shadowDescription } from "./raiser/scene3dViews";
import { Material } from "../../../void/src/void3d/material";
import { ShadowCasting } from "../../../void/src/void3d/materialDescription";
import { NO_TEXTURE } from "../../../void/src/void3d/texture";
import { MATERIAL_COLOR } from "../../../void/src/void3d/materialBlock";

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

function only(): Scene3DHandle {
	const scenes = guestScenes();
	if (scenes.length !== 1) { throw new Error(`${scenes.length} guest scenes are mounted, not one`); }
	return scenes[0];
}

function mountFailure(view: string): string {
	try {
		const dispose = render(element(<View><GuestSlot program={program()} view={view} args={[]} /></View>), mockHost(), mockNode("root") as unknown as HostNode);
		flush();
		dispose();
	} catch (error) { return error.message; }
	return "";
}

test "a guest Mesh with a geometry mounts" {
	const failure = mountFailure("bare");
	assert failure === "", failure;
}

function meshNamed(handle: Scene3DHandle, name: string): int32 {
	for (let i = 0; i < handle.scene.nodes.length; i++) {
		if (handle.scene.nodes[i].name === name) { return i as int32; }
	}
	throw new Error(`no node named ${name} in the guest scene`);
}

test "a guest mesh's described material is the material the description makes, and a uniform change rewrites it in place" {
	let failure = "";
	try {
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
	} catch (error) { failure = error.message; }
	assert failure === "", failure;
}
