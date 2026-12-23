import { accessor } from "../core/signal";
import { createContext, useContext } from "./context";
import { Host, HostNode, NeonNode } from "./hostTypes";
import { AssetRead, AssetUrl, assetScope, assetUrlScope } from "./assetScope";
import { FontFace, FaceRequest, faceName, faceRequests } from "./fontFace";

export class DeclaredFace {
	readonly family: string;
	readonly weight: int32;
	readonly italic: boolean;
	readonly src: string;
	readonly url: string;
	readonly bytes: uint8[];

	constructor(family: string, weight: int32, italic: boolean, src: string, url: string, bytes: uint8[]) {
		this.family = family;
		this.weight = weight;
		this.italic = italic;
		this.src = src;
		this.url = url;
		this.bytes = bytes;
	}
}

export class FontFaceScope {
	readonly faces: DeclaredFace[];
	readonly parent: FontFaceScope | null;
	registeredAs: Map<string, string> | null = null;

	constructor(faces: DeclaredFace[], parent: FontFaceScope | null) {
		this.faces = faces;
		this.parent = parent;
	}
}

export const fontFaceScope = createContext<FontFaceScope | null>(null);

const files: Map<string, uint8[]> = new Map<string, uint8[]>();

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

function bytesOf(url: string, src: string, read: AssetRead): uint8[] {
	const known = files.get(url);
	if (known !== null) { return known; }
	const bytes: uint8[] = [...read(src)];
	files.set(url, bytes);
	return bytes;
}

export function declareFaces(read: AssetRead, urlOf: AssetUrl, requests: FaceRequest[], parent: FontFaceScope | null): FontFaceScope {
	const declared: DeclaredFace[] = [];
	for (const request of requests) {
		let url = "";
		let bytes: uint8[] = [];
		try {
			url = urlOf(request.src);
			bytes = bytesOf(url, request.src, read);
		} catch (error) {
			throw new Error(`FontFaces: ${faceName(request.family, request.weight, request.italic)}: src "${request.src}" cannot be read: ${error.message}`);
		}
		declared.push(new DeclaredFace(request.family, request.weight, request.italic, request.src, url, bytes));
	}
	return new FontFaceScope(declared, parent);
}

export function FontFaces(props: { faces: FontFace[]; children?: NeonNode | null }): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = declareFaces(useContext(assetScope), useContext(assetUrlScope), faceRequests(props.faces), useContext(fontFaceScope));
		const kids = props.children;
		fontFaceScope.provider({
			value: accessor((): FontFaceScope | null => scope),
			children: kids === null ? (h: Host, p: HostNode, b: HostNode | null): void => {} : kids as NeonNode,
		})(host, parent, before);
	};
}
