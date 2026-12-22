import { Context, createContext } from "../../render/context";
import { AreaLayer, LayerAnchor } from "../../render/voidAreaHandle";
import { AreaImage } from "./areaImage";
import { RenderTarget } from "../../../../void/src/gpu/target";
import { FontId, DEFAULT_FONT } from "../../../../void/src/void2d/font";

export interface AreaFace {
	font: FontId;
	family: string | null;
}

export interface AreaTarget {
	target: RenderTarget;
	drawers: AreaLayer[];
}

let faceContext: Context<AreaFace> | null = null;

export function getAreaFaceContext(): Context<AreaFace> {
	const existing = faceContext;
	if (existing !== null) { return existing; }
	const context = createContext<AreaFace>({ font: DEFAULT_FONT, family: null });
	faceContext = context;
	return context;
}

let targetContext: Context<AreaTarget | null> | null = null;

export function getAreaTargetContext(): Context<AreaTarget | null> {
	const existing = targetContext;
	if (existing !== null) { return existing; }
	const context = createContext<AreaTarget | null>(null);
	targetContext = context;
	return context;
}

// Makes the image a scene shows itself through in a nested <Void>; null where a scene draws over the window's own pass.
export type ImageMaker = (anchor: LayerAnchor) => AreaImage;

let imageContext: Context<ImageMaker | null> | null = null;

export function getAreaImageContext(): Context<ImageMaker | null> {
	const existing = imageContext;
	if (existing !== null) { return existing; }
	const context = createContext<ImageMaker | null>(null);
	imageContext = context;
	return context;
}
