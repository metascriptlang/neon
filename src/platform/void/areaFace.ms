import { Context, createContext } from "../../render/context";
import { FontId, DEFAULT_FONT } from "../../../../void/src/void2d/font";

const DEFAULT_FAMILY = "Inter";

// The font of the text that names no family, and the family it takes other weights and slants from.
export interface AreaFace {
	font: FontId;
	family: string | null;
}

export const VOID_FACE: AreaFace = { font: DEFAULT_FONT, family: DEFAULT_FAMILY };

let faceContext: Context<AreaFace | null> | null = null;

export function getAreaFaceContext(): Context<AreaFace | null> {
	const existing = faceContext;
	if (existing !== null) { return existing; }
	const context = createContext<AreaFace | null>(null);
	faceContext = context;
	return context;
}
