import { DeclaredFace, FontFaceScope, declaringScope } from "../../render/fontFaces";
import { AreaFace } from "./areaFace";
import { FontId, FontError, FontStyle as FaceStyle, SizeAdjust, resolveFont, registerFaceBytes } from "../../../../void/src/void2d/font";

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
	const key = [family, ...faces.map((face: DeclaredFace): string => `${face.weight} ${face.italic} ${face.url}`)].join("\u001f");
	const known = familyIds.get(key);
	if (known !== null) { return `${family}\u001f${known}`; }
	const id = familyIds.size as int32;
	const name = `${family}\u001f${id}`;
	for (const face of faces) {
		const held = registerFaceBytes(`${face.url}\u001fface`, face.bytes, name, face.weight, face.italic ? FaceStyle.Italic : FaceStyle.Normal);
		if (!held.ok) {
			throw new Error(`FontFaces: face "${family}" ${face.weight} ${face.italic ? "italic" : "normal"}: src "${face.src}" is not a font void can read (${held.error.toString()})`);
		}
	}
	familyIds.set(key, id);
	return name;
}

export function realizeFaces(scope: FontFaceScope | null): void {
	let at = scope;
	while (at !== null) {
		const here = at as FontFaceScope;
		if (here.registeredAs !== null) { return; }
		const names: Map<string, string> = new Map<string, string>();
		for (const face of here.faces) {
			if (names.has(face.family)) { continue; }
			names.set(face.family, registeredFamily(face.family, here.faces.filter((other: DeclaredFace): boolean => other.family === face.family)));
		}
		here.registeredAs = names;
		at = here.parent;
	}
}

export function scopedFamilies(scope: FontFaceScope | null, families: string): string {
	if (scope === null) { return families; }
	const parts: string[] = [];
	let declared = false;
	for (const part of families.split(",")) {
		const name = familyName(families, part);
		const owner = declaringScope(scope, name);
		if (owner === null) {
			parts.push(part);
		} else {
			realizeFaces(owner);
			const names = (owner as FontFaceScope).registeredAs as Map<string, string>;
			parts.push(`"${names.get(name) as string}"`);
			declared = true;
		}
	}
	return declared ? parts.join(",") : families;
}

export function faceOfFamily(scope: FontFaceScope, family: string): AreaFace {
	const name = scopedFamilies(scope, `"${family}"`);
	const got = familyFont(name, 400, false);
	if (!got.ok) { throw new Error(`void host: font family "${family}" has no registered face (${got.error.toString()})`); }
	return { font: got.value, family: name };
}
