import { nativeViewOf } from "../../src/platform/native/host";
import {
	motionAddWallAnimation,
	motionCommit,
	motionSampleLater,
	motionSampleWallLater,
	motionSamplesReady,
	motionSampledAtMs,
	motionSampledOpacity,
	motionSampledX,
} from "./harness.h";
import { createRoot, runWithOwner } from "../../src/core/owner";
import { getOwner } from "../../src/core/runtime";
import { Computation } from "../../src/core/types";
import { NeonNode } from "../../src/render/node";
import { View, ViewHandle } from "../../src/components/primitives";
import { setFrameDriver } from "../../src/animation/frame";
import { MotionSignals, neonClock, useAnimatedValue, useMotion } from "../../src/motion/neon";
import { NativeElementValue, NativeMotionPlayer } from "../../src/motion/native";
import { MotionRoute, TrackRoute } from "../../src/motion/route";
import { LayerComponent, LayerEngine, LayerProperty, layerEngine } from "../../src/platform/native/layerEngine";
import { presentedComponent } from "../../src/platform/native/layerMotion";
import { Clock } from "pulse/src/clock";
import { flatten } from "pulse/src/compose";
import {
	ConformanceAdapter,
	ConformanceCase,
	ConformancePlayer,
	ConformanceProperty,
	ConformanceSupport,
	ConformanceTiming,
	ConformanceValue,
	runConformance,
} from "pulse/src/conformance";
import { conformanceCases } from "pulse/src/conformanceCases";
import { CONFORMANCE_GOLDEN } from "pulse/src/conformanceGolden";
import { CONFORMANCE_FRAME_MS } from "pulse/src/headless";
import { MotionDocument, linearKeyframe } from "pulse/src/document";
import { MotionBinding, MotionPlayer, motionOptions } from "pulse/src/player";
import { MotionPolicy } from "pulse/src/policy";
import { Composition } from "pulse/src/target";
import { AnimatedValue, AnimationSpec } from "pulse/src/value";
import { CHANNEL, boundDocument, conformanceReport } from "../../tests/motion/conformanceBindings";
import { layerSupport } from "../../tests/platform/layerClassification";
import { exit } from "std/process";

when (neonSwiftUI) {
	@compile("./harness.m", "-fobjc-arc -DNEON_SWIFTUI");
} else when (macos || ios) {
	@compile("./harness.m", "-fobjc-arc");
}

const POOL: int32 = 3;
const IDENTITY_TRANSFORM: float64[] = [1, 1, 0, 0, 0];

class Views {
	pool: ViewHandle[] = [];
	time: float64 = 0;
	started: boolean = false;

	get engine(): LayerEngine {
		return layerEngine() as LayerEngine;
	}

	reset(handle: ViewHandle): void {
		this.engine.remove(handle.node, LayerProperty.Transform);
		this.engine.remove(handle.node, LayerProperty.Opacity);
		this.engine.write(handle.node, LayerProperty.Transform, IDENTITY_TRANSFORM);
	}

	step(ms: float64): void {
		this.time += ms;
		motionCommit();
	}
}

const views = new Views();

const routeFailures: string[] = [];

// The frame driver's clock is stepped, so the engine's own hold sets each handed animation's time
// and real Core Animation evaluates each presentation layer at the conformance time.
class Stage {
	fire: ((target: number) => void) | null = null;
	wake: (() => void) | null = null;
	wakeTime: float64 = Infinity;
	origin: float64;
	at: float64 = 0;
	policy: MotionPolicy;
	signals: MotionSignals = new MotionSignals();
	names: string[] = [];
	owner: Computation | null = null;
	disposeOwner: () => void = (): void => {};
	players: MotionPlayer[] = [];
	values: AnimatedValue[] = [];
	routes: TrackRoute[] = [];

