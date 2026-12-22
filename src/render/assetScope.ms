import { createContext } from "./context";
import { readFileBytes } from "../../../void/src/assets/imageFile";

export type AssetRead = (path: string) => Buffer;

export const assetScope = createContext<AssetRead>((path: string): Buffer => readFileBytes(path));

export type AssetUrl = (path: string) => string;

// Names an app's asset path as a URL of Void's loader (void src/loader/file.ms): the path itself, or, for a guest, the
// file of its project.
export const assetUrlScope = createContext<AssetUrl>((path: string): string => path);
