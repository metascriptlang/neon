import { accessor } from "../core/signal";
import { createRenderEffect } from "../core/effect";
import { createAsyncMemo } from "../core/memo";
import { Cleanup } from "../core/types";
import { createContext, useContext } from "./context";
import { Host, HostNode, NeonNode } from "./hostTypes";
import { AssetUrl, assetUrlScope } from "./assetScope";
import { FontFace, FaceRequest, faceRequests, unreadable } from "./fontFace";
import { LoadState } from "../../../void/src/loader/load";
when (!emcc) {
	import { finishLoad, loadFile, releaseFile, resolvedUrl } from "../../../void/src/loader/file";
	import { DeclaredFamilies, RegisterFace, declaredFamilies } from "./declaredFamilies";
}
when (neonSwiftUI && !testBuild) {
	import { LoadEntry } from "../../../void/src/loader/load";
	export type FaceFile = LoadEntry;
	// The file alone, unless the app has a <Void>: Void's fonts bring its GPU code along, which a watch cannot build.
	let loadFont: (url: string) => LoadEntry = (url: string): LoadEntry => loadFile(url);

	export function loadFontsWith(load: (url: string) => LoadEntry): void { loadFont = load; }
} else {
	import { FontFileEntry, loadFont } from "../../../void/src/void2d/fontLoad";
	export type FaceFile = FontFileEntry;
}

export interface DeclaredFace {
	request: FaceRequest;
	font: FaceFile;
}

export class FontFaceScope {
	readonly faces: DeclaredFace[];
	readonly parent: FontFaceScope | null;
	// The name Void's registry has each family under, once its files are in.
	registeredAs: Map<string, string> = new Map<string, string>();

	constructor(faces: DeclaredFace[], parent: FontFaceScope | null) {
		this.faces = faces;
		this.parent = parent;
	}
}

export const fontFaceScope = createContext<FontFaceScope | null>(null);

export function declaringScope(scope: FontFaceScope | null, family: string): FontFaceScope | null {
	let at = scope;
	while (at !== null) {
		const here = at as FontFaceScope;
		for (const face of here.faces) {
			if (face.request.family === family) { return here; }
		}
		at = here.parent;
	}
	return null;
}

export function familyKey(family: string, faces: DeclaredFace[]): string {
	return [family, ...faces.map((face: DeclaredFace): string => `${face.request.weight} ${face.request.italic} ${face.font.url}`)].join("\u001f");
}

when (!emcc) {
	// One name for every scope that declares the family with the same files, as Void's registry has it (platform/void/fontFaces.ms).
	const platformNames: Map<string, string> = new Map<string, string>();

	function registerFamily(family: string, faces: DeclaredFace[], register: RegisterFace): string {
		const key = familyKey(family, faces);
		const known = platformNames.get(key);
		if (known !== null) { return known; }
		const name = `${family} ${platformNames.size}`;
		for (const face of faces) {
			const file = loadFile(face.font.url);
			try {
				finishLoad(file);
				register(name, face.request.weight, face.request.italic, file.bytes());
			} catch (error) {
				throw new Error(unreadable(face.request, error.message));
			} finally { releaseFile(file); }
		}
		platformNames.set(key, name);
		return name;
	}

	async function afterFaces(faces: DeclaredFace[], then: () => void): Promise<void> {
		for (const face of faces) {
			try { await face.font.loaded; } catch (error) {}
		}
		then();
	}

	function familiesOf(scope: FontFaceScope): DeclaredFamilies {
		const facesOf = (family: string, state: LoadState): DeclaredFace[] => {
			const owner = declaringScope(scope, family);
			if (owner === null) { return []; }
			return owner.faces.filter((face: DeclaredFace): boolean => face.request.family === family && face.font.loadState() === state);
		};
		return {
			nameOf: (family: string, register: RegisterFace): string | null => {
				if (declaringScope(scope, family) === null) { return null; }
				const ready = facesOf(family, LoadState.Ready);
				if (ready.length === 0 || facesOf(family, LoadState.Pending).length > 0) { return ""; }
				return registerFamily(family, ready, register);
			},
			whenIn: (family: string, then: () => void): void => {
				const pending = facesOf(family, LoadState.Pending);
				if (pending.length > 0) { const _waiting = afterFaces(pending, then); }
			},
		};
	}
}

// Void never unloads a font (void2d/fontLoad.ms), so a declaration keeps its hold. A file of this machine is read before
// the first text draws; a page and a server answer later.
function openFont(url: string): FaceFile {
	const font = loadFont(url);
	when (!emcc) {
		if (font.loadState() === LoadState.Pending && !resolvedUrl(url).startsWith("http")) {
			const file = loadFile(url);
			finishLoad(file);
			font.loadState();
			releaseFile(file);
		}
	}
	return font;
}

function declareFace(urlOf: AssetUrl, request: FaceRequest): DeclaredFace {
	try {
		const font = openFont(urlOf(request.src));
		if (font.loadState() === LoadState.Failed) { throw new Error(font.error); }
		return { request, font };
	} catch (error) {
		throw new Error(unreadable(request, error.message));
	}
}

export function declareFaces(urlOf: AssetUrl, requests: FaceRequest[], parent: FontFaceScope | null): FontFaceScope {
	return new FontFaceScope(requests.map((request: FaceRequest): DeclaredFace => declareFace(urlOf, request)), parent);
}

export function pendingFaces(scope: FontFaceScope): DeclaredFace[] {
	return scope.faces.filter((face: DeclaredFace): boolean => face.font.loadState() === LoadState.Pending);
}

export async function faceArrived(face: DeclaredFace): Promise<boolean> {
	try {
		await face.font.loaded;
	} catch (error) {
		throw new Error(unreadable(face.request, face.font.error));
	}
	return true;
}

// Its text draws meanwhile in the font behind it (CSS font-display: swap), so what waits is this effect alone: a Loading
// above shows its fallback, and a face that fails reaches an Errored.
function awaitFace(face: DeclaredFace): void {
	const arrived = createAsyncMemo<boolean>((prev: boolean | null): Promise<boolean> => faceArrived(face));
	createRenderEffect<boolean>((prev: boolean | null): boolean => arrived(), (value: boolean, prev: boolean | null): Cleanup | null => null);
}

export function FontFaces(props: { faces: FontFace[]; children?: NeonNode | null }): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = declareFaces(useContext(assetUrlScope), faceRequests(props.faces), useContext(fontFaceScope));
		for (const face of pendingFaces(scope)) { awaitFace(face); }
		const kids = props.children;
		let content: NeonNode = kids === null ? (h: Host, p: HostNode, b: HostNode | null): void => {} : kids as NeonNode;
		when (!emcc) {
			const families = familiesOf(scope);
			content = declaredFamilies.provider({ value: accessor((): DeclaredFamilies | null => families), children: content });
		}
		fontFaceScope.provider({ value: accessor((): FontFaceScope | null => scope), children: content })(host, parent, before);
	};
}
