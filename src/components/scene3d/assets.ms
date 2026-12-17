import { Accessor, accessor } from "../../core/signal";
import { useContext } from "../../render/context";
import { AssetRead, assetScope } from "../../render/assetScope";
import { decodeImage } from "../../../../void/src/assets/image";
import { FilterMode, Wrap } from "../../../../void/src/gpu/state";
import { TextureId } from "../../../../void/src/void3d/texture";
import { addTexture, releaseTexture } from "../../../../void/src/void3d/draw";
import { GltfData, GltfMaterialImport, NO_TEXTURE_INDEX, loadGlbDetailed } from "../../../../void/src/void3d/gltf";
import { GltfLoad, GltfMaterialEdit, GltfMaterialInfo } from "./gltfEdit";
import { SceneState, requireScene } from "./core";
import { gltfData } from "./gltf";

export { AssetRead, assetScope } from "../../render/assetScope";

export interface TextureOptions {
	filter?: FilterMode | null;
	wrap?: Wrap | null;
}

export function useTexture(path: string, options: TextureOptions = {}): Accessor<TextureId> {
	const state = requireScene("useTexture").state;
	const read = useContext(assetScope);
	const filter = options.filter === null ? FilterMode.Linear : options.filter as FilterMode;
	const wrap = options.wrap === null ? Wrap.Clamp : options.wrap as Wrap;
	const texture = sceneTexture(state, path, filter, wrap, read);
	return accessor((): TextureId => texture);
}

function sceneTexture(state: SceneState, path: string, filter: FilterMode, wrap: Wrap, read: AssetRead): TextureId {
	for (const entry of state.textures) {
		if (entry.path === path && entry.filter === filter && entry.wrap === wrap && entry.read === read) { return entry.texture; }
	}
	const decoded = decodeImage(read(path));
	if (!decoded.ok) { throw new Error(`useTexture: cannot decode ${path}: ${decoded.error}`); }
	const image = decoded.value;
	const loaded = addTexture(state.handle.context, {
		pixels: image.pixels, width: image.width, height: image.height, filter: filter, wrap: wrap,
	});
	if (!loaded.ok) { throw new Error(`useTexture: ${path} did not upload: ${loaded.error}`); }
	state.textures.push({ path, filter, wrap, read, texture: loaded.value });
	return loaded.value;
}

export function releaseSceneTextures(state: SceneState): void {
	for (const entry of state.textures) {
		const released = releaseTexture(state.handle.context, entry.texture);
		if (!released.ok) { throw new Error(`Scene3D: releasing the texture of ${entry.path} failed: ${released.error}`); }
	}
	state.textures.length = 0;
}

export function useGltf(path: string, load: GltfLoad = {}): GltfData {
	const read = useContext(assetScope);
	const materials = load.pbr === true ? GltfMaterialImport.Pbr : GltfMaterialImport.Legacy;
	return gltfData(loadGlbDetailed(read(path), path, materials));
}

export function gltfMaterials(model: GltfData): GltfMaterialInfo[] {
	const out: GltfMaterialInfo[] = [];
	for (let i = 0; i < model.materials.length; i++) {
		const material = model.materials[i];
		const pbr = material.pbr;
		out.push({
			index: i as int32, metallic: pbr === null ? 0 : pbr.metallic,
			emissiveTexture: material.emissiveTexture >= 0, emissiveStrength: material.emissiveStrength,
		});
	}
	return out;
}

export function editGltf(model: GltfData, edits: GltfMaterialEdit[]): GltfData {
	let edited = model;
	for (const edit of edits) {
		if (edit.index < 0 || edit.index >= edited.materials.length) {
			throw new Error(`editGltf: material ${edit.index} is not in the model, which has ${edited.materials.length}`);
		}
		if (edit.pbr === false) {
			edited.materials[edit.index].pbr = null;
			edited.materials[edit.index].pbrMaps = null;
		}
		const texel = edit.baseTexel;
		if (texel !== undefined) {
			const base = edited.materials[edit.index].texture;
			const filter = base >= 0 ? edited.textures[base].filter : FilterMode.Linear;
			const wrap = base >= 0 ? edited.textures[base].wrap : Wrap.Repeat;
			edited.textures.push({ pixels: [texel as uint32], width: 1, height: 1, filter, wrap });
			edited.materials[edit.index].texture = (edited.textures.length as int32) - 1;
		}
		const strength = edit.emissiveStrength;
		if (strength !== undefined) { edited.materials[edit.index].emissiveStrength = strength as float32; }
		const unlit = edit.unlit;
		if (unlit !== undefined) { edited.materials[edit.index].unlit = unlit as boolean; }
		if (unlit === true) {
			// What Void's loader reads for a KHR_materials_unlit material (gltf.ms readMaterial): the base colour and its
			// texture only, so the unlit program is not handed maps it has no slot for.
			edited.materials[edit.index].pbr = null;
			edited.materials[edit.index].pbrMaps = null;
			edited.materials[edit.index].emissiveTexture = NO_TEXTURE_INDEX;
			edited.materials[edit.index].emissive = { x: 0.0, y: 0.0, z: 0.0 };
			edited.materials[edit.index].emissiveStrength = 1.0;
			edited.materials[edit.index].normalTexture = NO_TEXTURE_INDEX;
		}
	}
	return edited;
}
