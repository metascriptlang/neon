import { nativeViewOf } from "../../src/platform/native/host";
import {
	motionCommit,
	motionDetach,
	motionHasAnimation,
	motionMediaMs,
	motionReattach,
	motionSampleLater,
	motionSampleNow,
	motionSamplesReady,
	motionSampledAtMs,
	motionSampledOpacity,
	motionSampledX,
} from "./harness.h";
import { createRoot, runWithOwner } from "../../src/core/owner";
import { getOwner } from "../../src/core/runtime";
import { Computation } from "../../src/core/types";
import { NeonNode } from "../../src/render/node";
import { HostNode } from "../../src/render/hostTypes";
import { Text, View, ViewHandle } from "../../src/components/primitives";
import { Image } from "../../src/components/image";
import { ManualFrames, frameNow, setFrameDriver, useManualFrames } from "../../src/animation/frame";
import { MotionSignals, neonClock, useAnimatedValue, useMotion } from "../../src/motion/neon";
import { NativeElementValue, NativeMotionPlayer } from "../../src/motion/native";
import { MotionRoute, TrackRoute } from "../../src/motion/route";
import { wakeFires } from "../../src/motion/wake";
import {
	LayerEngine,
	LayerProperty,
	LayerTiming,
	installLayerEngine,
	layerEngine,
} from "../../src/platform/native/layerEngine";
import { MotionDocument, MotionTrack, linearKeyframe } from "pulse/src/document";
import { MotionPlayer, motionOptions } from "pulse/src/player";
import { MotionPolicy } from "pulse/src/policy";
import { SpringSimulation, createSpring, position, springByStiffness } from "pulse/src/spring";
import { springDurationMs } from "pulse/src/progress";
import { spring } from "pulse/src/value";
import { CONFORMANCE_FRAME_MS } from "pulse/src/headless";
import { exit } from "std/process";

when (neonSwiftUI) {
	@compile("./harness.m", "-fobjc-arc -DNEON_SWIFTUI");
} else when (macos || ios) {
	@compile("./harness.m", "-fobjc-arc");
}

const HELD_STEPS: int32 = 32;
const LATE_STEPS: int32 = 12;
const HELD_WAIT_MS: float64 = 250;
const SECOND_SAMPLE_MS: float64 = 130;
const BLOCK_MS: float64 = 300;
const NEAR_END_MS: float64 = 40;
const AFTER_END_MS: float64 = 40;
const SETTLE_MS: float64 = 250;
const OPACITY_TOLERANCE: float64 = 0.01;
const TRANSLATE_TOLERANCE: float64 = 0.5;
const SPRING_TOLERANCE: float64 = 1;
const OPACITY_PROPERTY: int32 = 0;
const TRANSFORM_PROPERTY: int32 = 1;
const IDENTITY_TRANSFORM: float64[] = [1, 1, 0, 0, 0];
const pool: ViewHandle[] = [];

let failures: int32 = 0;
let checks: int32 = 0;
let started = false;
let holding = false;
let heldHands: int32 = 0;
let liveHands: int32 = 0;
let holds: int32 = 0;

enum Event {
	None,
	Detach,
	Dispose,
	DetachDispose,
	LateGroup,
	LateAttach,
	Earlier,
}

struct Lane {
	slot: string;
	property: string;
	view: int32;
	to: float64;
	group: int32;
}

// aheadMs: the release waits until the wall is that far ahead of the stepped clock; below zero it
// releases at once, with the wall behind by whatever the stepping ran past it.
struct Case {
	name: string;
	lanes: Lane[];
	durationMs: float64;
	repeat: int32;
	yoyo: boolean;
	aheadMs: float64;
	event: Event;
	spring: boolean;
}

struct Seen {
	value: float64;
	atMs: float64;
}

function expect(name: string, ok: boolean, detail: string): void {
	console.log(`${ok ? "ok  " : "FAIL"} ${name}: ${detail}`);
	checks += 1;
	if (!ok) { failures += 1; }
}

