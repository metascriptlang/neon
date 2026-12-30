import { createContext } from "./context";

export type AssetUrl = (path: string) => string;

// Names an app's asset path as a URL of Void's loader (void src/loader/file.ms): the path itself, or, for a guest, the
// file of its project.
export const assetUrlScope = createContext<AssetUrl>((path: string): string => path);
