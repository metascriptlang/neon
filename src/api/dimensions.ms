import { Accessor, Signal, accessor, createSignal } from "../core/signal";
import { flush } from "../core/runtime";
import { useMainWindowDimensions } from "../render/environment";
import { numberSignals, setNumbers } from "../render/hostSignals";
import { EventSubscription, onChange } from "./subscription";

when (js && !server) {
	import { onPageResize, pageRatio, screenHeight, screenWidth } from "../platform/browser/environment";
} else when (((ios && !neonSwiftUI) || macos) && !raiser && !server && !testBuild) {
	@compile("../platform/apple/screen.m", "-fobjc-arc");
	when (macos) { @passL("-framework AppKit"); }
	import { neonScreenScale, neonScreenWidth, neonScreenHeight } from "../platform/apple/screen.h";
}

export interface ScaledSize {
	width: number;
	height: number;
	scale: number;
	fontScale: number;
}

export interface DimensionsChange {
	window: ScaledSize;
	screen: ScaledSize;
}

export type DimensionsKey = "window" | "screen";

const [fontScale, setFontScale] = createSignal<number>(1);
let displaySignals: Signal<number>[] | null = null;

function displayNow(): Signal<number>[] {
	const held = displaySignals;
	if (held !== null) { return held; }
	when (js && !server) {
		const made = numberSignals([pageRatio(), screenWidth(), screenHeight()]);
		onPageResize((): void => {
			publishScale(pageRatio(), 1);
			publishScreen(screenWidth(), screenHeight());
		});
	} else when (((ios && !neonSwiftUI) || macos) && !raiser && !server && !testBuild) {
		const made = numberSignals([neonScreenScale(), neonScreenWidth(), neonScreenHeight()]);
	} else {
		const made = numberSignals([1, 0, 0]);
	}
	displaySignals = made;
	return made;
}

function pixelRatio(): number {
	return displayNow()[0].get();
}

export function publishScale(ratio: number, font: number): void {
	const now = displayNow();
	flush((): void => {
		now[0].set(ratio);
		setFontScale(font);
	});
}

export function publishScreen(width: number, height: number): void {
	const now = displayNow();
	flush((): void => { setNumbers(now.slice(1), [width, height]); });
}

export function usePixelRatio(): Accessor<number> {
	return accessor(pixelRatio);
}

export function useFontScale(): Accessor<number> {
	return fontScale;
}

function windowSize(): ScaledSize {
	const window = useMainWindowDimensions()();
	return {
		width: window.width,
		height: window.height,
		scale: pixelRatio(),
		fontScale: fontScale(),
	};
}

function screenSize(): ScaledSize {
	const window = useMainWindowDimensions()();
	const now = displayNow();
	const screenWide = now[1].get();
	const screenHigh = now[2].get();
	const width = screenWide > 0 ? screenWide : window.width;
	const height = screenHigh > 0 ? screenHigh : window.height;
	return { width, height, scale: pixelRatio(), fontScale: fontScale() };
}

const both: Accessor<DimensionsChange> = accessor((): DimensionsChange => ({
	window: windowSize(),
	screen: screenSize(),
}));

export class Dimensions {
	static get(dim: DimensionsKey): ScaledSize {
		return dim === "screen" ? screenSize() : windowSize();
	}

	static addEventListener(
		type: "change",
		handler: (change: DimensionsChange) => void,
	): EventSubscription {
		return onChange(both, handler);
	}
}
