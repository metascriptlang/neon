import { Context, createContext } from "../../render/context";
import { AreaLayer, LayerAnchor } from "../../render/voidAreaHandle";
import { AreaImage } from "./areaImage";
import { RenderTarget } from "../../../../void/src/gpu/target";

export interface AreaTarget {
	target: RenderTarget;
	drawers: AreaLayer[];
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
