import { mountGuest } from "../../../src/platform/raiser/guest";
import { Card, Promised, Ticker, Lingering, MissingImage, HeardImage, LoopingLayout, GridView, ScrollingStrip, jumpStrip, heardStripScroll, cleanupCount, imageErrorCount } from "./views";
import { NeonNode } from "../../../src/render/hostTypes";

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

export function gridView(root: int32): void {
	mountGuest(root, GridView);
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
