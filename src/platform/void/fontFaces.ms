import { createSignal } from "../../core/signal";
import { onCleanup } from "../../core/cleanup";
import { flush } from "../../core/runtime";
import { countImageLoads } from "../../render/imageLoads";
import { DeclaredFace, FaceFile, FontFaceScope, declaringScope, familyKey } from "../../render/fontFaces";
import { AreaFace, VOID_FACE } from "./areaFace";
import { LoadState } from "../../../../void/src/loader/load";
import { FontId, FontError, FontStyle as FaceStyle, SizeAdjust, resolveFont, registerFace } from "../../../../void/src/void2d/font";

when (neonSwiftUI && !testBuild) {
	import { LoadEntry } from "../../../../void/src/loader/load";
	import { loadFontsWith } from "../../render/fontFaceScope";
	import { loadFont } from "../../../../void/src/void2d/fontLoad";
	loadFontsWith((url: string): LoadEntry => loadFont(url));
}

function familyName(families: string, part: string): string {
	const name = part.trim();
	const quote = name.length > 0 ? name.charAt(0) : "";
	if (quote === "\"" || quote === "'") {
		if (name.length < 2 || name.charAt(name.length - 1) !== quote) {
			throw new Error(`void host: fontFamily "${families}" has an unclosed quote in ${name}`);
		}
		return name.substring(1, name.length - 1);
	}
	if (name.length === 0) { throw new Error(`void host: fontFamily "${families}" names an empty family`); }
	return name;
}

export function familyFont(
	families: string,
	weight: int32,
	italic: boolean,
	sizeAdjust: SizeAdjust = SizeAdjust.None,
): Result<FontId, FontError> {
	const names: string[] = [];
	for (const part of families.split(",")) { names.push(familyName(families, part)); }
	return resolveFont({
		family: names[0], weight, style: italic ? FaceStyle.Italic : FaceStyle.Normal, features: [], fallbacks: names.slice(1), sizeAdjust,
	});
}

const familyIds: Map<string, int32> = new Map<string, int32>();

// One name for every scope that declares the family with the same files, so a remount draws with the faces and glyphs Void already holds.
function registeredFamily(family: string, faces: DeclaredFace[]): string {
	const key = familyKey(family, faces);
	const known = familyIds.get(key);
	if (known !== null) { return `${family}\u001f${known}`; }
	const id = familyIds.size as int32;
	const name = `${family}\u001f${id}`;
	for (const face of faces) {
		registerFace(face.font.url, name, face.request.weight, face.request.italic ? FaceStyle.Italic : FaceStyle.Normal);
	}
	familyIds.set(key, id);
	return name;
}

// A family is named once all of its files are in, because Void keeps the first face a name, weight and slant resolved to.
function nameOf(scope: FontFaceScope, family: string): string | null {
	const known = scope.registeredAs.get(family);
	if (known !== null) { return known; }
	const faces = scope.faces.filter((face: DeclaredFace): boolean => face.request.family === family);
	if (faces.some((face: DeclaredFace): boolean => face.font.loadState() === LoadState.Pending)) { return null; }
	const ready = faces.filter((face: DeclaredFace): boolean => face.font.loadState() === LoadState.Ready);
	if (ready.length === 0) { return null; }
	const name = registeredFamily(family, ready);
	scope.registeredAs.set(family, name);
	return name;
}

// The family list as Void's registry names it, without a declared family whose files are not in; null when none is left.
export function scopedFamilies(scope: FontFaceScope | null, families: string): string | null {
	if (scope === null) { return families; }
	const parts: string[] = [];
	let declared = false;
	for (const part of families.split(",")) {
		const name = familyName(families, part);
		const owner = declaringScope(scope, name);
		if (owner === null) {
			parts.push(part);
		} else {
			const registered = nameOf(owner, name);
			if (registered !== null) { parts.push(`"${registered}"`); }
			declared = true;
		}
	}
	if (parts.length === 0) { return null; }
	return declared ? parts.join(",") : families;
}

// The first file a family list still waits for.
export function awaitedFont(scope: FontFaceScope | null, families: string): FaceFile | null {
	if (scope === null) { return null; }
	for (const part of families.split(",")) {
		const name = familyName(families, part);
		const owner = declaringScope(scope, name);
		if (owner === null || owner.registeredAs.has(name)) { continue; }
		for (const face of owner.faces) {
			if (face.request.family === name && face.font.loadState() === LoadState.Pending) { return face.font; }
		}
	}
	return null;
}

export function faceOfFamily(scope: FontFaceScope, family: string): AreaFace {
	const face: AreaFace = { ...VOID_FACE, family: `"${family}"`, declaredBy: scope };
	faceNow(face, VOID_FACE);
	return face;
}

// What text draws in at this moment: `behind` while the face's file is on its way, and for good if it failed.
export function faceNow(face: AreaFace | null, behind: AreaFace): AreaFace {
	if (face === null) { return behind; }
	const scope = face.declaredBy;
	if (scope === null) { return face; }
	const name = scopedFamilies(scope, face.family as string);
	if (name === null) { return behind; }
	const got = familyFont(name, 400, false);
	if (!got.ok) { throw new Error(`void host: font family ${face.family as string} has no registered face (${got.error.toString()})`); }
	face.font = got.value;
	face.family = name;
	face.declaredBy = null;
	return face;
}

export function awaitedFace(face: AreaFace | null): FaceFile | null {
	if (face === null || face.declaredBy === null) { return null; }
	return awaitedFont(face.declaredBy, face.family as string);
}

// For a component that draws its own text: a computation that hands it the file it waits for runs again once that is in.
export function fontArrivals(): (awaited: FaceFile | null) => void {
	const [arrivals, setArrivals] = createSignal<int32>(0);
	let awaits = false;
	let uncount: () => void = (): void => {};
	const runAgainAfter = async (font: FaceFile): Promise<void> => {
		awaits = true;
		uncount = countImageLoads((): int32 => 1);
		try { await font.loaded; } catch (e) {}
		awaits = false;
		uncount();
		setArrivals((count: int32): int32 => count + 1);
		flush();
	};
	onCleanup((): void => { uncount(); });
	return (awaited: FaceFile | null): void => {
		arrivals();
		if (awaited !== null && !awaits) { const _again = runAgainAfter(awaited); }
	};
}
