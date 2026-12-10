import { accessor } from "../core/signal";
import { createContext, useContext } from "./context";
import { Host, HostNode, NeonNode } from "./hostTypes";
import { assetScope } from "./assetScope";
import { FontWeight, FontStyle } from "./style";

export interface FontFace {
	family: string;
	src: string;
	weight?: FontWeight | null;
	style?: FontStyle | null;
}

export class DeclaredFace {
	readonly family: string;
	readonly weight: int32;
	readonly italic: boolean;
	readonly src: string;
	readonly bytes: uint8[];

	constructor(family: string, weight: int32, italic: boolean, src: string, bytes: uint8[]) {
		this.family = family;
		this.weight = weight;
		this.italic = italic;
		this.src = src;
		this.bytes = bytes;
	}
}

export class FontFaceScope {
	readonly id: int32;
	readonly faces: DeclaredFace[];
	readonly parent: FontFaceScope | null;

	constructor(id: int32, faces: DeclaredFace[], parent: FontFaceScope | null) {
		this.id = id;
		this.faces = faces;
		this.parent = parent;
	}
}

export const fontFaceScope = createContext<FontFaceScope | null>(null);

let nextScope: int32 = 1;

export function fontWeightNumber(w: FontWeight | null): int32 {
	if (w === null || w === "normal") { return 400; }
	if (w === "bold") { return 700; }
	return parseInt(w as string) as int32;
}

export function declaringScope(scope: FontFaceScope | null, family: string): FontFaceScope | null {
	let at = scope;
	while (at !== null) {
		const here = at as FontFaceScope;
		for (const face of here.faces) {
			if (face.family === family) { return here; }
		}
		at = here.parent;
	}
	return null;
}

function faceName(family: string, weight: int32, italic: boolean): string {
	return `face "${family}" ${weight} ${italic ? "italic" : "normal"}`;
}

function declare(read: (path: string) => Vec<uint8>, faces: FontFace[]): DeclaredFace[] {
	const declared: DeclaredFace[] = [];
	for (const face of faces) {
		const family = face.family;
		if (family.trim().length === 0) { throw new Error("FontFaces: a face has an empty family"); }
		if (family.indexOf(",") >= 0 || family.indexOf("\"") >= 0 || family.indexOf("'") >= 0 || family.indexOf("\u001f") >= 0) {
			throw new Error(`FontFaces: family "${family}" has a comma or a quote, which a fontFamily list cannot name`);
		}
		const weight = fontWeightNumber(face.weight ?? null);
		const italic = (face.style ?? null) === "italic";
		const name = faceName(family, weight, italic);
		for (const seen of declared) {
			if (seen.family === family && seen.weight === weight && seen.italic === italic) {
				throw new Error(`FontFaces: ${name} is declared twice`);
			}
		}
		let bytes: uint8[] = [];
		try {
			bytes = [...read(face.src)];
		} catch (error) {
			throw new Error(`FontFaces: ${name}: src "${face.src}" cannot be read: ${error.message}`);
		}
		declared.push(new DeclaredFace(family, weight, italic, face.src, bytes));
	}
	return declared;
}

export function FontFaces(props: { faces: FontFace[]; children?: NeonNode | null }): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = new FontFaceScope(nextScope, declare(useContext(assetScope), props.faces), useContext(fontFaceScope));
		nextScope = nextScope + 1;
		const kids = props.children;
		fontFaceScope.provider({
			value: accessor((): FontFaceScope | null => scope),
			children: kids === null ? (h: Host, p: HostNode, b: HostNode | null): void => {} : kids as NeonNode,
		})(host, parent, before);
	};
}
