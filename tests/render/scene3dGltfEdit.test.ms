import { accessor } from "../../src/core/signal";
import { createRoot } from "../../src/core/owner";
import { Dispose } from "../../src/core/types";
import { HostNode, mockNode, mockHost } from "../../src/render/host";
import { NeonNode, Host } from "../../src/render/hostTypes";
import { useGltf, gltfMaterials, editGltf, assetScope, AssetRead, GltfMaterialEdit } from "../../src/components/scene3d";
import { packEdits, unpackEdits } from "../../src/components/scene3d/gltfEdit";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { GltfData, GltfAlphaMode, NO_TEXTURE_INDEX } from "../../../void/src/void3d/gltf";
import { gltfProgramOf } from "../../../void/src/void3d/gltfScene";
import { stride, vertexCount } from "../../../void/src/void3d/meshData";
import { Program } from "../../../void/src/void3d/program";

const EMISSIVE = "tests/render/fixtures/emissive.glb";
const MAPPED = "tests/render/fixtures/mappedTile.glb";
const BLACK: uint32 = 0xFF000000;

function loaded(pbr: boolean | null, path: string = EMISSIVE): GltfData {
	const out: GltfData[] = [];
	const Probe: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		out.push(pbr === null ? useGltf(path) : useGltf(path, { pbr: pbr as boolean }));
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

test "editGltf switches a material to unlit as KHR_materials_unlit loads one, base colour only, leaving the model it was given" {
	const model = loaded(true);
	assert model.materials[0].emissiveTexture !== NO_TEXTURE_INDEX && model.materials[0].pbr !== null, "the metal has an emissive texture and PBR";
	assert gltfProgramOf(model.materials[0]).program != Program.UnlitTextured, "the file's material is lit";
	const flat = editGltf(model, [{ index: 0, unlit: true, emissiveStrength: 3 }]);
	const m = flat.materials[0];
	assert m.unlit && gltfProgramOf(m).program == Program.UnlitTextured, "the edit draws it unlit";
	assert m.pbr === null && m.pbrMaps === null && m.emissiveTexture === NO_TEXTURE_INDEX && m.normalTexture === NO_TEXTURE_INDEX,
		"and keeps none of the maps the unlit program has no slot for";
	assert m.emissiveStrength === 1 && m.emissive.x === 0 && m.texture === model.materials[0].texture, "emission is dropped, the base texture kept";
	assert !model.materials[0].unlit && model.materials[0].emissiveTexture !== NO_TEXTURE_INDEX, "the model given is unchanged";
	const lit = editGltf(model, [{ index: 0, unlit: false }]);
	assert !lit.materials[0].unlit && lit.materials[0].pbr !== null, "unlit: false on the loaded model keeps it lit with its maps";
	assert editGltf(flat, [{ index: 0 }]).materials[0].unlit, "an edit without unlit keeps what it was given";
}

test "an unlit or PBR-less edit gives its meshes the layout Void's loader builds for the edited material" {
	const model = loaded(true, MAPPED);
	const mesh = model.meshes[0];
	assert mesh.hasUvs && mesh.hasTangents && mesh.hasUvB, "the tile is loaded with tangents and a second uv set";
	const tile = editGltf(model, [{ index: 0, unlit: true }]);
	assert tile.materials[0].alphaMode === GltfAlphaMode.Mask && tile.materials[0].alphaKill === 0.25, "unlit keeps MASK and its cutoff, as the loader reads them for an unlit material";
	const flat = tile.meshes[0];
	assert flat.hasUvs && !flat.hasTangents && !flat.hasUvB && !flat.hasSkin, "unlit keeps the base uvs only";
	assert flat.vertices.length === flat.vertexCount() * 12 && flat.vertexCount() === mesh.vertexCount(), `${flat.vertices.length} floats`;
	for (let v = 0; v < flat.vertexCount(); v++) {
		for (let k = 0; k < 12; k++) {
			assert flat.vertices[v * 12 + k] === mesh.vertices[v * mesh.stride() + k], `vertex ${v} field ${k} moved`;
		}
	}
	const plain = editGltf(model, [{ index: 0, pbr: false }]).meshes[0];
	assert plain.hasTangents && !plain.hasUvB, "dropping PBR drops the occlusion uv set and keeps the normal map's tangents";
	assert model.meshes[0].hasTangents && model.meshes[0].hasUvB, "the model given is unchanged";
	const back = thrown((): void => { editGltf(tile, [{ index: 0, unlit: false }]); });
	assert back === "editGltf: material 0 is unlit in the model given, so its lit maps were never read; apply unlit: false to the model as loaded", back;
}

test "an unlit edit of an untextured material gives it a white texel and relays its morph base with the mesh, colour kept" {
	const model = loaded(true, MAPPED);
	assert !model.meshes[1].hasUvs && model.morphs.length === 1 && !model.morphs[0].data.primitives[0].base.hasUvs, "the flag is loaded untextured, with a morph base";
	const edited = editGltf(model, [{ index: 1, unlit: true }]);
	const white = edited.textures[edited.materials[1].texture];
	assert white.width === 1 && white.height === 1 && white.pixels[0] === 0xFFFFFFFF, "the untextured material samples white";
	const mesh = edited.meshes[1];
	const base = edited.morphs[0].data.primitives[0].base;
	assert mesh.hasUvs && base.hasUvs && base.stride() === mesh.stride() && base.vertexCount() === mesh.vertexCount(), "the morph base takes the mesh's layout";
	const loadedBase = model.morphs[0].data.primitives[0].base;
	for (let v = 0; v < base.vertexCount(); v++) {
		for (let k = 0; k < 10; k++) {
			assert base.vertices[v * 12 + k] === loadedBase.vertices[v * 10 + k], `morph base vertex ${v} field ${k} moved`;
			assert mesh.vertices[v * 12 + k] === model.meshes[1].vertices[v * 10 + k], `mesh vertex ${v} field ${k} moved`;
		}
	}
	assert Math.abs(mesh.vertices[6] - mesh.vertices[7]) > 0.05 && mesh.vertices[9] === 1, "the non-white factor stays in the vertex colour";
	assert edited.morphs[0].data.primitives[0].targetVertexXyz.length === model.morphs[0].data.primitives[0].targetVertexXyz.length, "the targets stay";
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
