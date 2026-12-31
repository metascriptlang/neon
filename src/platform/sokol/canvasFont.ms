import { addFont, registerFace, registerFaceBytes, defaultFontBytes, FontStyle } from "../../../../void/src/void2d/font";
import { AreaFace, VOID_FACE } from "../void/areaFace";
import { familyFont } from "../void/host";
when (macos || ios || linux || windows) {
	import { setFaceResolver } from "../../../../void/src/void2d/font";
	import { systemFace } from "../ion/systemFace";
}

// The face a host's text draws in when it names none: `fontFamily`, else the file or bytes of `font`, else Void's own.
export function canvasFont(font: string | null, fontFamily: string | null, fontBytes: uint8[] | null, defaultBytes: uint8[] | null): Result<AreaFace, string> {
	when (macos || ios || linux || windows) { setFaceResolver(systemFace); }
	if (defaultBytes !== null) {
		const held = defaultFontBytes(defaultBytes as uint8[]);
		if (!held.ok) { return Result.err(`cannot load the default font from bytes: ${held.error.toString()}`); }
	}
	if (font === null && fontBytes !== null) { return Result.err("fontBytes needs font, the name its bytes are held under"); }
	if (font !== null) {
		if (fontBytes !== null) {
			const held = registerFaceBytes(font as string, fontBytes as uint8[], font as string, 400, FontStyle.Normal);
			if (!held.ok) { return Result.err(`cannot load the font ${font} from bytes: ${held.error.toString()}`); }
		} else {
			registerFace(font as string, font as string, 400, FontStyle.Normal);
		}
	}
	if (fontFamily === null && font === null) { return Result.ok(VOID_FACE); }
	const family = (fontFamily ?? font) as string;
	const loaded = fontFamily !== null ? familyFont(family, 400, false) : addFont(family);
	if (!loaded.ok) { return Result.err(`cannot load the font ${family}: ${loaded.error.toString()}`); }
	return Result.ok({ font: loaded.value, family, declaredBy: null });
}
