import { nativeViewOf, runApp } from "../../../src/platform/native/host";
import { createRoot, runWithOwner } from "../../../src/core/owner";
import { flush, getOwner } from "../../../src/core/runtime";
import { Computation } from "../../../src/core/types";
import { NeonNode } from "../../../src/render/node";
import { View, ViewHandle } from "../../../src/components/primitives";
import { render } from "../../../src/render/host";
import { Host, HostNode } from "../../../src/render/hostTypes";
import { requestFrame, setFrameDriver } from "../../../src/animation/frame";
import { MotionSignals, neonClock, useAnimatedValue, useMotion } from "../../../src/motion/neon";
import { layerEngine } from "../../../src/platform/native/layerEngine";
import { Clock } from "pulse/src/clock";
import { flatten } from "pulse/src/compose";
import {
	ConformanceAdapter,
	ConformanceCase,
	ConformancePlayer,
	ConformanceProperty,
	ConformanceResult,
	ConformanceSupport,
	ConformanceTiming,
	ConformanceValue,
	runConformance,
} from "pulse/src/conformance";
import { conformanceCases } from "pulse/src/conformanceCases";
import { CONFORMANCE_GOLDEN } from "pulse/src/conformanceGolden";
import { CONFORMANCE_FRAME_MS } from "pulse/src/headless";
import { MotionDocument, MotionKeyframe, MotionTrack, MotionValue, ValueKind, colorValue, numberValue } from "pulse/src/document";
import { interpolate } from "pulse/src/evaluate";
import { MotionBinding, MotionPlayer, motionOptions } from "pulse/src/player";
import { MotionPolicy } from "pulse/src/policy";
import { Composition } from "pulse/src/target";
import { AnimatedValue, AnimationSpec } from "pulse/src/value";
import { CHANNEL, boundDocument, supportName } from "../../../tests/motion/conformanceBindings";
import { androidConformanceLog, niViewPresented } from "./probe.h";
import { exit } from "std/process";

when (android) {
	@compile("./probe.c");
}

const ADAPTER = "neon android";

function log(line: string): void {
	androidConformanceLog(line);
}

let stageHost: Host | null = null;
let stageParent: HostNode | null = null;
let started = false;

function presented(node: HostNode): float64 {
	return niViewPresented(nativeViewOf(node), COMPONENT_TRANSLATE_X);
}

// One styled View per slot, mounted under the app's container the way a screen would mount them, so the
// evaluator's writes reach the platform view through signals.style and the host's own style projection.
class Mounted {
	nodes: HostNode[] = [];
	disposers: (() => void)[] = [];

	constructor(signals: MotionSignals, names: string[]) {
		const host = stageHost as Host;
		const parent = stageParent as HostNode;
		for (let i: int32 = 0; i < names.length; i += 1) {
			const slot = names[i];
			const left = 20 + i * 110;
			const view: NeonNode = <View style={{ position: "absolute", left, top: 50, width: 90, height: 90 }}>
				<View
					ref={(handle: ViewHandle): void => { this.nodes.push(handle.node); }}
					style={signals.style(slot)} />
			</View>;
			this.disposers.push(render(view, host, parent));
		}
		if (this.nodes.length !== names.length) { throw new Error("conformance android: a View gave no ref"); }
	}

	dispose(): void {
		for (const dispose of this.disposers) { dispose(); }
	}
}

// Each virtual frame is the frame driver's own contract: `fire` runs the frame as the host's
// Choreographer callback would, at the stepped time, and the read goes to the real android.view.View.
class Stage {
	time: float64 = 0;
	fire: ((target: number) => void) | null = null;
	wake: (() => void) | null = null;
	wakeTime: float64 = Infinity;
	policy: MotionPolicy;
	signals: MotionSignals = new MotionSignals();
	names: string[] = [];
	mounted: Mounted | null = null;
	owner: Computation | null = null;
	disposeOwner: () => void = (): void => {};

	constructor(properties: ConformanceProperty[], policy: MotionPolicy) {
		this.policy = policy;
		setFrameDriver({
			now: (): number => this.time,
			schedule: (fire: (target: number) => void): void => { this.fire = fire; },
			wakeAt: (time: number, wake: () => void): (() => void) => {
				this.wakeTime = time;
				this.wake = wake;
				return (): void => { this.wake = null; this.wakeTime = Infinity; };
			},
		});
		for (const property of properties) {
			this.names.push(property.name);
			this.signals.number(property.name, CHANNEL, property.initial);
		}
		this.mounted = new Mounted(this.signals, this.names);
		this.owner = createRoot((dispose: () => void): Computation | null => {
			this.disposeOwner = dispose;
			return getOwner();
		});
	}

