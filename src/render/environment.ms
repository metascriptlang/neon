import { Accessor, Signal, accessor, createSignal } from "../core/signal";
import { flush, getOwner } from "../core/runtime";
import { createContext, setContext, useContext } from "./context";
import { numberSignals, setNumbers } from "./hostSignals";

when (js && !server) {
	import { onPageResize, pageHeight, pageInsets, pageWidth, watchPageScheme } from "../platform/browser/environment";
}

export type ColorScheme = "light" | "dark";

export interface WindowDimensions {
	width: number;
	height: number;
}

export interface KeyboardMetrics {
	visible: boolean;
	height: number;
}

let windowSignals: Signal<number>[] | null = null;
let darkSignal: Signal<boolean> | null = null;
let insetSignals: Signal<number>[] | null = null;
const [keyboardHeight, setKeyboardHeight] = createSignal<number>(0);

const rootWindow = createContext<Accessor<WindowDimensions> | null>(null);

when (server) {
	const renderWindow = createContext<WindowDimensions | null>(null);
}

function windowNow(): Signal<number>[] {
	const held = windowSignals;
	if (held !== null) { return held; }
	when (js && !server) {
		const made = numberSignals([pageWidth(), pageHeight()]);
		onPageResize((): void => { publishWindow(pageWidth(), pageHeight()); });
	} else {
		const made = numberSignals([0, 0]);
	}
	windowSignals = made;
	return made;
}

function readWindow(): WindowDimensions {
	const now = windowNow();
	return { width: now[0].get(), height: now[1].get() };
}

function darkNow(): Signal<boolean> {
	const held = darkSignal;
	if (held !== null) { return held; }
	when (js && !server) {
		const made = new Signal<boolean>(watchPageScheme((dark: boolean): void => { publishColorScheme(dark ? "dark" : "light"); }));
	} else {
		const made = new Signal<boolean>(false);
	}
	darkSignal = made;
	return made;
}

export function useWindowDimensions(): Accessor<WindowDimensions> {
	const root = getOwner() === null ? null : useContext(rootWindow);
	if (root !== null) { return root as Accessor<WindowDimensions>; }
	return useMainWindowDimensions();
}

export function publishRootWindow(size: Accessor<WindowDimensions>): void {
	setContext<Accessor<WindowDimensions> | null>(rootWindow, size);
}

export function useMainWindowDimensions(): Accessor<WindowDimensions> {
	when (server) {
		const published = getOwner() === null ? null : useContext(renderWindow);
		if (published !== null) {
			const size = published as WindowDimensions;
			return accessor((): WindowDimensions => size);
		}
		return accessor((): WindowDimensions => {
			if (getOwner() !== null && useContext(renderWindow) !== null) {
				throw new Error("useWindowDimensions() was called outside the render that published this request's window, so it reads the process-wide window; call it inside the component");
			}
			return readWindow();
		});
	}
	return accessor(readWindow);
}

export function mediaWidth(): number {
	return useWindowDimensions()().width;
}

export function useColorScheme(): Accessor<ColorScheme> {
	return accessor((): ColorScheme => darkNow().get() ? "dark" : "light");
}

export function useKeyboard(): Accessor<KeyboardMetrics> {
	return accessor((): KeyboardMetrics => ({ visible: keyboardHeight() > 0, height: keyboardHeight() }));
}

export { isServer, asServer } from "../core/runtime";

export function publishWindow(width: number, height: number): void {
	when (server) {
		if (getOwner() !== null) {
			setContext<WindowDimensions | null>(renderWindow, { width: width, height: height });
			return;
		}
	}
	const now = windowNow();
	flush((): void => { setNumbers(now, [width, height]); });
}

export function publishKeyboard(height: number): void {
	flush((): void => {
		if (keyboardHeight() !== height) { setKeyboardHeight(height); }
	});
}

export function publishColorScheme(scheme: ColorScheme): void {
	const now = darkNow();
	flush((): void => { now.set(scheme === "dark"); });
}

// How far the unsafe areas (status bar, notch, home indicator) reach into the
// root a host renders into, per edge.
export interface EdgeInsets {
	top: number;
	right: number;
	bottom: number;
	left: number;
}

function insetsNow(): Signal<number>[] {
	const held = insetSignals;
	if (held !== null) { return held; }
	when (js && !server) {
		const made = numberSignals(pageInsets());
		onPageResize((): void => {
			const now = pageInsets();
			publishSafeArea(now[0], now[1], now[2], now[3]);
		});
	} else {
		const made = numberSignals([0, 0, 0, 0]);
	}
	insetSignals = made;
	return made;
}

export function useSafeAreaInsets(): Accessor<EdgeInsets> {
	return accessor((): EdgeInsets => {
		const now = insetsNow();
		return { top: now[0].get(), right: now[1].get(), bottom: now[2].get(), left: now[3].get() };
	});
}

export function publishSafeArea(top: number, right: number, bottom: number, left: number): void {
	const now = insetsNow();
	flush((): void => { setNumbers(now, [top, right, bottom, left]); });
}
