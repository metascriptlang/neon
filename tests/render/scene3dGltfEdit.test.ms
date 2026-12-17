import { accessor } from "../../src/core/signal";
import { createRoot } from "../../src/core/owner";
import { Dispose } from "../../src/core/types";
import { HostNode, mockNode, mockHost } from "../../src/render/host";
import { NeonNode, Host } from "../../src/render/hostTypes";
import { useGltf, gltfMaterials, editGltf, assetScope, AssetRead, GltfMaterialEdit } from "../../src/components/scene3d";
import { packEdits, unpackEdits } from "../../src/components/scene3d/gltfEdit";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { GltfData } from "../../../void/src/void3d/gltf";
import { gltfProgramOf } from "../../../void/src/void3d/gltfScene";
import { Program } from "../../../void/src/void3d/program";

const EMISSIVE = "tests/render/fixtures/emissive.glb";
const BLACK: uint32 = 0xFF000000;

function loaded(pbr: boolean | null): GltfData {
	const out: GltfData[] = [];
	const Probe: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		out.push(pbr === null ? useGltf(EMISSIVE) : useGltf(EMISSIVE, { pbr: pbr as boolean }));
	};
	createRoot((dispose: Dispose): void => {
		assetScope.provider({ value: accessor((): AssetRead => (path: string): Buffer => readFileBytes(path)), children: Probe })(
			mockHost(), mockNode("root") as unknown as HostNode, null,
		);
		dispose();
	});
	return out[0];
}

function thrown(body: () => void): string {
	try { body(); } catch (error) { return error.message; }
	return "";
}

test "a model only the PBR import reads loads when useGltf asks for it" {
	const legacy = thrown((): void => { loaded(null); });
	assert legacy.includes("UnsupportedMaterial"), legacy;
	const model = loaded(true);
	assert model.materials[0].pbr !== null, "the PBR import keeps the metal's factors";
}

test "gltfMaterials names each material's metal, emissive texture and strength" {
	const infos = gltfMaterials(loaded(true));
	assert infos.length === 5, `${infos.length}`;
	assert infos[0].index === 0 && infos[0].metallic === 1 && infos[0].emissiveTexture && Math.abs(infos[0].emissiveStrength - 0.6) < 1e-6;
	assert infos[4].metallic === 0 && infos[4].emissiveTexture && Math.abs(infos[4].emissiveStrength - 0.3) < 1e-6;
	assert !infos[1].emissiveTexture, "material 1 has no emissive texture";
}

test "editGltf drops a material's PBR, gives it a one-texel base and sets its emission, leaving the model it was given" {
	const model = loaded(true);
	const textures = model.textures.length;
	const edited = editGltf(model, [{ index: 0, pbr: false, baseTexel: BLACK, emissiveStrength: 2.5 }, { index: 4, emissiveStrength: 0.75 }]);
	const lava = edited.materials[0];
	assert lava.pbr === null && lava.pbrMaps === null, "the metal lost its PBR";
	assert lava.texture === textures && edited.textures.length === textures + 1, `${lava.texture}`;
	const texel = edited.textures[lava.texture];
	assert texel.width === 1 && texel.height === 1 && texel.pixels[0] === BLACK;
	assert texel.filter === model.textures[0].filter && texel.wrap === model.textures[0].wrap, "the texel keeps the base texture's sampler";
	assert lava.emissiveStrength === 2.5 && edited.materials[4].emissiveStrength === 0.75;
	assert edited.materials[4].pbr !== null, "an edit without pbr: false keeps it";
	assert model.materials[0].pbr !== null && model.textures.length === textures, "the model given is unchanged";
}

test "editGltf switches a material to unlit and back, as KHR_materials_unlit does, leaving the model it was given" {
	const model = loaded(true);
	assert !model.materials[2].unlit && gltfProgramOf(model.materials[2]).program != Program.UnlitTextured, "the file's material is lit";
	const flat = editGltf(model, [{ index: 2, unlit: true }]);
	assert flat.materials[2].unlit && gltfProgramOf(flat.materials[2]).program == Program.UnlitTextured, "the edit draws it unlit";
	assert !model.materials[2].unlit, "the model given is unchanged";
	const lit = editGltf(flat, [{ index: 2, unlit: false }]);
	assert !lit.materials[2].unlit && gltfProgramOf(lit.materials[2]).program != Program.UnlitTextured, "unlit: false switches it back";
	assert editGltf(flat, [{ index: 2 }]).materials[2].unlit, "an edit without unlit keeps what it was given";
}

test "an edit of a material the model lacks names it" {
	const message = thrown((): void => { editGltf(loaded(true), [{ index: 9, emissiveStrength: 1 }]); });
	assert message === "editGltf: material 9 is not in the model, which has 5", message;
}

test "edits cross the bridge as numbers and come back the same" {
	const edits: GltfMaterialEdit[] = [{ index: 3, pbr: false, baseTexel: BLACK }, { index: 1, emissiveStrength: 0.25 }];
	const back = unpackEdits(packEdits(edits));
	assert back.length === 2 && back[0].index === 3 && back[0].pbr === false && back[0].baseTexel === BLACK && back[0].emissiveStrength === undefined;
	assert back[1].pbr === true && back[1].baseTexel === undefined && back[1].emissiveStrength === 0.25;
	assert back[0].unlit === undefined && back[1].unlit === undefined, "an edit without unlit crosses without one";
	const flat = unpackEdits(packEdits([{ index: 0, unlit: true }, { index: 1, unlit: false }]));
	assert flat[0].unlit === true && flat[1].unlit === false, "unlit true and false cross as given";
}
