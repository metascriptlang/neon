import { nativeViewOf } from "../../src/platform/native/host";
import {
	motionCommit,
	motionHasAnimation,
	motionMediaMs,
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
import { View, ViewHandle } from "../../src/components/primitives";
import { ManualFrames, setFrameDriver, useManualFrames } from "../../src/animation/frame";
import { MotionSignals, useMotion } from "../../src/motion/neon";
import { NativeMotionPlayer } from "../../src/motion/native";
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
import { MotionPlayer } from "pulse/src/player";
import { CONFORMANCE_FRAME_MS } from "pulse/src/headless";
import { exit } from "std/process";

when (macos || ios) {
	@compile("./harness.m", "-fobjc-arc");
}

const DURATION_MS: float64 = 2000;
const HELD_STEPS: int32 = 32;
const HELD_WAIT_MS: float64 = 250;
const SECOND_SAMPLE_MS: float64 = 130;
const BLOCK_MS: float64 = 300;
const NEAR_END_MS: float64 = 40;
const AFTER_END_MS: float64 = 40;
const SETTLE_MS: float64 = 250;
const OPACITY_TOLERANCE: float64 = 0.01;
const TRANSLATE_TOLERANCE: float64 = 0.5;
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

struct Lane {
	slot: string;
	property: string;
	view: int32;
	to: float64;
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

function ramp(lane: Lane): MotionTrack {
	return {
		slot: lane.slot,
		property: lane.property,
		kind: linearKeyframe("a", 0, 0).value.kind,
		keyframes: [linearKeyframe("a", 0, 0), linearKeyframe("b", DURATION_MS, lane.to)],
	};
}

function documentOf(lanes: Lane[]): MotionDocument {
	return {
		version: 1,
		root: "main",
		clips: [{ id: "main", duration: DURATION_MS, tracks: lanes.map(ramp), placements: [], labels: [] }],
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

function curve(lane: Lane, localMs: float64): float64 {
	return lane.to * Math.min(Math.max(localMs, 0), DURATION_MS) / DURATION_MS;
}

function tolerance(lane: Lane): float64 {
	return lane.property === "opacity" ? OPACITY_TOLERANCE : TRANSLATE_TOLERANCE;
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

class ReleaseRun {
	name: string;
	lanes: Lane[];
	done: () => void;
	signals: MotionSignals = new MotionSignals();
	frames: ManualFrames = new ManualFrames();
	disposeOwner: () => void = (): void => {};
	player: MotionPlayer | null = null;
	liveBefore: int32 = 0;
	holdsAtRelease: int32 = 0;
	heldMs: float64 = 0;
	anchorMs: float64 = 0;
	slackMs: float64 = 0;
	endWallMs: float64 = 0;
	released: Seen[] = [];
	heldFirst: Seen[] = [];

	constructor(name: string, lanes: Lane[], done: () => void) {
		this.name = name;
		this.lanes = lanes;
		this.done = done;
	}

	get motion(): NativeMotionPlayer {
		return this.player as NativeMotionPlayer;
	}

	start(): void {
		resetPool();
		this.frames = useManualFrames();
		this.frames.time = performance.now();
		const slots: string[] = [];
		const owner = createRoot((dispose: () => void): Computation | null => {
			this.disposeOwner = dispose;
			for (const lane of this.lanes) {
				this.signals.number(lane.slot, lane.property, 0);
				if (!slots.includes(lane.slot)) {
					slots.push(lane.slot);
					this.signals.ref(lane.slot)(pool[lane.view]);
				}
			}
			return getOwner();
		});
		const made = runWithOwner(owner, (): MotionPlayer => useMotion(documentOf(this.lanes), this.signals.bindings));
		if (!(made instanceof NativeMotionPlayer)) { throw new Error("release: the player is not a native layer player"); }
		this.player = made;
		this.frames.step(HELD_STEPS);
		motionCommit();
		this.heldPhase();
	}

	routeCheck(label: string): void {
		const routes: TrackRoute[] = this.motion.routes();
		const following = routes.every((route: TrackRoute): boolean => route.route === MotionRoute.EngineFollowing && route.reason === "");
		expect(`${this.name} ${label}: every handed track reports the engine following`,
			routes.length === this.lanes.length && following,
			routes.map((route: TrackRoute): string => `${route.slot}.${route.property} ${route.route === MotionRoute.EngineFollowing ? "engine" : route.reason}`).join(", "));
	}

	heldPhase(): void {
		this.heldFirst = this.lanes.map((lane: Lane): Seen => seen(lane));
		const stepped = this.motion.time;
		for (let i: int32 = 0; i < this.lanes.length; i += 1) {
			const lane = this.lanes[i];
			expect(`${this.name} held: ${lane.slot}.${lane.property} shows the stepped time`,
				Math.abs(this.heldFirst[i].value - curve(lane, stepped)) <= tolerance(lane),
				`${this.heldFirst[i].value.toFixed(4)}, want ${curve(lane, stepped).toFixed(4)} at ${stepped.toFixed(1)} ms`);
		}
		this.routeCheck("held");
		setTimeout((): void => this.heldAcrossWall(), HELD_WAIT_MS);
	}

	heldAcrossWall(): void {
		motionCommit();
		const later = this.lanes.map((lane: Lane): Seen => seen(lane));
		for (let i: int32 = 0; i < this.lanes.length; i += 1) {
			const lane = this.lanes[i];
			const apart = later[i].atMs - this.heldFirst[i].atMs;
			expect(`${this.name} held: ${lane.slot}.${lane.property} stays put while the wall moves`,
				later[i].value === this.heldFirst[i].value && apart >= HELD_WAIT_MS * 0.9,
				`${this.heldFirst[i].value.toFixed(4)} then ${later[i].value.toFixed(4)} over ${apart.toFixed(1)} ms of wall`);
		}
		this.release();
	}

	release(): void {
		this.heldMs = this.motion.time;
		const liveBefore = liveHands;
		const heldBefore = heldHands;
		this.holdsAtRelease = holds;
		this.liveBefore = liveBefore;
		while (performance.now() < this.frames.time) {}
		const skew = performance.now() - this.frames.time;
		const before = motionMediaMs();
		setFrameDriver(null);
		const after = motionMediaMs();
		motionCommit();
		this.anchorMs = (before + after) / 2;
		this.slackMs = (after - before) / 2 + CONFORMANCE_FRAME_MS;
		console.log(`${this.name}: released at local ${this.heldMs.toFixed(1)} ms, wall ahead of the stepped clock by ${skew.toFixed(3)} ms, swap took ${(after - before).toFixed(2)} ms`);
		expect(`${this.name} release: the wall takes over at the stepped time`, skew >= 0 && skew < 1, `${skew.toFixed(3)} ms`);
		expect(`${this.name} release: the hold ended with the swap`, !holding && holds === this.holdsAtRelease + 1, `holds ${holds - this.holdsAtRelease}, holding ${holding}`);
		expect(`${this.name} release: both tracks are re-handed live once, none held`,
			liveHands - liveBefore === this.lanes.length && heldHands === heldBefore,
			`live ${liveHands - liveBefore}, held ${heldHands - heldBefore}`);
		this.routeCheck("release");
		const wallNow = performance.now();
		const mediaNow = motionMediaMs();
		this.endWallMs = this.motion.endTime();
		const remaining = this.endWallMs - wallNow;
		const localNow = this.heldMs + (mediaNow - this.anchorMs);
		expect(`${this.name} release: endTime is the rest of the held local time`,
			Math.abs(remaining - (DURATION_MS - localNow)) <= this.slackMs,
			`${remaining.toFixed(1)} ms left, want ${(DURATION_MS - localNow).toFixed(1)}`);
		this.released = this.lanes.map((lane: Lane): Seen => seen(lane));
		this.onCurve("at the swap", this.released);
		setTimeout((): void => this.second(), SECOND_SAMPLE_MS);
	}

	onCurve(label: string, shown: Seen[]): void {
		for (let i: int32 = 0; i < this.lanes.length; i += 1) {
			const lane = this.lanes[i];
			const local = this.heldMs + (shown[i].atMs - this.anchorMs);
			const want = curve(lane, local);
			const allowed = tolerance(lane) + this.slackMs * lane.to / DURATION_MS;
			expect(`${this.name} release ${label}: ${lane.slot}.${lane.property} continues from the held time`,
				Math.abs(shown[i].value - want) <= allowed,
				`${shown[i].value.toFixed(4)}, want ${want.toFixed(4)} at ${local.toFixed(1)} ms, within ${allowed.toFixed(4)}`);
		}
	}

	second(): void {
		motionCommit();
		const later = this.lanes.map((lane: Lane): Seen => seen(lane));
		this.onCurve("+" + SECOND_SAMPLE_MS.toFixed(0) + " ms", later);
		for (let i: int32 = 0; i < this.lanes.length; i += 1) {
			const lane = this.lanes[i];
			const gain = later[i].value - this.released[i].value;
			const want = curve(lane, this.heldMs + (later[i].atMs - this.anchorMs)) - curve(lane, this.heldMs + (this.released[i].atMs - this.anchorMs));
			expect(`${this.name} release: ${lane.slot}.${lane.property} keeps increasing on the layer's own clock`,
				gain > 0 && Math.abs(gain - want) <= 2 * tolerance(lane),
				`+${gain.toFixed(4)} over ${(later[i].atMs - this.released[i].atMs).toFixed(1)} ms, want +${want.toFixed(4)}`);
		}
		setTimeout((): void => this.blocked(), 0);
	}

	blocked(): void {
		const lane = this.lanes[0];
		const stepBefore = this.motion.rawTime;
		const firesBefore = wakeFires();
		motionSampleLater(viewOf(lane.view), 50, 250);
		const from = performance.now();
		while (performance.now() - from < BLOCK_MS) {}
		const stepAfter = this.motion.rawTime;
		expect(`${this.name} blocked: the app thread took no step`,
			stepAfter === stepBefore && wakeFires() === firesBefore,
			`player step ${stepBefore.toFixed(1)} -> ${stepAfter.toFixed(1)} ms, wakes ${wakeFires() - firesBefore}`);
		expect(`${this.name} blocked: the background samples finished inside the block`, motionSamplesReady() === 1, `${motionSamplesReady()}`);
		const first = motionSampledOpacity(0);
		const second = motionSampledOpacity(1);
		const apart = motionSampledAtMs(1) - motionSampledAtMs(0);
		expect(`${this.name} blocked: ${lane.slot}.${lane.property} advanced while the main thread was blocked`,
			Math.abs(second - first - apart * lane.to / DURATION_MS) <= 2 * tolerance(lane),
			`${first.toFixed(4)} -> ${second.toFixed(4)} over ${apart.toFixed(1)} ms, want +${(apart * lane.to / DURATION_MS).toFixed(4)}`);
		motionCommit();
		this.onCurve("after the block", this.lanes.map((each: Lane): Seen => seen(each)));
		setTimeout((): void => this.nearEnd(), Math.max(0, this.endWallMs - performance.now() - NEAR_END_MS));
	}

	nearEnd(): void {
		motionCommit();
		const shown = this.lanes.map((lane: Lane): Seen => seen(lane));
		this.onCurve("before the predicted end", shown);
		for (let i: int32 = 0; i < this.lanes.length; i += 1) {
			const lane = this.lanes[i];
			expect(`${this.name} end: ${lane.slot}.${lane.property} still runs ${NEAR_END_MS.toFixed(0)} ms before endTime`,
				shown[i].value < lane.to - tolerance(lane) / 2, `${shown[i].value.toFixed(4)} of ${lane.to}`);
		}
		setTimeout((): void => this.afterEnd(), NEAR_END_MS + AFTER_END_MS);
	}

	afterEnd(): void {
		motionCommit();
		const shown = this.lanes.map((lane: Lane): Seen => seen(lane));
		for (let i: int32 = 0; i < this.lanes.length; i += 1) {
			const lane = this.lanes[i];
			expect(`${this.name} end: ${lane.slot}.${lane.property} holds its end ${AFTER_END_MS.toFixed(0)} ms after endTime`,
				Math.abs(shown[i].value - lane.to) <= 1e-3, `${shown[i].value.toFixed(4)}, want ${lane.to}`);
		}
		setTimeout((): void => this.settled(), SETTLE_MS);
	}

	settled(): void {
		motionCommit();
		const shown = this.lanes.map((lane: Lane): Seen => seen(lane));
		for (let i: int32 = 0; i < this.lanes.length; i += 1) {
			const lane = this.lanes[i];
			expect(`${this.name} end: ${lane.slot}.${lane.property} left no animation and holds its end`,
				motionHasAnimation(viewOf(lane.view), layerProperty(lane)) === 0 && Math.abs(shown[i].value - lane.to) <= 1e-3,
				`animation ${motionHasAnimation(viewOf(lane.view), layerProperty(lane))}, value ${shown[i].value.toFixed(4)}`);
		}
		expect(`${this.name} end: nothing was handed over or held again`,
			liveHands - this.liveBefore === this.lanes.length && holds === this.holdsAtRelease + 1 && !holding,
			`live ${liveHands - this.liveBefore}, holds ${holds - this.holdsAtRelease}`);
		this.disposeOwner();
		resetPool();
		setTimeout(this.done, 50);
	}
}

function finish(): void {
	console.log(`checks ${checks}, failures ${failures}`);
	exit(failures);
}

function run(): void {
	installLayerEngine(counting(layerEngine() as LayerEngine));
	const sharedLayer: Lane[] = [
		{ slot: "box", property: "opacity", view: 0, to: 1 },
		{ slot: "box", property: "translateX", view: 0, to: 100 },
	];
	const twoLayers: Lane[] = [
		{ slot: "fade", property: "opacity", view: 0, to: 1 },
		{ slot: "slide", property: "translateX", view: 1, to: 100 },
	];
	new ReleaseRun("one layer", sharedLayer, (): void => {
		new ReleaseRun("two layers", twoLayers, finish).start();
	}).start();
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
			}, 30000);
		}}>
		<View ref={(handle: ViewHandle): void => { pool.push(handle); }}
			style={{ position: "absolute", left: 20, top: 50, width: 90, height: 90, backgroundColor: "#2e86de" }} />
		<View ref={(handle: ViewHandle): void => { pool.push(handle); }}
			style={{ position: "absolute", left: 130, top: 50, width: 90, height: 90, backgroundColor: "#e67e22" }} />
	</View>;
}