	bindings(document: MotionDocument): MotionBinding[] {
		const slots: string[] = flatten(document).map((writer): string => writer.slot);
		return this.signals.bindings.filter((binding: MotionBinding): boolean => slots.includes(binding.slot));
	}

	player(document: MotionDocument, timing: ConformanceTiming, emit: (event: string) => void): ConformancePlayer {
		const bound = boundDocument(document);
		const player = runWithOwner(this.owner, (): MotionPlayer => useMotion(bound, this.bindings(bound), {
			...motionOptions(neonClock()),
			delay: timing.delay,
			repeat: timing.repeat,
			repeatDelay: timing.repeatDelay,
			yoyo: timing.yoyo,
			timeScale: timing.timeScale,
			paused: timing.paused,
			composition: timing.composition,
		}));
		player.onStart = (): void => { emit("start"); };
		player.onRepeat = (): void => { emit("repeat"); };
		player.onComplete = (): void => { emit("complete"); };
		player.onReverseComplete = (): void => { emit("reverseComplete"); };
		player.onInterrupt = (): void => { emit("interrupt"); };
		return {
			play: (): void => { player.play(); },
			pause: (): void => { player.pause(); },
			seek: (position: float64, suppressEvents: boolean): void => { player.seek(position, suppressEvents); },
			reverse: (): void => { player.reverse(); },
			setTimeScale: (rate: float64): void => { player.setTimeScale(rate); },
			cancel: (): void => { player.cancel(); },
			finish: (): void => { player.finish(); },
			revert: (): void => { player.revert(); },
			dispose: (): void => { player.dispose(); },
		};
	}

	value(property: string, composition: Composition): ConformanceValue {
		const target = this.signals.target(property, CHANNEL);
		const initial = this.read(property);
		const value = runWithOwner(this.owner, (): AnimatedValue => {
			const [_, made] = useAnimatedValue(initial, this.policy, target, composition);
			return made;
		});
		return {
			get: (): float64 => value.get(),
			set: (next: float64): void => { value.set(next); },
			animate: (spec: AnimationSpec, onEnd: ((finished: boolean) => void) | null): void => {
				value.animate(spec, onEnd);
			},
			cancel: (): void => { value.cancel(); },
			dispose: (): void => { value.dispose(); },
			subscribe: (callback: (next: float64) => void): (() => void) => value.subscribe(callback),
		};
	}

	advanceTo(time: float64): void {
		while (this.time < time) {
			this.time += Math.min(CONFORMANCE_FRAME_MS, time - this.time);
			const wake = this.wake;
			if (wake !== null && this.time >= this.wakeTime) {
				this.wake = null;
				this.wakeTime = Infinity;
				wake();
			}
			const fire = this.fire;
			this.fire = null;
			if (fire !== null) { fire(this.time); }
		}
	}

	read(property: string): float64 {
		const index = this.names.indexOf(property) as int32;
		if (index < 0) { throw new Error("conformance android: unknown property " + property); }
		flush();
		return presented((this.mounted as Mounted).nodes[index]);
	}

	close(): void {
		this.disposeOwner();
		(this.mounted as Mounted).dispose();
		setFrameDriver(null);
	}
}

class AndroidConformance {
	stage: Stage | null = null;
	adapter: ConformanceAdapter;

	constructor() {
		this.adapter = {
			name: ADAPTER,
			support: (testCase: ConformanceCase): ConformanceSupport => ConformanceSupport.Evaluator,
			begin: (properties: ConformanceProperty[], policy: MotionPolicy): void => {
				this.stage = new Stage(properties, policy);
			},
			player: (document: MotionDocument, timing: ConformanceTiming, emit: (event: string) => void): ConformancePlayer =>
				this.live().player(document, timing, emit),
			value: (property: string, composition: Composition): ConformanceValue => this.live().value(property, composition),
			clock: (): Clock => neonClock(),
			advanceTo: (time: float64): void => { this.live().advanceTo(time); },
			read: (property: string): float64 => this.live().read(property),
			end: (): void => {
				const stage = this.stage;
				this.stage = null;
				if (stage !== null) { stage.close(); }
			},
		};
	}

	live(): Stage {
		const stage = this.stage;
		if (stage === null) { throw new Error("conformance android: no case running"); }
		return stage;
	}
}

