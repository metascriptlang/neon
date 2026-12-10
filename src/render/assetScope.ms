import { createContext } from "./context";
import { readFileBytes } from "../../../void/src/assets/imageFile";

export type AssetRead = (path: string) => Vec<uint8>;

export const assetScope = createContext<AssetRead>((path: string): Vec<uint8> => readFileBytes(path));
