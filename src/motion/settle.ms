import { frameNow } from "../animation/frame";
import { MotionBinding, MotionOptions, MotionPlayer } from "pulse/src/player";
import { TimeSourceKind } from "pulse/src/scroll";
import { AnimatedValue } from "pulse/src/value";
import { MotionRoute, TrackRoute } from "./route";

export struct MotionSettle {
	settleAt: float64;
	endless: int32;
	tracks: TrackRoute[];
}

function playerEnd(player: MotionPlayer, timed: boolean): float64 | null {
	if (!timed || player.disposed || player.paused) {
		return null;
	}
	return player.endTime();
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

function register(entry: LiveMotion): () => void {
	live.push(entry);
	return (): void => {
		live = live.filter((other: LiveMotion): boolean => other !== entry);
	};
}

export function settlePlayer(
	player: MotionPlayer,
	options: MotionOptions,
	bindings: MotionBinding[],
	routes: ((player: MotionPlayer) => TrackRoute[] | null),
): () => void {
	const timed = options.source.kind === TimeSourceKind.Time;
	return register(
		new LiveMotion(
			(): float64 | null => playerEnd(player, timed),
			(): TrackRoute[] =>
				routes(player) ?? bindings.map((binding: MotionBinding): TrackRoute => unhanded(binding.slot, binding.property)),
		),
	);
}

function valueEnd(value: AnimatedValue): float64 | null {
	return value.disposed || !value.isAnimating() ? null : value.endTime();
}

export function settleValue(
	value: AnimatedValue,
	slot: string,
	property: string,
	route: (value: AnimatedValue) => TrackRoute | null,
): () => void {
	return register(
		new LiveMotion(
			(): float64 | null => valueEnd(value),
			(): TrackRoute[] => slot === "" ? [] : [route(value) ?? unhanded(slot, property)],
		),
	);
}

// A motion that is neither a player nor an AnimatedValue (a host's scroll momentum): its end, null once it stopped,
// Infinity while it cannot tell. It names no track.
export function settleMotion(end: () => float64 | null): () => void {
	return register(new LiveMotion(end, (): TrackRoute[] => []));
}

function unhanded(slot: string, property: string): TrackRoute {
	return { slot, property, route: MotionRoute.Evaluator, reason: "" };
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