function logTable(results: ConformanceResult[]): string[] {
	const failures: string[] = [];
	let passed: int32 = 0;
	let evaluator: int32 = 0;
	let refused: int32 = 0;
	for (const result of results) {
		const ok = result.failures.length === 0;
		if (ok) { passed += 1; }
		if (result.support === ConformanceSupport.Evaluator) { evaluator += 1; }
		if (result.support === ConformanceSupport.Refused) { refused += 1; }
		log(`case ${result.name}: ${supportName(result.support)} ${ok ? "pass" : "FAIL"}`);
		for (const failure of result.failures) { failures.push(`[${supportName(result.support)}] ${failure}`); }
	}
	log(`${ADAPTER} conformance: ${passed}/${results.length} passed; Engine 0, Evaluator ${evaluator}, Refused ${refused}`);
	return failures;
}

const LIVE_MS: float64 = 500;
const COMPONENT_ALPHA: int32 = 0;
const COMPONENT_SCALE_X: int32 = 1;
const COMPONENT_SCALE_Y: int32 = 2;
const COMPONENT_TRANSLATE_X: int32 = 3;
const COMPONENT_ROTATION: int32 = 5;
const COMPONENT_BACKGROUND: int32 = 6;

const BLACK: MotionValue = colorValue(0, 0, 0, 1);
const TINT: MotionValue = colorValue(1, 0.5, 0.2, 0.5);

// What each live track writes and the platform view's own getter it is read back from: one 500 ms linear
// track per property on one View, so every projection the evaluator can write (transform, opacity,
// background) is checked against the curve at the same frame.
struct LiveTrack {
	property: string;
	from: MotionValue;
	to: MotionValue;
	read: (node: HostNode) => float64[];
	want: (progress: float64) => float64[];
	tolerance: float64;
}

function liveKeyframes(track: LiveTrack): MotionKeyframe[] {
	const handles = { leftX: 2.0 / 3.0, leftY: 2.0 / 3.0, rightX: 1.0 / 3.0, rightY: 1.0 / 3.0 };
	return [
		{ id: "a", time: 0, value: track.from, handles, connectedRight: true },
		{ id: "b", time: LIVE_MS, value: track.to, handles, connectedRight: true },
	];
}

function lerp(from: float64, to: float64): (progress: float64) => float64[] {
	return (progress: float64): float64[] => [from + (to - from) * progress];
}

function backgroundChannels(node: HostNode): float64[] {
	const argb = niViewPresented(nativeViewOf(node), COMPONENT_BACKGROUND) as int32;
	const channel = (shift: int32): float64 => ((argb >> shift) & 255) as float64 / 255;
	return [channel(16), channel(8), channel(0), channel(24)];
}

function liveTracks(): LiveTrack[] {
	const component = (id: int32) => (node: HostNode): float64[] => [niViewPresented(nativeViewOf(node), id)];
	return [
		{ property: "translateX", from: numberValue(0), to: numberValue(100), read: component(COMPONENT_TRANSLATE_X), want: lerp(0, 100), tolerance: 0.5 },
		{ property: "opacity", from: numberValue(1), to: numberValue(0.2), read: component(COMPONENT_ALPHA), want: lerp(1, 0.2), tolerance: 0.01 },
		{ property: "scale", from: numberValue(1), to: numberValue(2), read: (node: HostNode): float64[] => [
			niViewPresented(nativeViewOf(node), COMPONENT_SCALE_X),
			niViewPresented(nativeViewOf(node), COMPONENT_SCALE_Y),
		], want: (progress: float64): float64[] => [1 + progress, 1 + progress], tolerance: 0.01 },
		{ property: "rotate", from: numberValue(0), to: numberValue(90), read: component(COMPONENT_ROTATION), want: lerp(0, 90), tolerance: 0.5 },
		{ property: "backgroundColor", from: BLACK, to: TINT, read: backgroundChannels, want: (progress: float64): float64[] => {
			const mixed = interpolate(BLACK, TINT, progress).color;
			return [mixed.r, mixed.g, mixed.b, mixed.a];
		}, tolerance: 2.0 / 255 },
	];
}

