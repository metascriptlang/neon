// The images on screen still loading or decoding, for a host that waits on them before it moves a held clock or takes
// a picture, as Exact's waitForImages does (Agent.swift). Each host counts its own: the Void host the Images whose
// onLoad or onError has not fired yet and the nodes a late font is still to redraw (Exact host/web-js/agent.js awaits
// document.fonts.ready beside them @13baecf13), the native host the fetches in flight.
let counters: (() => int32)[] = [];

export function countImageLoads(count: () => int32): () => void {
	counters.push(count);
	return (): void => { counters = counters.filter((other: () => int32): boolean => other !== count); };
}

export function imagesLoading(): int32 {
	let total: int32 = 0;
	for (const count of counters) { total += count(); }
	return total;
}