	constructor(properties: ConformanceProperty[], policy: MotionPolicy) {
		if (properties.length > POOL) { throw new Error("conformance ca: a case names more properties than the pool holds"); }
		this.policy = policy;
		this.origin = views.time;
		setFrameDriver({
			now: (): number => views.time,
			schedule: (fire: (target: number) => void): void => { this.fire = fire; },
			wakeAt: (time: number, wake: () => void): (() => void) => {
				this.wakeTime = time;
				this.wake = wake;
				return (): void => { this.wake = null; this.wakeTime = Infinity; };
			},
		});
		this.owner = createRoot((dispose: () => void): Computation | null => {
			this.disposeOwner = dispose;
			for (let i: int32 = 0; i < properties.length; i += 1) {
				const name = properties[i].name;
				this.names.push(name);
				this.signals.number(name, CHANNEL, properties[i].initial);
				views.reset(views.pool[i]);
				this.signals.ref(name)(views.pool[i]);
			}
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
		if (player instanceof NativeMotionPlayer) { this.players.push(player); }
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
			dispose: (): void => {
				this.releasePlayer(player);
				player.dispose();
			},
		};
	}

	value(property: string, composition: Composition): ConformanceValue {
		const target = this.signals.target(property, CHANNEL);
		const initial = this.read(property);
		const value = runWithOwner(this.owner, (): AnimatedValue => {
			const [_, made] = useAnimatedValue(initial, this.policy, target, composition);
			return made;
		});
		if (value instanceof NativeElementValue) { this.values.push(value); }
		return {
			get: (): float64 => value.get(),
			set: (next: float64): void => { value.set(next); },
			animate: (spec: AnimationSpec, onEnd: ((finished: boolean) => void) | null): void => {
				value.animate(spec, onEnd);
			},
			cancel: (): void => { value.cancel(); },
			dispose: (): void => {
				this.releaseValue(value);
				value.dispose();
			},
			subscribe: (callback: (next: float64) => void): (() => void) => value.subscribe(callback),
		};
	}

	releasePlayer(done: MotionPlayer): void {
		if (!this.players.includes(done)) { return; }
		for (const route of (done as NativeMotionPlayer).routes()) { this.routes.push(route); }
		this.players = this.players.filter((player: MotionPlayer): boolean => player !== done);
	}

	releaseValue(done: AnimatedValue): void {
		if (!this.values.includes(done)) { return; }
		this.routes.push((done as NativeElementValue).route());
		this.values = this.values.filter((value: AnimatedValue): boolean => value !== done);
	}

	advanceTo(time: float64): void {
		while (this.at < time) {
			const ms = Math.min(CONFORMANCE_FRAME_MS, time - this.at);
			this.at += ms;
			views.step(ms);
			const wake = this.wake;
			if (wake !== null && views.time >= this.wakeTime) {
				this.wake = null;
				this.wakeTime = Infinity;
				wake();
			}
			const fire = this.fire;
			this.fire = null;
			if (fire !== null) { fire(views.time); }
		}
	}

	read(property: string): float64 {
		const index = this.names.indexOf(property) as int32;
		if (index < 0) { throw new Error("conformance ca: unknown property " + property); }
		motionCommit();
		return presentedComponent(nativeViewOf(views.pool[index].node), LayerComponent.TranslateX);
	}

	routeFailures(caseName: string): string[] {
		for (const player of this.players.slice(0)) { this.releasePlayer(player); }
		for (const value of this.values.slice(0)) { this.releaseValue(value); }
		return this.routes
			.filter((route: TrackRoute): boolean => route.route === MotionRoute.Evaluator)
			.map((route: TrackRoute): string => `${caseName}: ${route.slot}.${route.property} is on the evaluator, ${route.reason}`);
	}

	close(): void {
		this.disposeOwner();
		for (const handle of views.pool) { views.reset(handle); }
		setFrameDriver(null);
	}
}

class CoreAnimationConformance {
	stage: Stage | null = null;
	adapter: ConformanceAdapter;
	engineCase: string = "";

	constructor() {
		this.adapter = {
			name: "neon core animation",
			support: (testCase: ConformanceCase): ConformanceSupport => {
				const support = layerSupport(testCase);
				this.engineCase = support === ConformanceSupport.Engine ? testCase.name : "";
				return support;
			},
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
				if (stage !== null) {
					if (this.engineCase !== "") {
						for (const failure of stage.routeFailures(this.engineCase)) { routeFailures.push(failure); }
					}
					stage.close();
				}
			},
		};
	}

	live(): Stage {
		const stage = this.stage;
		if (stage === null) { throw new Error("conformance ca: no case running"); }
		return stage;
	}
}

// A clip handed over at its half while the app thread stops ticking: the layer must hold the end once the
// remaining half has played, where a timeOffset playhead would wrap back to the clip's start.
function midClipHandover(): string[] {
	const stage = new Stage([{ name: "box.x", initial: 0 }], new MotionPolicy());
	const track = [linearKeyframe("a", 0, 0), linearKeyframe("b", 1000, 100)];
	const document: MotionDocument = {
		version: 1,
		root: "main",
		clips: [{
			id: "main",
			duration: 1000,
			tracks: [{ slot: "box", property: "x", kind: track[0].value.kind, keyframes: track }],
			placements: [],
			labels: [],
		}],
	};
	const player = stage.player(document, {
		delay: 0,
		repeat: 0,
		repeatDelay: 0,
		yoyo: false,
		timeScale: 1,
		paused: true,
		composition: Composition.Replace,
		timeline: null,
	}, (event: string): void => {});
	stage.advanceTo(16);
	player.seek(500, true);
	player.play();
	const failures: string[] = [];
	const samples: float64[][] = [[300, 80], [700, 100]];
	let played: float64 = 0;
	for (const sample of samples) {
		stage.advanceTo(stage.at + sample[0] - played);
		played = sample[0];
		const shown = stage.read("box.x");
		console.log(`mid-clip handover +${sample[0]} ms: presented ${shown.toFixed(3)}, want ${sample[1]}`);
		if (Math.abs(shown - sample[1]) > 0.5) { failures.push(`mid-clip handover at +${sample[0]} ms shows ${shown}, want ${sample[1]}`); }
	}
	player.dispose();
	stage.close();
	return failures;
}