// The host's own Choreographer driver, unreplaced: the tracks play over 500 ms and each real view is read at
// the start of each frame, which shows what the previous frame's effects applied. The first moving
// translateX sample fixes the start; every property's later samples must sit on its curve at the frame
// timestamps the driver reported, and the last frame must hold each track's end value.
function liveChoreographer(done: (failures: string[]) => void): void {
	const tracks = liveTracks();
	const signals = new MotionSignals();
	for (const track of tracks) {
		if (track.from.kind === ValueKind.Color) { signals.color("box", track.property, track.from); }
		else { signals.number("box", track.property, track.from.number); }
	}
	const mounted = new Mounted(signals, ["box"]);
	let disposeOwner: () => void = (): void => {};
	const owner = createRoot((dispose: () => void): Computation | null => {
		disposeOwner = dispose;
		return getOwner();
	});
	const document: MotionDocument = {
		version: 1,
		root: "main",
		clips: [{
			id: "main",
			duration: LIVE_MS,
			tracks: tracks.map((track: LiveTrack): MotionTrack => ({
				slot: "box",
				property: track.property,
				kind: track.from.kind,
				keyframes: liveKeyframes(track),
			})),
			placements: [],
			labels: [],
		}],
	};
	let completed = false;
	const player = runWithOwner(owner, (): MotionPlayer => useMotion(document, signals.bindings, motionOptions(neonClock())));
	player.onComplete = (): void => { completed = true; };
	const node = mounted.nodes[0];
	const times: float64[] = [];
	const shown: float64[][][] = [];
	const readAll = (): float64[][] => tracks.map((track: LiveTrack): float64[] => track.read(node));
	const sample = (time: float64): void => {
		times.push(time);
		shown.push(readAll());
		const last = shown.length;
		if (!completed || last < 2 || shown[last - 1][0][0] !== shown[last - 2][0][0]) {
			requestFrame(sample);
			return;
		}
		const failures: string[] = [];
		let origin = NaN;
		const moving: int32[] = tracks.map((track: LiveTrack): int32 => 0);
		for (let i: int32 = 1; i < shown.length; i += 1) {
			const frameTime = times[i - 1];
			if (Number.isNaN(origin)) {
				if (shown[i][0][0] > 0.5) { origin = frameTime - shown[i][0][0] * LIVE_MS / 100; } else { continue; }
			}
			const progress = Math.min(1, Math.max(0, (frameTime - origin) / LIVE_MS));
			for (let t: int32 = 0; t < tracks.length; t += 1) {
				const want = tracks[t].want(progress);
				const got = shown[i][t];
				for (let c: int32 = 0; c < want.length; c += 1) {
					if (Math.abs(got[c] - want[c]) > tracks[t].tolerance) {
						failures.push(`live ${tracks[t].property}[${c}] frame ${i} at ${frameTime.toFixed(2)} ms shows ${got[c].toFixed(4)}, want ${want[c].toFixed(4)}`);
					}
				}
				if (progress > 0.05 && progress < 0.95) { moving[t] += 1; }
			}
		}
		const apart = times.length > 1 ? (times[times.length - 1] - times[0]) / (times.length - 1) : 0;
		log(`live choreographer: ${times.length} frames ${apart.toFixed(2)} ms apart`);
		const end = shown[shown.length - 1];
		for (let t: int32 = 0; t < tracks.length; t += 1) {
			const want = tracks[t].want(1);
			log(`live ${tracks[t].property}: ${moving[t]} mid-flight reads, ends at [${end[t].map((v: float64): string => v.toFixed(4)).join(", ")}], want [${want.map((v: float64): string => v.toFixed(4)).join(", ")}]`);
			if (moving[t] < 5) { failures.push(`live ${tracks[t].property} read ${moving[t]} mid-flight values, want at least 5`); }
		}
		player.dispose();
		disposeOwner();
		mounted.dispose();
		done(failures);
	};
	requestFrame(sample);
}

function run(): void {
	if (layerEngine() !== null) {
		log("FAIL a layer engine is installed on Android; the suite measures the evaluator");
		log("NEON_CONFORMANCE failures=1");
		exit(1);
	}
	liveChoreographer((live: string[]): void => {
		const results = runConformance(new AndroidConformance().adapter, conformanceCases(), CONFORMANCE_GOLDEN);
		const failures = live.concat(logTable(results));
		for (const failure of failures) { log("FAIL " + failure); }
		log(`NEON_CONFORMANCE failures=${failures.length}`);
		exit(failures.length as int32);
	});
}

export function MotionConformance(): NeonNode {
	const root: NeonNode = <View style={{ width: 360, height: 200, backgroundColor: "#101820" }}
		ref={(handle: ViewHandle): void => {
			if (started) { return; }
			started = true;
			stageParent = handle.node;
			setTimeout(run, 300);
			setTimeout((): void => {
				log("FAIL timeout");
				log("NEON_CONFORMANCE failures=-1");
				exit(2);
			}, 60000);
		}} />;
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		stageHost = host;
		root(host, parent, before);
	};
}

runApp(MotionConformance);
