import { Accessor, accessor } from "../../core/signal";
import { useContext } from "../../render/context";
import { assetUrlScope } from "../../render/assetScope";
import { createAsyncMemo } from "../../core/memo";
import { createRenderEffect } from "../../core/effect";
import { onCleanup } from "../../core/cleanup";
import { Cleanup } from "../../core/types";
import { ImageEntry, loadImage, releaseImage } from "../../../../void/src/assets/imageLoad";
import { LoadState } from "../../../../void/src/loader/load";
import { FilterMode, Wrap } from "../../../../void/src/gpu/state";
import { TextureId } from "../../../../void/src/void3d/texture";
import { addImageTexture, releaseTexture } from "../../../../void/src/void3d/draw";
import { GltfData, GltfMaterialImport, GltfSkinMesh, IDENTITY_TEXTURE_TRANSFORM, NO_TEXTURE_INDEX } from "../../../../void/src/void3d/gltf";
import { GltfEntry, loadGltfFile, releaseGltf } from "../../../../void/src/void3d/gltfLoad";
import { MorphData, MorphPrimitiveData } from "../../../../void/src/void3d/morphGeometry";
import { MeshData, copy, stride, vertexCount } from "../../../../void/src/void3d/meshData";
import { GltfLoad, GltfMaterialEdit, GltfMaterialInfo } from "./gltfEdit";
import { SceneState, requireScene } from "./core";

export { AssetRead, AssetUrl, assetScope, assetUrlScope } from "../../render/assetScope";

export interface TextureOptions {
	filter?: FilterMode | null;
	wrap?: Wrap | null;
}

export function useTexture(path: string, options: TextureOptions = {}): Accessor<TextureId> {
	const state = requireScene("useTexture").state;
	const url = useContext(assetUrlScope)(path);
	const filter = options.filter === null ? FilterMode.Linear : options.filter as FilterMode;
	const wrap = options.wrap === null ? Wrap.Clamp : options.wrap as Wrap;
	const entry = loadImage(url);
	defer entry.releaseImage();
	const texture = sceneTexture(state, entry, path, filter, wrap);
	if (entry.loadState() === LoadState.Pending) { awaitImage(state, entry, path); }
	return accessor((): TextureId => texture);
}

// The texture is usable at once and draws once its image arrives (void3d/draw.ms addImageTexture), so what waits is this
// effect alone: a Loading above shows its fallback, and a tree without one mounts and fills in.
function awaitImage(state: SceneState, entry: ImageEntry, path: string): void {
	const arrived = createAsyncMemo<boolean>((prev: boolean | null): Promise<boolean> => imageArrived(entry, path));
	createRenderEffect<boolean>(
		(prev: boolean | null): boolean => arrived(),
		(value: boolean, prev: boolean | null): Cleanup | null => {
			state.invalidate();
			return null;
		},
	);
}

async function imageArrived(entry: ImageEntry, path: string): Promise<boolean> {
	try {
		await entry.loaded;
	} catch (error) {
		throw new Error(`useTexture: ${path}: ${error.message}`);
	}
	return true;
}

function sceneTexture(state: SceneState, entry: ImageEntry, path: string, filter: FilterMode, wrap: Wrap): TextureId {
	for (const shared of state.textures) {
		if (shared.url === entry.url && shared.filter === filter && shared.wrap === wrap) { return shared.texture; }
	}
	if (entry.loadState() === LoadState.Failed) { throw new Error(`useTexture: ${path}: ${entry.error}`); }
	const loaded = addImageTexture(state.handle.context, entry, filter, wrap);
	if (!loaded.ok) { throw new Error(`useTexture: ${path} did not upload: ${loaded.error}`); }
	state.textures.push({ url: entry.url, filter, wrap, texture: loaded.value });
	return loaded.value;
}

export function releaseSceneTextures(state: SceneState): void {
	for (const entry of state.textures) {
		const released = releaseTexture(state.handle.context, entry.texture);
		if (!released.ok) { throw new Error(`Scene3D: releasing the texture of ${entry.url} failed: ${released.error}`); }
	}
	state.textures.length = 0;
}

