// A guest Gltf's graph.morph(name).setWeights moves the host's mesh as the host's own graph does, on the GPU.
//   msc run tests/device/raiserMorph.ms   (from the Neon checkout, beside ../void)

import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { render, mockHost, mockNode, HostNode } from "../../src/render/host";
import { View } from "../../src/components/primitives";
import { Scene3DHandle } from "../../src/components/scene3d";
import { GuestProgram, GuestSlot, openGuest, loadGuest, callGuest, hostString } from "../../src/platform/raiser/native";
import { guestScenes } from "../../src/platform/raiser/scene3dHost";
import { DrawItem, localBounds } from "../../../void/src/void3d/draw";
import { refreshChecked } from "../../../void/src/void3d/scene";
import { settleLoads } from "../../../void/src/loader/load";
import { gfxSetup } from "../../../void/src/host/gpu";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";

@include("../../../void/src/host/bridge.h");
extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

const errors: string[] = [];
let program: GuestProgram | null = null;
let cleanup: (() => void) | null = null;
let frames: int32 = 0;
let waited = 0;

function fail(message: string): void {
	console.log("FAIL raiserMorph device:", message);
	process.exit(1);
}

function bounds(): string {
	const scenes = guestScenes();
	if (scenes.length !== 1) { return `${scenes.length} guest scenes`; }
	const handle: Scene3DHandle = scenes[0];
	let items: Vec<DrawItem> = [];
	const refreshed = refreshChecked(handle.scene, items);
	if (!refreshed.ok) { return `refresh failed: ${refreshed.error}`; }
	if (items.length !== 1) { return `${items.length} draw items`; }
	const b = items[0].localBounds(handle.context.meshData);
	return `${b.min.x},${b.min.y}..${b.max.x},${b.max.y}`;
}

function weigh(list: string): void {
	const got = callGuest(program as GuestProgram, "setFlagWeights", [hostString(list)]);
	if (!got.ok) { errors.push(`setFlagWeights: ${got.error}`); }
	flush();
}

function init(): void {
	gfxSetup();
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { fail(opened.error); return; }
	const p: GuestProgram = opened.value;
	program = p;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/scene3d.ms");
	if (!loaded.ok) { fail(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); return; }
	cleanup = render(element(<View><GuestSlot program={p} view="morphFlag" args={[]} /></View>),
		mockHost(), mockNode("root") as unknown as HostNode);
	flush();
}

function checks(): void {
	if (errors.length > 0) { fail(errors.join(" | ")); return; }
	if (bounds() !== "0,0..1,1") { fail(`base bounds ${bounds()}`); return; }
	weigh("1,0");
	if (errors.length > 0) { fail(errors.join(" | ")); return; }
	if (bounds() !== "2,0..3,1") { fail(`guest weights [1, 0] give ${bounds()}`); return; }
	weigh("0,1");
	if (bounds() !== "0,2..1,3") { fail(`guest weights [0, 1] give ${bounds()}`); return; }
	weigh("1");
	const short = errors.join(" | ");
	if (short.indexOf(`morph("flag").setWeights`) < 0 || short.indexOf("(1 weights for 2 targets)") < 0) { fail(`a short weight list reported [${short}]`); return; }
}

function frame(): void {
	const _waiting = settleLoads();
	if (frames === 0 && errors.length === 0 && bounds() === "0 draw items") {
		waited += 1;
		if (waited > 600) { fail("the guest's model did not mount in 600 frames"); return; }
		beginScreenPass({ x: 0.02, y: 0.04, z: 0.1, w: 1.0 });
		endPass(); commit();
		return;
	}
	if (frames === 0) { checks(); }
	beginScreenPass({ x: 0.02, y: 0.04, z: 0.1, w: 1.0 });
	endPass(); commit();
	frames += 1;
	if (frames === 2) {
		const dispose = cleanup;
		if (dispose !== null) { dispose(); }
		console.log("PASS raiserMorph device: a guest Gltf's morph weights move the host mesh, and a wrong weight count is refused by name");
		process.exit(0);
	}
}

voidRun(320, 240, init, frame);
