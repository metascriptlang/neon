import { accessor } from "../core/signal";
import { createContext, useContext } from "./context";
import { Host, HostNode, NeonNode } from "./hostTypes";
import { assetScope } from "./assetScope";
import { FontFace, FaceRequest, faceName, faceRequests } from "./fontFace";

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

export function declareFaces(read: (path: string) => Vec<uint8>, requests: FaceRequest[], parent: FontFaceScope | null): FontFaceScope {
	const declared: DeclaredFace[] = [];
	for (const request of requests) {
		let bytes: uint8[] = [];
		try {
			bytes = [...read(request.src)];
		} catch (error) {
			throw new Error(`FontFaces: ${faceName(request.family, request.weight, request.italic)}: src "${request.src}" cannot be read: ${error.message}`);
		}
		declared.push(new DeclaredFace(request.family, request.weight, request.italic, request.src, bytes));
	}
	const scope = new FontFaceScope(nextScope, declared, parent);
	nextScope = nextScope + 1;
	return scope;
}

export function FontFaces(props: { faces: FontFace[]; children?: NeonNode | null }): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = declareFaces(useContext(assetScope), faceRequests(props.faces), useContext(fontFaceScope));
		const kids = props.children;
		fontFaceScope.provider({
			value: accessor((): FontFaceScope | null => scope),
			children: kids === null ? (h: Host, p: HostNode, b: HostNode | null): void => {} : kids as NeonNode,
		})(host, parent, before);
	};
}
