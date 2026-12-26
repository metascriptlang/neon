import { frameNow } from "../animation/frame";
import { TrackRoute } from "./route";

export struct MotionSettle {
	settleAt: float64;
	endless: int32;
	tracks: TrackRoute[];
}

class LiveMotion {
	end: () => float64 | null;
	routes: () => TrackRoute[];

	constructor(end: () => float64 | null, routes: () => TrackRoute[]) {
		this.end = end;
		this.routes = routes;
	}
}

let live: LiveMotion[] = [];

export function settleTracks(end: () => float64 | null, routes: () => TrackRoute[]): () => void {
	const entry = new LiveMotion(end, routes);
	live.push(entry);
	return (): void => {
		live = live.filter((other: LiveMotion): boolean => other !== entry);
	};
}

// A motion that is neither a player nor an AnimatedValue (a host's scroll momentum): its end, null once it stopped,
// Infinity while it cannot tell. It names no track.
export function settleMotion(end: () => float64 | null): () => void {
	return settleTracks(end, (): TrackRoute[] => []);
}

export function motionSettle(): MotionSettle {
	const now = frameNow();
	let settleAt = now;
	let endless: int32 = 0;
	const tracks: TrackRoute[] = [];
	for (const entry of live.slice(0)) {
		const end = entry.end();
		if (end !== null) {
			if (end === Infinity) {
				endless += 1;
			} else {
				settleAt = Math.max(settleAt, end);
			}
		}
		for (const track of entry.routes()) {
			tracks.push(track);
		}
	}
	return { settleAt, endless, tracks };
}