function counting(engine: LayerEngine): LayerEngine {
	const inner = engine.hold;
	if (inner === null) { throw new Error("release: this layer engine cannot hold a controlled clock"); }
	const hold = inner as (timeMs: float64 | null) => void;
	return {
		owns: engine.owns,
		write: engine.write,
		read: engine.read,
		animate: (node: HostNode, property: LayerProperty, keyTimes: float64[], values: float64[], timing: LayerTiming): void => {
			if (holding) { heldHands += 1; } else { liveHands += 1; }
			engine.animate(node, property, keyTimes, values, timing);
		},
		remove: engine.remove,
		hold: (timeMs: float64 | null): void => {
			holds += 1;
			holding = timeMs !== null;
			hold(timeMs);
		},
	};
}

function ramp(lane: Lane, durationMs: float64): MotionTrack {
	return {
		slot: lane.slot,
		property: lane.property,
		kind: linearKeyframe("a", 0, 0).value.kind,
		keyframes: [linearKeyframe("a", 0, 0), linearKeyframe("b", durationMs, lane.to)],
	};
}

function documentOf(lanes: Lane[], durationMs: float64): MotionDocument {
	return {
		version: 1,
		root: "main",
		clips: [{ id: "main", duration: durationMs, tracks: lanes.map((lane: Lane): MotionTrack => ramp(lane, durationMs)), placements: [], labels: [] }],
	};
}

function viewOf(index: int32): Ptr<void> {
	return nativeViewOf(pool[index].node);
}

function layerProperty(lane: Lane): int32 {
	return lane.property === "opacity" ? OPACITY_PROPERTY : TRANSFORM_PROPERTY;
}

function seen(lane: Lane): Seen {
	motionSampleNow(viewOf(lane.view));
	return {
		value: lane.property === "opacity" ? motionSampledOpacity(0) : motionSampledX(0),
		atMs: motionSampledAtMs(0),
	};
}

function resetPool(): void {
	const engine = layerEngine() as LayerEngine;
	for (const handle of pool) {
		engine.remove(handle.node, LayerProperty.Transform);
		engine.remove(handle.node, LayerProperty.Opacity);
		engine.write(handle.node, LayerProperty.Transform, IDENTITY_TRANSFORM);
		engine.write(handle.node, LayerProperty.Opacity, [1]);
	}
	motionCommit();
}

// One handed motion as the run reads it: the clock it reports, its predicted end and its routes.
struct Motion {
	time: () => float64;
	raw: () => float64;
	endTime: () => float64;
	routes: () => TrackRoute[];
}

class ReleaseRun {
	c: Case;
	done: () => void;
	frames: ManualFrames = new ManualFrames();
	motions: Motion[] = [];
	disposers: (() => void)[] = [];
	disposed: boolean[] = [];
	sim: SpringSimulation | null = null;
	startedAt: float64 = 0;
	totalMs: float64 = 0;
	detachedView: int32 = -1;
	deadView: int32 = -1;
	deadValue: float64[] = [];
	liveBefore: int32 = 0;
	liveExpected: int32 = 0;
	holdsAtRelease: int32 = 0;
	heldMs: float64[] = [];
	jumpMs: float64 = 0;
	delayMs: float64 = 0;
	anchorMs: float64 = 0;
	slackMs: float64 = 0;
	endWallMs: float64[] = [];
	maxEndMs: float64 = 0;
	released: Seen[] = [];
	heldFirst: Seen[] = [];

	constructor(c: Case, done: () => void) {
		this.c = c;
		this.done = done;
		if (c.spring) {
			this.sim = createSpring(springByStiffness(20, 4.5, 1), 0, c.lanes[0].to, 0);
			this.totalMs = springDurationMs(this.sim as SpringSimulation);
		} else {
			this.totalMs = c.durationMs * ((c.repeat + 1) as float64);
		}
	}

	get name(): string {
		return this.c.name;
	}

	get groups(): int32 {
		let most: int32 = 0;
		for (const lane of this.c.lanes) {
			if (lane.group + 1 > most) { most = lane.group + 1; }
		}
		return most;
	}

	laneIndexes(group: int32): int32[] {
		const out: int32[] = [];
		for (let i: int32 = 0; i < this.c.lanes.length; i += 1) {
			if (this.c.lanes[i].group === group) { out.push(i); }
		}
		return out;
	}

	dead(lane: Lane): boolean {
		return this.disposed[lane.group];
	}

