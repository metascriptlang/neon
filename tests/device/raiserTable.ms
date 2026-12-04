import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { render, mockHost, mockNode, HostNode } from "../../src/render/host";
import { View } from "../../src/components/primitives";
import { Scene3DHandle } from "../../src/components/scene3d";
import { GuestProgram, GuestSlot, openGuest, loadGuest } from "../../src/platform/raiser/native";
import { guestScenes } from "../../src/platform/raiser/scene3dHost";
import { gfxSetup } from "../../../void/src/host/gpu";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";

@include("../../../void/src/host/bridge.h");
extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

const errors: string[] = [];
let cleanup: (() => void) | null = null;
let frames: int32 = 0;

function fail(message: string): void {
	console.log("FAIL raiserTable device:", message);
	process.exit(1);
}

function init(): void {
	gfxSetup();
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { fail(opened.error); return; }
	const p: GuestProgram = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/scene3d.ms");
	if (!loaded.ok) { fail(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); return; }
	cleanup = render(element(<View><GuestSlot program={p} view="table" args={[]} /></View>),
		mockHost(), mockNode("root") as unknown as HostNode);
	flush();
}

function frame(): void {
	if (frames === 0) {
		if (errors.length > 0) { fail(errors.join(" | ")); return; }
		const scenes = guestScenes();
		if (scenes.length !== 1) { fail(`${scenes.length} guest scenes are mounted, not one`); return; }
		const handle: Scene3DHandle = scenes[0];
		let tiles = 0;
		for (const data of handle.context.textureData) {
			if (data.width === 8 && data.height === 8) { tiles += 1; }
		}
		if (tiles !== 1) { fail(`the guest card uploaded ${tiles} 8x8 tiles, not one`); return; }
		let named = "";
		for (const child of handle.scene.nodes[handle.scene.root].children) { named = named + handle.scene.nodes[child].name + " "; }
		if (named.indexOf("card") < 0 || named.indexOf("board") < 0) { fail(`the guest scene holds [${named}]`); return; }
	}
	beginScreenPass({ x: 0.02, y: 0.04, z: 0.1, w: 1.0 });
	endPass(); commit();
	frames += 1;
	if (frames === 3) {
		const dispose = cleanup;
		if (dispose !== null) { dispose(); }
		if (guestScenes().length !== 0) { fail("closing the slot left its scene mounted"); return; }
		console.log("PASS raiserTable device: a guest's textured card uploads its tile on the GPU, its glTF board mounts, and closing the slot closes the scene");
		process.exit(0);
	}
}

voidRun(320, 240, init, frame);
