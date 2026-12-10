import { FontFaceScope, declaringScope } from "../../render/fontFaces";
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

const realized: Set<FontFaceScope> = new Set<FontFaceScope>();

function scopedFamily(family: string, scope: FontFaceScope): string {
	return `${family}\u001f${scope.id}`;
}

export function realizeFaces(scope: FontFaceScope | null): void {
	let at = scope;
	while (at !== null) {
		const here = at as FontFaceScope;
		if (realized.has(here)) { return; }
		for (const face of here.faces) {
			const held = registerFaceBytes(`${face.src}\u001f${here.id}`, face.bytes, scopedFamily(face.family, here), face.weight,
				face.italic ? FaceStyle.Italic : FaceStyle.Normal);
			if (!held.ok) {
				throw new Error(`FontFaces: face "${face.family}" ${face.weight} ${face.italic ? "italic" : "normal"}: src "${face.src}" is not a font void can read (${held.error.toString()})`);
			}
		}
		realized.add(here);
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
			parts.push(`"${scopedFamily(name, owner as FontFaceScope)}"`);
			declared = true;
		}
	}
	return declared ? parts.join(",") : families;
}