	attached(lane: Lane): boolean {
		return this.detachedView !== lane.view;
	}

	progress(local: float64): float64 {
		const c = this.c;
		if (local >= this.totalMs) {
			return c.yoyo && (c.repeat + 1) % 2 === 0 ? 0 : 1;
		}
		const at = Math.max(local, 0);
		const leg = Math.floor(at / c.durationMs);
		const within = (at - leg * c.durationMs) / c.durationMs;
		return c.yoyo && leg % 2 === 1 ? 1 - within : within;
	}

	curve(lane: Lane, local: float64): float64 {
		const sim = this.sim;
		if (sim !== null) {
			return local >= this.totalMs ? lane.to : (sim as SpringSimulation).position(Math.max(local, 0));
		}
		return lane.to * this.progress(local);
	}

	slope(lane: Lane, local: float64): float64 {
		if (this.sim !== null) {
			return Math.abs(this.curve(lane, local + 1) - this.curve(lane, local - 1)) / 2;
		}
		return lane.to / this.c.durationMs;
	}

	tolerance(lane: Lane): float64 {
		if (this.c.spring) { return SPRING_TOLERANCE; }
		return lane.property === "opacity" ? OPACITY_TOLERANCE : TRANSLATE_TOLERANCE;
	}

	localAt(group: int32, atMs: float64): float64 {
		return this.heldMs[group] + this.jumpMs + Math.max(0, atMs - this.anchorMs - this.delayMs);
	}

	endValue(lane: Lane): float64 {
		return this.curve(lane, this.totalMs);
	}

	makeGroup(group: int32): void {
		const c = this.c;
		const lanes = this.laneIndexes(group).map((i: int32): Lane => c.lanes[i]);
		const signals = new MotionSignals();
		const slots: string[] = [];
		const owner = createRoot((dispose: () => void): Computation | null => {
			this.disposers.push(dispose);
			this.disposed.push(false);
			this.heldMs.push(0);
			this.endWallMs.push(0);
			for (const lane of lanes) {
				signals.number(lane.slot, lane.property, 0);
				if (!slots.includes(lane.slot)) {
					slots.push(lane.slot);
					signals.ref(lane.slot)(pool[lane.view]);
				}
			}
			return getOwner();
		});
		if (c.spring) {
			const lane = lanes[0];
			const made = runWithOwner(owner, (): NativeElementValue => {
				const [read, value] = useAnimatedValue(0, new MotionPolicy(), signals.target(lane.slot, lane.property));
				return value as NativeElementValue;
			});
			this.startedAt = this.frames.time;
			made.animate(spring(lane.to, springByStiffness(20, 4.5, 1)));
			this.motions.push({
				time: (): float64 => frameNow() - this.startedAt,
				raw: (): float64 => 0,
				endTime: (): float64 => made.endTime(),
				routes: (): TrackRoute[] => [made.route()],
			});
			return;
		}
		let options = motionOptions(neonClock());
		options.repeat = c.repeat;
		options.yoyo = c.yoyo;
		const made = runWithOwner(owner, (): MotionPlayer =>
			useMotion(documentOf(lanes, c.durationMs), signals.bindings, options));
		if (!(made instanceof NativeMotionPlayer)) { throw new Error("release: the player is not a native layer player"); }
		const player = made as NativeMotionPlayer;
		this.motions.push({
			time: (): float64 => player.totalTime,
			raw: (): float64 => player.rawTime,
			endTime: (): float64 => player.endTime(),
			routes: (): TrackRoute[] => player.routes(),
		});
	}

	start(): void {
		resetPool();
		const c = this.c;
		this.frames = useManualFrames();
		this.frames.time = performance.now();
		const late = c.event === Event.LateGroup || c.event === Event.LateAttach;
		for (let group: int32 = 0; group < (late ? 1 : this.groups); group += 1) { this.makeGroup(group); }
		this.frames.step(HELD_STEPS);
		if (late) {
			const view = c.lanes[this.laneIndexes(1)[0]].view;
			if (c.event === Event.LateAttach) {
				motionDetach(viewOf(view));
				this.detachedView = view;
			}
			this.makeGroup(1);
			this.frames.step(2);
			if (c.event === Event.LateAttach) {
				motionReattach(viewOf(view));
				this.detachedView = -1;
			}
			this.frames.step(LATE_STEPS);
		}
		motionCommit();
		this.heldPhase();
	}

