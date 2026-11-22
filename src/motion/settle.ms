import { frameNow } from "../animation/frame";
import { DecayConfig, createDecay } from "pulse/src/decay";
import { MotionBinding, MotionOptions, MotionPlayer } from "pulse/src/player";
import { Clock } from "pulse/src/clock";
import { TimeSourceKind } from "pulse/src/scroll";
import { createSpring } from "pulse/src/spring";
import { MotionPolicy } from "pulse/src/policy";
import { MotionTarget, Composition } from "pulse/src/target";
import { AnimatedValue, AnimationKind, AnimationSpec } from "pulse/src/value";
import { MotionRoute, TrackRoute } from "./route";

export struct MotionSettle {
	settleAt: float64;
	endless: int32;
	tracks: TrackRoute[];
}

const SPRING_STEP_MS: float64 = 50;
const SPRING_MAX_MS: float64 = 20000;

function springMs(spec: AnimationSpec, from: float64, carried: float64): float64 {
	const simulation = createSpring(spec.spring, from, spec.to, carried + spec.velocityPerSecond);
	let ms: float64 = 0;
	while (!simulation.isDone(ms) && ms < SPRING_MAX_MS) {
		ms += SPRING_STEP_MS;
	}
	return ms;
}

function decayMs(config: DecayConfig, from: float64, velocity: float64): float64 {
	return createDecay(config, from, velocity).endSeconds * 1000;
}

function specEnd(spec: AnimationSpec, from: float64, carried: float64, begin: float64): float64 {
	return match (spec.kind) {
		AnimationKind.Timing => begin + spec.durationMs,
		AnimationKind.Spring => begin + springMs(spec, from, carried),
		AnimationKind.Decay =>
			begin + decayMs(spec.decay, from, spec.velocityPerSecond),
		AnimationKind.Delay =>
			specEnd(spec.children[0], from, carried, begin + spec.durationMs),
		AnimationKind.Sequence => sequenceEnd(spec, from, carried, begin),
		AnimationKind.Repeat => repeatEnd(spec, from, carried, begin),
	};
}

function targetOf(spec: AnimationSpec): float64 {
	if (spec.kind === AnimationKind.Sequence) {
		return targetOf(spec.children[spec.children.length - 1]);
	}
	return spec.kind === AnimationKind.Delay || spec.kind === AnimationKind.Repeat
		? targetOf(spec.children[0])
		: spec.to;
}

function sequenceEnd(spec: AnimationSpec, from: float64, carried: float64, begin: float64): float64 {
	let at = begin;
	let value = from;
	let velocity = carried;
	for (const child of spec.children) {
		at = specEnd(child, value, velocity, at);
		value = targetOf(child);
		velocity = 0;
	}
	return at;
}

function repeatEnd(spec: AnimationSpec, from: float64, carried: float64, begin: float64): float64 {
	if (spec.count <= 0) {
		return Infinity;
	}
	const child = spec.children[0];
	const forward = specEnd(child, from, carried, begin) - begin;
	const back = spec.reverse
		? specEnd({ ...child, to: from }, targetOf(child), 0, begin) - begin
		: forward;
	const backs = spec.reverse ? Math.floor(spec.count / 2) : 0;
	return begin + forward * (spec.count - backs) + back * backs;
}

export class SettledValue extends AnimatedValue {
	private settleSpec: AnimationSpec | null = null;
	private settleFrom: float64 = 0;
	private settleCarried: float64 = 0;
	private settleBegin: float64 = 0;

	constructor(
		value: float64,
		clock: Clock,
		policy: MotionPolicy,
		target: MotionTarget | null = null,
		composition: Composition = Composition.Replace,
	) {
		super(value, clock, policy, target, composition);
	}

	animate(spec: AnimationSpec, onEnd: ((finished: boolean) => void) | null = null): void {
		this.settleFrom = this.get();
		this.settleCarried = this.velocity();
		this.settleBegin = frameNow();
		this.settleSpec = spec;
		super.animate(spec, onEnd);
	}

	endAt(): float64 | null {
		const spec = this.settleSpec;
		if (spec === null || this.disposed || !this.isAnimating()) {
			return null;
		}
		return specEnd(spec, this.settleFrom, this.settleCarried, this.settleBegin);
	}
}

function playerEnd(player: MotionPlayer, endlessRepeat: boolean): float64 | null {
	if (player.disposed || player.paused) {
		return null;
	}
	player.totalTime;
	const at = player.rawTime;
	const scale = player.timeScale;
	const left = scale > 0 ? player.totalDuration - at : at;
	if (left <= 0) {
		return null;
	}
	return scale > 0 && endlessRepeat ? Infinity : frameNow() + left / Math.abs(scale);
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
			(): float64 | null => timed ? playerEnd(player, options.repeat < 0) : null,
			(): TrackRoute[] =>
				routes(player) ?? bindings.map((binding: MotionBinding): TrackRoute => unhanded(binding.slot, binding.property)),
		),
	);
}

export function settleValue(
	value: SettledValue,
	slot: string,
	property: string,
	route: (value: AnimatedValue) => TrackRoute | null,
): () => void {
	return register(
		new LiveMotion(
			(): float64 | null => value.endAt(),
			(): TrackRoute[] => slot === "" ? [] : [route(value) ?? unhanded(slot, property)],
		),
	);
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
