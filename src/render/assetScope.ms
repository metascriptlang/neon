import { createContext } from "./context";
import { readFileBytes } from "../../../void/src/assets/imageFile";

export type AssetRead = (path: string) => Buffer;

export const assetScope = createContext<AssetRead>((path: string): Buffer => readFileBytes(path));
