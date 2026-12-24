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

let layouts: (() => void)[] = [];

export function layOutLoadsWith(layOut: () => void): () => void {
	layouts.push(layOut);
	return (): void => { layouts = layouts.filter((other: () => void): boolean => other !== layOut); };
}

// What has come counts until the layout that shows it, and a wait on a held clock has neither a frame to lay it out nor a
// timer to hear of it: this does both with none, as Exact settles its lists in its wait (host/web-js/agent.js @13baecf13),
// and answers what still loads.
export function settleImageLoads(): int32 {
	for (const layOut of layouts.slice(0)) { layOut(); }
	return imagesLoading();
}
