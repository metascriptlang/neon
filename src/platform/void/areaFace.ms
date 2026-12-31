import { Context, createContext } from "../../render/context";
import { FontFaceScope } from "../../render/fontFaceScope";
import { FontId, DEFAULT_FONT, DEFAULT_FONT_FAMILY } from "../../../../void/src/void2d/font";

// The font of the text that names no family, and the family it takes other weights and slants from.
export interface AreaFace {
	font: FontId;
	family: string | null;
	// Declares `family` until its file is in; faceNow (fontFaces.ms) then fills in the font and the registered name.
	declaredBy: FontFaceScope | null;
}

export const VOID_FACE: AreaFace = { font: DEFAULT_FONT, family: DEFAULT_FONT_FAMILY, declaredBy: null };

let faceContext: Context<AreaFace | null> | null = null;

export function getAreaFaceContext(): Context<AreaFace | null> {
	const existing = faceContext;
	if (existing !== null) { return existing; }
	const context = createContext<AreaFace | null>(null);
	faceContext = context;
	return context;
}
