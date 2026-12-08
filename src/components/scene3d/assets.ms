import { Accessor, accessor } from "../../core/signal";
import { onCleanup } from "../../core/cleanup";
import { createContext, useContext } from "../../render/context";
import { readFileBytes } from "../../../../void/src/assets/imageFile";
import { decodeImage } from "../../../../void/src/assets/image";
import { FilterMode, Wrap } from "../../../../void/src/gpu/state";
import { TextureId } from "../../../../void/src/void3d/texture";
import { addTexture, releaseTexture } from "../../../../void/src/void3d/draw";
import { GltfData, loadGlbDetailed } from "../../../../void/src/void3d/gltf";
import { SceneState, SharedTexture, requireScene } from "./core";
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
	const entry = acquireTexture(state, path, filter, wrap, read);
	onCleanup((): void => { releaseShared(state, entry); });
	return accessor((): TextureId => entry.texture);
}

function acquireTexture(state: SceneState, path: string, filter: FilterMode, wrap: Wrap, read: AssetRead): SharedTexture {
	for (const entry of state.textures) {
		if (entry.path === path && entry.filter === filter && entry.wrap === wrap && entry.read === read) {
			entry.users += 1;
			return entry;
		}
	}
	const decoded = decodeImage(read(path));
	if (!decoded.ok) { throw new Error(`useTexture: cannot decode ${path}: ${decoded.error}`); }
	const image = decoded.value;
	const loaded = addTexture(state.handle.context, {
		pixels: image.pixels, width: image.width, height: image.height, filter: filter, wrap: wrap,
	});
	if (!loaded.ok) { throw new Error(`useTexture: ${path} did not upload: ${loaded.error}`); }
	const entry: SharedTexture = { path, filter, wrap, read, texture: loaded.value, users: 1 };
	state.textures.push(entry);
	return entry;
}

function releaseShared(state: SceneState, entry: SharedTexture): void {
	entry.users -= 1;
	if (entry.users > 0) { return; }
	const last = state.textures.length - 1;
	for (let i = 0; i <= last; i++) {
		if (state.textures[i] === entry) {
			state.textures[i] = state.textures[last];
			state.textures.pop();
			break;
		}
	}
	const released = releaseTexture(state.handle.context, entry.texture);
	if (!released.ok) { throw new Error(`useTexture: releasing ${entry.path} failed: ${released.error}`); }
	state.invalidate();
}

export function useGltf(path: string): GltfData {
	const read = useContext(assetScope);
	return gltfData(loadGlbDetailed(read(path), path));
}
