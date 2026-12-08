import { Accessor, accessor } from "../../core/signal";
import { createContext, useContext } from "../../render/context";
import { readFileBytes } from "../../../../void/src/assets/imageFile";
import { decodeImage } from "../../../../void/src/assets/image";
import { FilterMode, Wrap } from "../../../../void/src/gpu/state";
import { TextureId } from "../../../../void/src/void3d/texture";
import { addTexture, releaseTexture } from "../../../../void/src/void3d/draw";
import { GltfData, loadGlbDetailed } from "../../../../void/src/void3d/gltf";
import { SceneState, requireScene } from "./core";
import { gltfData } from "./gltf";

export type AssetRead = (path: string) => Vec<uint8>;

export const assetScope = createContext<AssetRead>((path: string): Vec<uint8> => readFileBytes(path));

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

export function useGltf(path: string): GltfData {
	const read = useContext(assetScope);
	return gltfData(loadGlbDetailed(read(path), path));
}