	routeCheck(label: string): void {
		for (let g: int32 = 0; g < this.motions.length; g += 1) {
			if (this.disposed[g]) { continue; }
			const routes: TrackRoute[] = this.motions[g].routes();
			const following = routes.every((route: TrackRoute): boolean => route.route === MotionRoute.EngineFollowing && route.reason === "");
			expect(`${this.name} ${label}: every handed track of group ${g} reports the engine following`,
				routes.length === this.laneIndexes(g).length && following,
				routes.map((route: TrackRoute): string => `${route.slot}.${route.property} ${route.route === MotionRoute.EngineFollowing ? "engine" : route.reason}`).join(", "));
		}
	}

	heldPhase(): void {
		const lanes = this.c.lanes;
		this.heldFirst = lanes.map((lane: Lane): Seen => seen(lane));
		for (let i: int32 = 0; i < lanes.length; i += 1) {
			const lane = lanes[i];
			const stepped = this.motions[lane.group].time();
			const want = this.curve(lane, stepped);
			expect(`${this.name} held: ${lane.slot}.${lane.property} shows the stepped time`,
				Math.abs(this.heldFirst[i].value - want) <= this.tolerance(lane),
				`${this.heldFirst[i].value.toFixed(4)}, want ${want.toFixed(4)} at ${stepped.toFixed(1)} ms`);
		}
		this.routeCheck("held");
		setTimeout((): void => this.heldAcrossWall(), HELD_WAIT_MS);
	}

	heldAcrossWall(): void {
		motionCommit();
		const lanes = this.c.lanes;
		const later = lanes.map((lane: Lane): Seen => seen(lane));
		for (let i: int32 = 0; i < lanes.length; i += 1) {
			const lane = lanes[i];
			const apart = later[i].atMs - this.heldFirst[i].atMs;
			expect(`${this.name} held: ${lane.slot}.${lane.property} stays put while the wall moves`,
				later[i].value === this.heldFirst[i].value && apart >= HELD_WAIT_MS * 0.9,
				`${this.heldFirst[i].value.toFixed(4)} then ${later[i].value.toFixed(4)} over ${apart.toFixed(1)} ms of wall`);
		}
		this.duringHold();
		this.release();
	}

	// The stepped clock never runs earlier than its last sample (Exact advance.rs:105,357), so after a
	// controlled clock that starts earlier the player holds its time and the held layer shows that time.
	earlierCheck(label: string, want: float64): void {
		motionCommit();
		const lanes = this.c.lanes;
		for (let i: int32 = 0; i < lanes.length; i += 1) {
			const lane = lanes[i];
			const time = this.motions[lane.group].time();
			const shown = seen(lane).value;
			const mark = this.curve(lane, time);
			expect(`${this.name} ${label}: ${lane.slot}.${lane.property} shows the player's own time`,
				Math.abs(time - want) <= 1 && Math.abs(shown - mark) <= this.tolerance(lane),
				`${shown.toFixed(4)}, player ${mark.toFixed(4)} at ${time.toFixed(1)} ms, want time ${want.toFixed(1)}`);
		}
	}

	hasAnimation(lane: Lane): boolean {
		return motionHasAnimation(viewOf(lane.view), layerProperty(lane)) === 1;
	}

	duringHold(): void {
		const c = this.c;
		const lanes = c.lanes;
		if (c.event === Event.Detach) {
			motionDetach(viewOf(lanes[0].view));
			this.detachedView = lanes[0].view;
			this.frames.step(5);
			motionCommit();
		}
		if (c.event === Event.Earlier) {
			const held = this.motions[0].time();
			const latest = this.frames.time;
			const earlier = useManualFrames();
			earlier.time = latest - 300;
			this.frames = earlier;
			earlier.step(3);
			this.earlierCheck("clock 250 ms earlier", held);
			earlier.step(12);
			this.earlierCheck("clock 60 ms earlier", held);
			earlier.step(10);
			this.earlierCheck("clock 100 ms past", held + (earlier.time - latest));
		}
		if (c.event === Event.Dispose || c.event === Event.DetachDispose) {
			const dying = this.laneIndexes(1);
			const view = lanes[dying[0]].view;
			if (c.event === Event.DetachDispose) {
				motionDetach(viewOf(view));
				this.detachedView = view;
			}
			this.frames.step(3);
			motionCommit();
			this.deadValue = lanes.map((lane: Lane): float64 => this.curve(lane, this.motions[lane.group].time()));
			this.disposers[1]();
			this.disposed[1] = true;
			this.deadView = view;
			motionCommit();
			for (const i of dying) {
				expect(`${this.name} held: disposing the player removes ${lanes[i].slot}.${lanes[i].property}'s held track`,
					!this.hasAnimation(lanes[i]), `animation ${this.hasAnimation(lanes[i])}`);
			}
			this.frames.step(2);
			motionCommit();
		}
	}

