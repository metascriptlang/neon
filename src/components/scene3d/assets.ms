import { Accessor, accessor } from "../../core/signal";
import { onCleanup } from "../../core/cleanup";
import { createContext, useContext } from "../../render/context";
import { readFileBytes } from "../../../../void/src/assets/imageFile";
import { decodeImage } from "../../../../void/src/assets/image";
import { FilterMode, Wrap } from "../../../../void/src/gpu/state";
import { TextureId } from "../../../../void/src/void3d/texture";
import { addTexture, releaseTexture } from "../../../../void/src/void3d/draw";
import { GltfData, loadGlbDetailed } from "../../../../void/src/void3d/gltf";
import { requireScene } from "./core";
import { gltfData } from "./gltf";

export type AssetRead = (path: string) => Vec<uint8>;

export const assetScope = createContext<AssetRead>((path: string): Vec<uint8> => readFileBytes(path));

export interface TextureOptions {
	filter?: FilterMode | null;
	wrap?: Wrap | null;
}

export function useTexture(path: string, options: TextureOptions = {}): Accessor<TextureId> {
	const state = requireScene("useTexture").state;
	const context = state.handle.context;
	const read = useContext(assetScope);
	const decoded = decodeImage(read(path));
	if (!decoded.ok) { throw new Error(`useTexture: cannot decode ${path}: ${decoded.error}`); }
	const image = decoded.value;
	const filter = options.filter;
	const wrap = options.wrap;
	const loaded = addTexture(context, {
		pixels: image.pixels, width: image.width, height: image.height,
		filter: filter === null ? FilterMode.Linear : filter as FilterMode,
		wrap: wrap === null ? Wrap.Clamp : wrap as Wrap,
	});
	if (!loaded.ok) { throw new Error(`useTexture: ${path} did not upload: ${loaded.error}`); }
	const id = loaded.value;
	onCleanup((): void => {
		const released = releaseTexture(context, id);
		if (!released.ok) { throw new Error(`useTexture: releasing ${path} failed: ${released.error}`); }
		state.invalidate();
	});
	return accessor((): TextureId => id);
}

export function useGltf(path: string): GltfData {
	const read = useContext(assetScope);
	return gltfData(loadGlbDetailed(read(path), path));
}
