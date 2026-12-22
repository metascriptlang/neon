import { createContext } from "./context";

export type AssetRead = (path: string) => Buffer;

when (js) {
	function readAsset(path: string): Buffer {
		throw new Error("a web page reads no files; load a font with CSS @font-face, or provide assetScope a reader");
	}
} else {
	import { readFileBytes } from "../../../void/src/assets/imageFile";

	function readAsset(path: string): Buffer { return readFileBytes(path); }
}

export const assetScope = createContext<AssetRead>(readAsset);

export type AssetUrl = (path: string) => string;

// Names an app's asset path as a URL of Void's loader (void src/loader/file.ms): the path itself, or, for a guest, the
// file of its project.
export const assetUrlScope = createContext<AssetUrl>((path: string): string => path);