	release(): void {
		const c = this.c;
		const lanes = c.lanes;
		for (let g: int32 = 0; g < this.motions.length; g += 1) {
			if (!this.disposed[g]) { this.heldMs[g] = this.motions[g].time(); }
		}
		const liveBefore = liveHands;
		const heldBefore = heldHands;
		this.holdsAtRelease = holds;
		this.liveBefore = liveBefore;
		this.liveExpected = lanes.filter((lane: Lane): boolean => !this.dead(lane)).length;
		if (c.aheadMs >= 0) {
			while (performance.now() < this.frames.time + c.aheadMs) {}
		}
		const skew = performance.now() - this.frames.time;
		const before = motionMediaMs();
		setFrameDriver(null);
		const after = motionMediaMs();
		motionCommit();
		this.anchorMs = (before + after) / 2;
		this.slackMs = (after - before) / 2 + CONFORMANCE_FRAME_MS;
		this.jumpMs = Math.max(skew, 0);
		this.delayMs = Math.max(-skew, 0);
		console.log(`${this.name}: released at local ${this.heldMs[0].toFixed(1)} ms, wall ${skew >= 0 ? "ahead of" : "behind"} the stepped clock by ${Math.abs(skew).toFixed(3)} ms, swap took ${(after - before).toFixed(2)} ms`);
		if (c.aheadMs >= 0) {
			expect(`${this.name} release: the wall is ${c.aheadMs.toFixed(0)} ms ahead when it takes over`, skew >= c.aheadMs, `${skew.toFixed(3)} ms`);
		} else {
			expect(`${this.name} release: the wall is behind the stepped clock when it takes over`, skew < 0, `${skew.toFixed(3)} ms`);
		}
		for (let g: int32 = 0; g < this.motions.length; g += 1) {
			if (this.disposed[g]) { continue; }
			const first = this.motions[g].time();
			const readAt = performance.now() - this.frames.time;
			if (skew >= 0) {
				expect(`${this.name} release: group ${g}'s clock takes the wall's elapsed time`,
					first >= this.heldMs[g] + skew - this.slackMs && first <= this.heldMs[g] + readAt + this.slackMs,
					`${first.toFixed(1)} ms, between ${(this.heldMs[g] + skew).toFixed(1)} and ${(this.heldMs[g] + readAt).toFixed(1)}`);
			} else {
				expect(`${this.name} release: group ${g}'s clock is never earlier than its last sample`,
					first === this.heldMs[g], `${first.toFixed(1)} ms, last ${this.heldMs[g].toFixed(1)}`);
			}
		}
		expect(`${this.name} release: the hold ended with the swap`, !holding && holds === this.holdsAtRelease + 1, `holds ${holds - this.holdsAtRelease}, holding ${holding}`);
		expect(`${this.name} release: every live track is re-handed live once, none held`,
			liveHands - liveBefore === this.liveExpected && heldHands === heldBefore,
			`live ${liveHands - liveBefore}, held ${heldHands - heldBefore}, want live ${this.liveExpected}`);
		this.routeCheck("release");
		const wallNow = performance.now();
		const mediaNow = motionMediaMs();
		this.maxEndMs = 0;
		for (let g: int32 = 0; g < this.motions.length; g += 1) {
			if (this.disposed[g]) { continue; }
			this.endWallMs[g] = this.motions[g].endTime();
			this.maxEndMs = Math.max(this.maxEndMs, this.endWallMs[g]);
			const remaining = this.endWallMs[g] - wallNow;
			const want = this.totalMs - this.localAt(g, mediaNow) + Math.max(0, this.delayMs - (mediaNow - this.anchorMs));
			expect(`${this.name} release: group ${g}'s endTime is the rest of its held local time`,
				Math.abs(remaining - want) <= this.slackMs + (this.c.spring ? 50 : 0), `${remaining.toFixed(1)} ms left, want ${want.toFixed(1)}`);
		}
		this.released = lanes.map((lane: Lane): Seen => seen(lane));
		this.onCurve("at the swap", this.released);
		setTimeout((): void => this.second(), SECOND_SAMPLE_MS);
	}

