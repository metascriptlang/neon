import { createContext } from "./context";

export type RegisterFace = (name: string, weight: int32, italic: boolean, file: Readonly<Span<uint8>>) => void;

// The families FontFaces declares, for a host whose text the platform draws.
export interface DeclaredFamilies {
	// The name the platform has the family under, registered on its first use: "" while its files are on their way, null
	// for a family no FontFaces above declares.
	nameOf: (family: string, register: RegisterFace) => string | null;
	whenIn: (family: string, then: () => void) => void;
}

export const declaredFamilies = createContext<DeclaredFamilies | null>(null);
