import { accessor } from "../../src/core/signal";
import { createRoot } from "../../src/core/owner";
import { Dispose } from "../../src/core/types";
import { HostNode, mockNode, mockHost } from "../../src/render/host";
import { NeonNode, Host } from "../../src/render/hostTypes";
import { useGltf, gltfMaterials, editGltf, assetScope, AssetRead, GltfMaterialEdit } from "../../src/components/scene3d";
import { packEdits, unpackEdits, packInfos, unpackInfos } from "../../src/components/scene3d/gltfEdit";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { GltfData, GltfAlphaMode, GltfMaterial, NO_TEXTURE_INDEX } from "../../../void/src/void3d/gltf";
import { gltfProgramOf } from "../../../void/src/void3d/gltfScene";
import { MeshData, stride, vertexCount } from "../../../void/src/void3d/meshData";
import { Program } from "../../../void/src/void3d/program";

const EMISSIVE = "tests/render/fixtures/emissive.glb";
const MAPPED = "tests/render/fixtures/mappedTile.glb";
const MAPPED_UNLIT = "tests/render/fixtures/mappedTileUnlit.glb";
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
	const tile = gltfMaterials(loaded(true, MAPPED));
	assert tile[0].baseTexture && !tile[1].baseTexture, "the tile samples its base image, the flag has none";
	const crossed = unpackInfos(packInfos(tile));
	assert crossed[0].baseTexture && !crossed[1].baseTexture, "baseTexture crosses the Raiser bridge";
	const flat = gltfMaterials(editGltf(loaded(true, MAPPED), [{ index: 1, unlit: true }]));
	assert !flat[1].baseTexture, "the white texel an unlit edit gives the flag is no base image";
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

function textureText(d: GltfData, t: int32): string {
	if (t < 0) { return "none"; }
	const x = d.textures[t];
	return `${x.width}x${x.height} ${x.filter} ${x.wrap} ${x.pixels.join(",")}`;
}

function materialText(d: GltfData, m: GltfMaterial): string {
	return `unlit ${m.unlit} base ${textureText(d, m.texture)} emissive ${textureText(d, m.emissiveTexture)} ${m.emissive.x},${m.emissive.y},${m.emissive.z} x${m.emissiveStrength} `
		+ `normal ${textureText(d, m.normalTexture)} pbr ${m.pbr !== null} maps ${m.pbrMaps !== null} uv ${JSON.stringify(m.uvTransform)} alpha ${m.alphaMode} ${m.alphaKill} sides ${m.doubleSided}`;
}

function meshDifference(label: string, want: Readonly<MeshData>, got: Readonly<MeshData>): string | null {
	if (want.hasUvs !== got.hasUvs || want.hasTangents !== got.hasTangents || want.hasUvB !== got.hasUvB || want.hasSkin !== got.hasSkin
		|| want.vertices.length !== got.vertices.length || want.indices.length !== got.indices.length) {
		return `${label}: layout or size differs`;
	}
	for (let k = 0; k < want.vertices.length; k++) {
		if (Math.abs(want.vertices[k] - got.vertices[k]) > 1e-6) { return `${label}: float ${k} is ${got.vertices[k]}, the loader's ${want.vertices[k]}`; }
	}
	for (let k = 0; k < want.indices.length; k++) {
		if (want.indices[k] !== got.indices[k]) { return `${label}: index ${k} differs`; }
	}
	return null;
}

// Every difference between what an edit built and what Void's loader builds from the KHR_materials_unlit twin.
function differences(want: GltfData, got: GltfData): string[] {
	const out: string[] = [];
	for (let i = 0; i < want.materials.length; i++) {
		const a = materialText(want, want.materials[i]);
		const b = materialText(got, got.materials[i]);
		if (a !== b) { out.push(`material ${i}: ${b}, the loader's ${a}`); }
	}
	for (let i = 0; i < want.meshes.length; i++) {
		const d = meshDifference(`mesh ${i}`, want.meshes[i], got.meshes[i]);
		if (d !== null) { out.push(d as string); }
	}
	for (let m = 0; m < want.morphs.length; m++) {
		for (let p = 0; p < want.morphs[m].data.primitives.length; p++) {
			const d = meshDifference(`morph ${m} base ${p}`, want.morphs[m].data.primitives[p].base, got.morphs[m].data.primitives[p].base);
			if (d !== null) { out.push(d as string); }
		}
	}
	return out;
}

test "an unlit edit builds what Void's loader builds from the same file with KHR_materials_unlit: materials, meshes and morph bases" {
	const edits: GltfMaterialEdit[] = [{ index: 0, unlit: true }, { index: 1, unlit: true }];
	const found = differences(loaded(true, MAPPED_UNLIT), editGltf(loaded(true, MAPPED), edits));
	assert found.length === 0, found.join("; ");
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