const WALL_FADE_MS: float64 = 2000;
const BLOCK_MS: float64 = 300;

function blockMain(): float64 {
	const from = performance.now();
	while (performance.now() - from < BLOCK_MS) {}
	return performance.now() - from;
}

// A handed track held at a stepped time shows the same value across wall time, while a plain animation on
// another layer, which no Neon track owns, keeps advancing on the wall.
function unmanagedMotionKeepsWall(): string[] {
	const stage = new Stage([{ name: "box.x", initial: 0 }], new MotionPolicy());
	const track = [linearKeyframe("a", 0, 0), linearKeyframe("b", 1000, 100)];
	const document: MotionDocument = {
		version: 1,
		root: "main",
		clips: [{
			id: "main",
			duration: 1000,
			tracks: [{ slot: "box", property: "x", kind: track[0].value.kind, keyframes: track }],
			placements: [],
			labels: [],
		}],
	};
	const player = stage.player(document, {
		delay: 0,
		repeat: 0,
		repeatDelay: 0,
		yoyo: false,
		timeScale: 1,
		paused: false,
		composition: Composition.Replace,
		timeline: null,
	}, (event: string): void => {});
	stage.advanceTo(500);
	const failures: string[] = [];
	const held = nativeViewOf(views.pool[0].node);
	motionAddWallAnimation(held, WALL_FADE_MS);
	motionSampleWallLater(50, 250);
	const wallBlock = blockMain();
	const wallFirst = motionSampledOpacity(0);
	const wallSecond = motionSampledOpacity(1);
	const wallApart = motionSampledAtMs(1) - motionSampledAtMs(0);
	console.log(`wall motion over ${wallApart.toFixed(1)} ms of a ${wallBlock.toFixed(1)} ms block: ${wallFirst.toFixed(4)} -> ${wallSecond.toFixed(4)}`);
	if (motionSamplesReady() !== 1 || Math.abs(wallSecond - wallFirst - wallApart / WALL_FADE_MS) > 0.02) {
		failures.push(`unmanaged motion advanced ${(wallSecond - wallFirst).toFixed(4)}, want ${(wallApart / WALL_FADE_MS).toFixed(4)}`);
	}
	motionSampleLater(held, 50, 250);
	blockMain();
	const heldFirst = motionSampledX(0);
	const heldSecond = motionSampledX(1);
	console.log(`held track at a stepped 500 ms shows translateX ${heldFirst.toFixed(3)} then ${heldSecond.toFixed(3)} across wall time`);
	if (Math.abs(heldFirst - 50) > 0.5 || heldFirst !== heldSecond) {
		failures.push(`held track shows translateX ${heldFirst} then ${heldSecond}, want 50 both times`);
	}
	player.dispose();
	stage.close();
	return failures;
}

function run(): void {
	views.step(0);
	const results = runConformance(new CoreAnimationConformance().adapter, conformanceCases(), CONFORMANCE_GOLDEN);
	const failures = conformanceReport("neon core animation", results).concat(routeFailures).concat(midClipHandover()).concat(unmanagedMotionKeepsWall());
	for (const failure of failures) { console.log("FAIL " + failure); }
	exit(failures.length as int32);
}

export function MotionConformance(): NeonNode {
	const slots: int32[] = [0, 1, 2];
	return <View style={{ width: 360, height: 200, backgroundColor: "#101820" }}
		ref={(handle: ViewHandle): void => {
			if (views.started) { return; }
			views.started = true;
			setTimeout(run, 300);
			setTimeout((): void => {
				console.log("FAIL timeout");
				exit(2);
			}, 60000);
		}}>
		{slots.map((i: int32): NeonNode => <View
			ref={(handle: ViewHandle): void => { views.pool.push(handle); }}
			style={{ position: "absolute", left: 20 + i * 110, top: 50, width: 90, height: 90, backgroundColor: "#2e86de" }} />)}
	</View>;
}