// The model once it and its images are in: pending until then, so read it where a wait is tracked, in a prop, a memo or
// an effect, as Solid 2.0's async values are. A model a holder already loaded is there at once.
export function useGltf(path: string, load: GltfLoad = {}): Accessor<GltfData> {
	const materials = load.pbr === true ? GltfMaterialImport.Pbr : GltfMaterialImport.Legacy;
	const entry = loadGltfFile(useContext(assetUrlScope)(path), materials);
	onCleanup((): void => { entry.releaseGltf(); });
	if (entry.loadState() !== LoadState.Pending && entry.data !== null) {
		const data = drawable(entry, path);
		return accessor((): GltfData => data);
	}
	return createAsyncMemo<GltfData>((prev: GltfData | null): Promise<GltfData> => modelArrived(entry, path));
}

async function modelArrived(entry: GltfEntry, path: string): Promise<GltfData> {
	try { await entry.loaded; } catch (error) {}
	return drawable(entry, path);
}

// A model whose image failed is drawn without it and the image named, as three.js does (GLTFLoader.js loadTexture).
function drawable(entry: GltfEntry, path: string): GltfData {
	const data = entry.data;
	if (data === null) { throw new Error(`useGltf: ${path}: ${entry.error}`); }
	if (entry.error !== "") { console.error(`useGltf: ${path} is drawn without an image: ${entry.error}`); }
	return data as GltfData;
}

const WHITE_TEXEL: uint32 = 0xFFFFFFFF;

// Whether a material's base colour samples an image: the 1x1 white texel Void's loader gives a material with none
// (gltf.ms substituteWhites) draws as no texture, so it is not one.
function sampledImage(model: GltfData, texture: int32): boolean {
	if (texture < 0) { return false; }
	const t = model.textures[texture];
	return !(t.width === 1 && t.height === 1 && t.pixels[0] === WHITE_TEXEL);
}

export function gltfMaterials(model: GltfData): GltfMaterialInfo[] {
	const out: GltfMaterialInfo[] = [];
	for (let i = 0; i < model.materials.length; i++) {
		const material = model.materials[i];
		const pbr = material.pbr;
		out.push({
			index: i as int32, metallic: pbr === null ? 0 : pbr.metallic,
			emissiveTexture: material.emissiveTexture >= 0, emissiveStrength: material.emissiveStrength,
			baseTexture: sampledImage(model, material.texture),
		});
	}
	return out;
}

const POSITION_NORMAL = 6;
const COLOUR = 4;

// A vertex as Void lays it out (meshData.ms addVertex, addTexturedVertex, interleaveTangents, addUvB,
// addSkinAttributes): position and normal, the uv when the mesh has one, the colour, then tangent, uv B and skin, each
// only when the mesh has it. A uv the mesh did not have is 0, 0, as the loader writes for a material with no image.
function relaid(mesh: Readonly<MeshData>, uvs: boolean, tangents: boolean, uvB: boolean, why: string): MeshData {
	if ((tangents && !mesh.hasTangents) || (uvB && !mesh.hasUvB)) {
		throw new Error(`editGltf: ${why} needs tangents or a second uv set the mesh was not loaded with`);
	}
	const stride = mesh.stride();
	const count = mesh.vertexCount();
	const colourAt = POSITION_NORMAL + (mesh.hasUvs ? 2 : 0);
	const tangentAt = colourAt + COLOUR;
	const uvBAt = tangentAt + (mesh.hasTangents ? 4 : 0);
	const skinAt = uvBAt + (mesh.hasUvB ? 2 : 0);
	let vertices: Vec<float32> = [];
	for (let v = 0; v < count; v++) {
		const base = v * stride;
		for (let k = 0; k < POSITION_NORMAL; k++) { vertices.push(mesh.vertices[base + k]); }
		if (uvs) {
			vertices.push(mesh.hasUvs ? mesh.vertices[base + POSITION_NORMAL] : 0.0);
			vertices.push(mesh.hasUvs ? mesh.vertices[base + POSITION_NORMAL + 1] : 0.0);
		}
		for (let k = 0; k < COLOUR; k++) { vertices.push(mesh.vertices[base + colourAt + k]); }
		if (tangents) { for (let k = 0; k < 4; k++) { vertices.push(mesh.vertices[base + tangentAt + k]); } }
		if (uvB) { for (let k = 0; k < 2; k++) { vertices.push(mesh.vertices[base + uvBAt + k]); } }
		if (mesh.hasSkin) { for (let k = 0; k < 8; k++) { vertices.push(mesh.vertices[base + skinAt + k]); } }
	}
	let out = mesh.copy();
	out.vertices = vertices;
	out.hasUvs = uvs;
	out.hasTangents = tangents;
	out.hasUvB = uvB;
	return out;
}

