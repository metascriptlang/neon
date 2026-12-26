when (js) {
	import { Accessor, Signal, accessor } from "../core/signal";
	import { flush } from "../core/runtime";
	import { numberSignals, setNumbers } from "../render/hostSignals";

	when (!server) {
		import { onPageScroll, pageScroll } from "../platform/browser/environment";
	}

	export interface ScrollPosition {
		x: number;
		y: number;
	}

	let scrollSignals: Signal<number>[] | null = null;

	function scrollNow(): Signal<number>[] {
		const held = scrollSignals;
		if (held !== null) { return held; }
		when (server) {
			const made = numberSignals([0, 0, 0, 0]);
		} else {
			const made = numberSignals(pageScroll());
			onPageScroll((): void => {
				const now = pageScroll();
				publishPageScroll(now[0], now[1], now[2], now[3]);
			});
		}
		scrollSignals = made;
		return made;
	}

	export function useWindowScrollPosition(): Accessor<ScrollPosition> {
		return accessor((): ScrollPosition => ({ x: scrollNow()[0].get(), y: scrollNow()[1].get() }));
	}

	export function useWindowScrollRange(): Accessor<ScrollPosition> {
		return accessor((): ScrollPosition => ({ x: scrollNow()[2].get(), y: scrollNow()[3].get() }));
	}

	export function publishPageScroll(x: number, y: number, maxX: number, maxY: number): void {
		const now = scrollNow();
		flush((): void => { setNumbers(now, [x, y, maxX, maxY]); });
	}
}
