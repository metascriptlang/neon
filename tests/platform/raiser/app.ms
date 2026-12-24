import { mountGuest } from "../../../src/platform/raiser/guest";
import { Card, Promised, Ticker, Lingering, MissingImage, HeardImage, PointedView, LoopingLayout, GridView, ScrollingStrip, Sheet, jumpStrip, heardStripScroll, cleanupCount, imageErrorCount } from "./views";
import { WindowView } from "./windowView";
import { Listener } from "./listener";
import { NeonNode } from "../../../src/render/hostTypes";
import { AssetHolder, preloadAssets } from "../../../src/render/assetHolder";

export { raiserDispatch, raiserDispose } from "../../../src/platform/raiser/guest";

export function card(root: int32, title: string): void {
	mountGuest(root, (): NeonNode => Card(title));
}

export function promised(root: int32): void {
	mountGuest(root, Promised);
}

export function ticker(root: int32): void {
	mountGuest(root, Ticker);
}

export function lingering(root: int32): void {
	mountGuest(root, Lingering);
}

export function missingImage(root: int32): void {
	mountGuest(root, MissingImage);
}

export function loopingLayout(root: int32): void {
	mountGuest(root, LoopingLayout);
}

export function listener(root: int32): void {
	mountGuest(root, Listener);
}

export function windowView(root: int32): void {
	mountGuest(root, WindowView);
}

export function gridView(root: int32): void {
	mountGuest(root, GridView);
}

export function sheet(root: int32): void {
	mountGuest(root, Sheet);
}

export function pointedView(root: int32): void {
	mountGuest(root, PointedView);
}

export function heardImage(root: int32): void {
	mountGuest(root, HeardImage);
}

export function imageErrors(): int32 {
	return imageErrorCount();
}

export function cleanups(): int32 {
	return cleanupCount();
}

export function scrollingStrip(root: int32): void {
	mountGuest(root, ScrollingStrip);
}

export function jump(): number {
	return jumpStrip();
}

export function heardScroll(): number {
	return heardStripScroll();
}

let preloaded: AssetHolder | null = null;

export function preload(paths: string): void {
	preloaded = preloadAssets(paths.split(","));
}

export function preloadState(): string {
	const holder = preloaded as AssetHolder;
	return `${holder.ready() ? "ready" : "loading"} ${holder.failures().join(" ")}`;
}

export function releasePreload(): void {
	(preloaded as AssetHolder).release();
}