// Gives each primitive drawn with an edited material the attributes Void's loader builds for that material
// (gltfScene.ms isConsistent): uvs for a base texture, tangents for a normal map, a second uv set for occlusion read from
// it. Every copy of the primitive's vertices takes it: the mesh, its skinned copy and its morph base, which a morphed
// node draws from.
function conformMeshes(edited: GltfData, touched: Set<int32>): GltfData {
	let out = edited;
	for (let i = 0; i < out.meshes.length; i++) {
		const index = out.meshMaterials[i];
		if (!touched.has(index)) { continue; }
		const material = out.materials[index];
		const maps = material.pbrMaps;
		const uvs = material.texture !== NO_TEXTURE_INDEX;
		const tangents = material.normalTexture !== NO_TEXTURE_INDEX;
		const uvB = maps !== null && maps.occlusionUvB;
		const why = `material ${index} on mesh ${i}`;
		const mesh = out.meshes[i];
		if (mesh.hasUvs !== uvs || mesh.hasTangents !== tangents || mesh.hasUvB !== uvB) {
			out.meshes[i] = relaid(mesh, uvs, tangents, uvB, why);
		}
		if (i < out.skinMeshes.length) {
			const skinned = out.skinMeshes[i];
			if (skinned !== null) {
				let copy = skinned as GltfSkinMesh;
				copy.mesh = relaid(copy.mesh, uvs, tangents, uvB, why + " (skinned)");
				out.skinMeshes[i] = copy;
			}
		}
		for (let m = 0; m < out.morphs.length; m++) {
			const first = out.morphs[m].firstPrimitive;
			const primitives = out.morphs[m].data.primitives;
			if (i < first || i >= first + (primitives.length as int32)) { continue; }
			let rebuilt: Vec<MorphPrimitiveData> = [];
			for (let p = 0; p < primitives.length; p++) {
				const base = p === i - first ? relaid(primitives[p].base, uvs, tangents, uvB, why + " (morph base)") : primitives[p].base;
				let offsets: Vec<float32> = [];
				for (const value of primitives[p].targetVertexXyz) { offsets.push(value); }
				rebuilt.push({ base: base.copy(), targetVertexXyz: offsets });
			}
			const data: MorphData = { targetCount: out.morphs[m].data.targetCount, primitives: rebuilt };
			out.morphs[m].data = data;
		}
	}
	return out;
}

export function editGltf(model: GltfData, edits: GltfMaterialEdit[]): GltfData {
	let edited = model;
	const touched = new Set<int32>();
	for (const edit of edits) {
		touched.add(edit.index);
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
		if (unlit === false && edited.materials[edit.index].unlit) {
			throw new Error(`editGltf: material ${edit.index} is unlit in the model given, so its lit maps were never read; apply unlit: false to the model as loaded`);
		}
		if (unlit !== undefined) { edited.materials[edit.index].unlit = unlit as boolean; }
		if (unlit === true) {
			// What Void's loader builds for a KHR_materials_unlit material (gltf.ms readMaterial, substituteWhites): the
			// base colour and its texture only, white (Linear, Clamp: sharedSampling's default) when it has none, with the base
			// texture's own transform.
			edited.materials[edit.index].pbr = null;
			edited.materials[edit.index].pbrMaps = null;
			edited.materials[edit.index].emissiveTexture = NO_TEXTURE_INDEX;
			edited.materials[edit.index].emissive = { x: 0.0, y: 0.0, z: 0.0 };
			edited.materials[edit.index].emissiveStrength = 1.0;
			edited.materials[edit.index].normalTexture = NO_TEXTURE_INDEX;
			if (edited.materials[edit.index].texture === NO_TEXTURE_INDEX) {
				edited.materials[edit.index].uvTransform = IDENTITY_TEXTURE_TRANSFORM;
				edited.textures.push({ pixels: [WHITE_TEXEL], width: 1, height: 1, filter: FilterMode.Linear, wrap: Wrap.Clamp });
				edited.materials[edit.index].texture = (edited.textures.length as int32) - 1;
			}
		}
	}
	return conformMeshes(edited, touched);
}