	onCurve(label: string, shown: Seen[]): void {
		const lanes = this.c.lanes;
		for (let i: int32 = 0; i < lanes.length; i += 1) {
			const lane = lanes[i];
			if (!this.attached(lane)) { continue; }
			if (this.dead(lane)) {
				expect(`${this.name} release ${label}: disposed ${lane.slot}.${lane.property} stays at its value and has no animation`,
					!this.hasAnimation(lane) && Math.abs(shown[i].value - this.deadValue[i]) <= this.tolerance(lane),
					`${shown[i].value.toFixed(4)}, want ${this.deadValue[i].toFixed(4)}, animation ${this.hasAnimation(lane)}`);
				continue;
			}
			const local = this.localAt(lane.group, shown[i].atMs);
			const want = this.curve(lane, local);
			const allowed = this.tolerance(lane) + this.slackMs * this.slope(lane, local);
			expect(`${this.name} release ${label}: ${lane.slot}.${lane.property} continues from the held time`,
				Math.abs(shown[i].value - want) <= allowed,
				`${shown[i].value.toFixed(4)}, want ${want.toFixed(4)} at ${local.toFixed(1)} ms, within ${allowed.toFixed(4)}`);
		}
	}

	reattachAfterRelease(): void {
		const c = this.c;
		if (c.event === Event.Detach) {
			motionReattach(viewOf(c.lanes[0].view));
			this.detachedView = -1;
			expect(`${this.name} release: the view back in its window shows the re-handed track`,
				this.hasAnimation(c.lanes[0]), `animation ${this.hasAnimation(c.lanes[0])}`);
		}
		if (c.event === Event.DetachDispose) {
			motionReattach(viewOf(this.deadView));
			this.detachedView = -1;
		}
		if (c.event === Event.Dispose) {
			motionDetach(viewOf(this.deadView));
			motionReattach(viewOf(this.deadView));
		}
	}

	second(): void {
		this.reattachAfterRelease();
		motionCommit();
		const lanes = this.c.lanes;
		const later = lanes.map((lane: Lane): Seen => seen(lane));
		this.onCurve("+" + SECOND_SAMPLE_MS.toFixed(0) + " ms", later);
		for (let i: int32 = 0; i < lanes.length; i += 1) {
			const lane = lanes[i];
			if (this.dead(lane) || this.c.event === Event.Detach && lane.view === this.c.lanes[0].view) { continue; }
			const gain = later[i].value - this.released[i].value;
			const want = this.curve(lane, this.localAt(lane.group, later[i].atMs)) - this.curve(lane, this.localAt(lane.group, this.released[i].atMs));
			expect(`${this.name} release: ${lane.slot}.${lane.property} follows the layer's own clock between samples`,
				Math.abs(gain - want) <= 2 * this.tolerance(lane) + this.slackMs * this.slope(lane, this.localAt(lane.group, later[i].atMs)) && (want === 0 || gain !== 0),
				`${gain >= 0 ? "+" : ""}${gain.toFixed(4)} over ${(later[i].atMs - this.released[i].atMs).toFixed(1)} ms, want ${want >= 0 ? "+" : ""}${want.toFixed(4)}`);
		}
		setTimeout((): void => this.blocked(), 0);
	}

