import { MotionBinding, MotionOptions, MotionPlayer } from "pulse/src/player";
import { TimeSourceKind } from "pulse/src/scroll";
import { AnimatedValue } from "pulse/src/value";
import { MotionRoute, TrackRoute } from "./route";
import { settleTracks } from "./settle";

function playerEnd(player: MotionPlayer, timed: boolean): float64 | null {
	if (!timed || player.disposed || player.paused) {
		return null;
	}
	return player.endTime();
}

export function settlePlayer(
	player: MotionPlayer,
	options: MotionOptions,
	bindings: MotionBinding[],
	routes: ((player: MotionPlayer) => TrackRoute[] | null),
): () => void {
	const timed = options.source.kind === TimeSourceKind.Time;
	return settleTracks(
		(): float64 | null => playerEnd(player, timed),
		(): TrackRoute[] =>
			routes(player) ?? bindings.map((binding: MotionBinding): TrackRoute => unhanded(binding.slot, binding.property)),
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
	return settleTracks(
		(): float64 | null => valueEnd(value),
		(): TrackRoute[] => slot === "" ? [] : [route(value) ?? unhanded(slot, property)],
	);
}

function unhanded(slot: string, property: string): TrackRoute {
	return { slot, property, route: MotionRoute.Evaluator, reason: "" };
}
