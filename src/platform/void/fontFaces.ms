import { DeclaredFace, FontFaceScope, declaringScope } from "../../render/fontFaces";
import { AreaFace } from "./areaFace";
import { LoadState } from "../../../../void/src/loader/load";
import { FontFileEntry } from "../../../../void/src/void2d/fontLoad";
import { FontId, FontError, FontStyle as FaceStyle, SizeAdjust, resolveFont, registerFace } from "../../../../void/src/void2d/font";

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
	const key = [family, ...faces.map((face: DeclaredFace): string => `${face.request.weight} ${face.request.italic} ${face.font.url}`)].join("\u001f");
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
export function awaitedFont(scope: FontFaceScope | null, families: string): FontFileEntry | null {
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
	const name = scopedFamilies(scope, `"${family}"`);
	if (name === null) { throw new Error(`void host: the file of font family "${family}" has not arrived`); }
	const got = familyFont(name, 400, false);
	if (!got.ok) { throw new Error(`void host: font family "${family}" has no registered face (${got.error.toString()})`); }
	return { font: got.value, family: name };
}