	blocked(): void {
		const lane = this.c.lanes[0];
		const stepBefore = this.rawTimes();
		const firesBefore = wakeFires();
		motionSampleLater(viewOf(lane.view), 50, 250);
		const from = performance.now();
		while (performance.now() - from < BLOCK_MS) {}
		const stepAfter = this.rawTimes();
		expect(`${this.name} blocked: the app thread took no step`,
			stepAfter === stepBefore && wakeFires() === firesBefore,
			`player step ${stepBefore} -> ${stepAfter}, wakes ${wakeFires() - firesBefore}`);
		expect(`${this.name} blocked: the background samples finished inside the block`, motionSamplesReady() === 1, `${motionSamplesReady()}`);
		const read = (index: int32): float64 => lane.property === "opacity" ? motionSampledOpacity(index) : motionSampledX(index);
		const first = read(0);
		const second = read(1);
		const atFirst = motionSampledAtMs(0);
		const atSecond = motionSampledAtMs(1);
		const want = this.curve(lane, this.localAt(lane.group, atSecond)) - this.curve(lane, this.localAt(lane.group, atFirst));
		expect(`${this.name} blocked: ${lane.slot}.${lane.property} advanced while the main thread was blocked`,
			Math.abs(second - first - want) <= 2 * this.tolerance(lane) + this.slackMs * this.slope(lane, this.localAt(lane.group, atSecond)),
			`${first.toFixed(4)} -> ${second.toFixed(4)} over ${(atSecond - atFirst).toFixed(1)} ms, want ${want >= 0 ? "+" : ""}${want.toFixed(4)}`);
		motionCommit();
		this.onCurve("after the block", this.c.lanes.map((each: Lane): Seen => seen(each)));
		setTimeout((): void => this.nearEnd(), Math.max(0, this.maxEndMs - performance.now() - NEAR_END_MS));
	}

	rawTimes(): string {
		const out: string[] = [];
		for (let g: int32 = 0; g < this.motions.length; g += 1) {
			out.push(this.disposed[g] ? "-" : this.motions[g].raw().toFixed(1));
		}
		return out.join("/");
	}

	nearEnd(): void {
		motionCommit();
		const lanes = this.c.lanes;
		const shown = lanes.map((lane: Lane): Seen => seen(lane));
		this.onCurve("before the predicted end", shown);
		for (let i: int32 = 0; i < lanes.length; i += 1) {
			const lane = lanes[i];
			if (this.dead(lane) || this.c.spring || this.endWallMs[lane.group] < this.maxEndMs - 1) { continue; }
			expect(`${this.name} end: ${lane.slot}.${lane.property} still runs ${NEAR_END_MS.toFixed(0)} ms before endTime`,
				Math.abs(shown[i].value - this.endValue(lane)) > this.tolerance(lane) / 2, `${shown[i].value.toFixed(4)} of ${this.endValue(lane).toFixed(4)}`);
		}
		setTimeout((): void => this.afterEnd(), NEAR_END_MS + AFTER_END_MS);
	}

	afterEnd(): void {
		motionCommit();
		const lanes = this.c.lanes;
		const shown = lanes.map((lane: Lane): Seen => seen(lane));
		for (let i: int32 = 0; i < lanes.length; i += 1) {
			const lane = lanes[i];
			const want = this.dead(lane) ? this.deadValue[i] : this.endValue(lane);
			expect(`${this.name} end: ${lane.slot}.${lane.property} holds its end ${AFTER_END_MS.toFixed(0)} ms after endTime`,
				Math.abs(shown[i].value - want) <= (this.c.spring ? 0.05 : 1e-3), `${shown[i].value.toFixed(4)}, want ${want.toFixed(4)}`);
		}
		setTimeout((): void => this.settled(), SETTLE_MS);
	}

	settled(): void {
		motionCommit();
		const lanes = this.c.lanes;
		const shown = lanes.map((lane: Lane): Seen => seen(lane));
		for (let i: int32 = 0; i < lanes.length; i += 1) {
			const lane = lanes[i];
			const want = this.dead(lane) ? this.deadValue[i] : this.endValue(lane);
			expect(`${this.name} end: ${lane.slot}.${lane.property} left no animation and holds its end`,
				!this.hasAnimation(lane) && Math.abs(shown[i].value - want) <= (this.c.spring ? 0.05 : 1e-3),
				`animation ${this.hasAnimation(lane)}, value ${shown[i].value.toFixed(4)}, want ${want.toFixed(4)}`);
		}
		expect(`${this.name} end: nothing was handed over or held again`,
			liveHands - this.liveBefore === this.liveExpected && holds === this.holdsAtRelease + 1 && !holding,
			`live ${liveHands - this.liveBefore}, holds ${holds - this.holdsAtRelease}`);
		for (let g: int32 = 0; g < this.disposers.length; g += 1) {
			if (!this.disposed[g]) { this.disposers[g](); }
		}
		resetPool();
		setTimeout(this.done, 50);
	}
}

function finish(): void {
	console.log(`checks ${checks}, failures ${failures}`);
	exit(failures);
}

function lane(slot: string, property: string, view: int32, to: float64, group: int32 = 0): Lane {
	return { slot, property, view, to, group };
}

function wave(name: string, lanes: Lane[], event: Event = Event.None, aheadMs: float64 = 0, durationMs: float64 = 2000, repeat: int32 = 0, yoyo: boolean = false): Case {
	return { name, lanes, durationMs, repeat, yoyo, aheadMs, event, spring: false };
}

function springCase(name: string, lanes: Lane[]): Case {
	return { name, lanes, durationMs: 0, repeat: 0, yoyo: false, aheadMs: 0, event: Event.None, spring: true };
}

function cases(): Case[] {
	const shared: Lane[] = [lane("box", "opacity", 0, 1), lane("box", "translateX", 0, 100)];
	const two: Lane[] = [lane("fade", "opacity", 0, 1), lane("slide", "translateX", 1, 100)];
	const apart: Lane[] = [lane("fade", "opacity", 0, 1), lane("slide", "translateX", 1, 100, 1)];
	const all: Case[] = [
		wave("one layer", shared),
		wave("two layers", two),
		wave("wall ahead", shared, Event.None, 300),
		wave("wall behind", shared, Event.None, -1),
		wave("yoyo", two, Event.None, 0, 400, 4, true),
		wave("repeat", shared, Event.None, 0, 600, 2),
		springCase("spring", [lane("box", "translateX", 0, 100)]),
		wave("late player", apart, Event.LateGroup),
		wave("late layer", apart, Event.LateAttach),
		wave("clock earlier", shared, Event.Earlier),
		wave("disposed player", apart, Event.Dispose),
		wave("disposed while detached", apart, Event.DetachDispose),
	];
	all.push(wave("detached view", two, Event.Detach));
	const kinds: string[] = ["text", "image"];
	for (let i: int32 = 0; i < kinds.length; i += 1) {
		const own: Lane[] = [lane(kinds[i], "opacity", 2 + i, 1), lane(kinds[i], "translateX", 2 + i, 100)];
		all.push(wave("detached " + kinds[i], own, Event.Detach));
	}
	return all;
}

function runFrom(all: Case[], index: int32): void {
	if (index >= all.length) {
		finish();
		return;
	}
	new ReleaseRun(all[index], (): void => runFrom(all, index + 1)).start();
}

function run(): void {
	installLayerEngine(counting(layerEngine() as LayerEngine));
	runFrom(cases(), 0);
}

export function MotionRelease(): NeonNode {
	return <View style={{ width: 360, height: 200, backgroundColor: "#101820" }}
		ref={(handle: ViewHandle): void => {
			if (started) { return; }
			started = true;
			setTimeout(run, 300);
			setTimeout((): void => {
				console.log("FAIL timeout");
				exit(2);
			}, 120000);
		}}>
		<View ref={(handle: ViewHandle): void => { pool.push(handle); }}
			style={{ position: "absolute", left: 20, top: 50, width: 90, height: 90, backgroundColor: "#2e86de" }} />
		<View ref={(handle: ViewHandle): void => { pool.push(handle); }}
			style={{ position: "absolute", left: 130, top: 50, width: 90, height: 90, backgroundColor: "#e67e22" }} />
		<Text ref={(handle: ViewHandle): void => { pool.push(handle); }}
			style={{ position: "absolute", left: 240, top: 10, width: 60, height: 30, backgroundColor: "#27ae60" }}>text</Text>
		<Image ref={(handle: ViewHandle): void => { pool.push(handle); }}
			style={{ position: "absolute", left: 240, top: 50, width: 60, height: 30, backgroundColor: "#8e44ad" }} />
	</View>;
}
