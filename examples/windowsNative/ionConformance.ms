// Pulse's conformance suite on Neon's Windows host, read from the screen under a controlled clock.
//   msc build examples/windowsNative/ionConformance.ms --output=out/windowsIonConformance.exe
//   desk.sh run ... -- powershell -File examples\windowsNative\consoleIdle.ps1 ^&^& out\windowsIonConformance.exe
// DirectComposition has no clock control and reports no value back, so every case runs on the evaluator route and
// each read is a pixel: translateX is the left edge of a white box over black, opacity the brightness of a white box.

import { runNativeWindow, nativeWindowOptions } from "../../src/platform/windows/ion";
import { createRoot, runWithOwner } from "../../src/core/owner";
import { flush, getOwner } from "../../src/core/runtime";
import { Computation } from "../../src/core/types";
import { NeonNode } from "../../src/render/node";
import { View, ViewHandle } from "../../src/components/primitives";
import { setFrameDriver } from "../../src/animation/frame";
import { MotionSignals, neonClock, useAnimatedValue, useMotion } from "../../src/motion/neon";
import { NativeElementValue, NativeMotionPlayer } from "../../src/motion/native";
import { MotionRoute, TrackRoute } from "../../src/motion/route";
import { LayerEngine, LayerProperty, layerEngine } from "../../src/platform/native/layerEngine";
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
	conformanceTiming,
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
import { CHANNEL, boundDocument } from "../../tests/motion/conformanceBindings";
import { cfPresent, cfScreenScale, cfReadEdge, cfReadBlue, cfClockRate } from "./conformanceHarness.h";
import { exit } from "std/process";

when (windows) {
	@compile("./conformanceHarness.cpp");
	@passL("-lgdi32");
	@passL("-ldwmapi");
}

const TITLE = "Neon conformance on DirectComposition";
const BOX_LEFT: float64 = 10;
const BOX_WIDTH: float64 = 40;
const BOX_HEIGHT: float64 = 30;
const ROW_PITCH: float64 = 40;
const POOL: int32 = 3;
const SPAN: float64 = 400;
const FADE_ROW: float64 = 3;
const BRIGHTNESS_TOLERANCE: float64 = 0.012;
const UNREADABLE: string[] = ["decay"];
const IDENTITY_TRANSFORM: float64[] = [1, 1, 0, 0, 0];
const CALIBRATION: float64[] = [0, 0.1, 0.25, 0.5, 0.75, 0.9, 37.3, 100.37, 199.99];

function rowCentre(row: float64): float64 {
	return 10 + row * ROW_PITCH + BOX_HEIGHT / 2;
}

class Views {
	pool: ViewHandle[] = [];
	fade: ViewHandle | null = null;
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

	present(): void {
		flush();
		cfPresent();
	}

	translateX(index: int32): float64 {
		this.present();
		const edge = cfReadEdge(TITLE, 0, rowCentre(index), SPAN);
		if (Number.isNaN(edge)) { throw new Error(`conformance windows: no box edge on row ${index}`); }
		return edge - BOX_LEFT;
	}

	brightness(): float64 {
		this.present();
		const blue = cfReadBlue(TITLE, BOX_LEFT + BOX_WIDTH / 2, rowCentre(FADE_ROW));
		if (Number.isNaN(blue)) { throw new Error("conformance windows: the fade box could not be read"); }
		return blue;
	}
}

const views = new Views();
const fadeSignals = new MotionSignals();
fadeSignals.number("fade", "opacity", 0);

class Stage {
	fire: ((target: number) => void) | null = null;
	wake: (() => void) | null = null;
	wakeTime: float64 = Infinity;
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
		if (properties.length > POOL) { throw new Error("conformance windows: a case names more properties than the pool holds"); }
		this.policy = policy;
		setFrameDriver({
			now: (): number => views.time * cfClockRate(),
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

	bindings(document: MotionDocument, signals: MotionSignals): MotionBinding[] {
		const slots: string[] = flatten(document).map((writer): string => writer.slot);
		return signals.bindings.filter((binding: MotionBinding): boolean => slots.includes(binding.slot));
	}

	player(document: MotionDocument, signals: MotionSignals, timing: ConformanceTiming, emit: (event: string) => void): ConformancePlayer {
		const player = runWithOwner(this.owner, (): MotionPlayer => useMotion(document, this.bindings(document, signals), {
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
			views.time += ms;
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
		if (index < 0) { throw new Error("conformance windows: unknown property " + property); }
		return views.translateX(index);
	}

	routeFailures(caseName: string): string[] {
		for (const player of this.players.slice(0)) { this.releasePlayer(player); }
		for (const value of this.values.slice(0)) { this.releaseValue(value); }
		routesChecked += this.routes.length as int32;
		return this.routes
			.filter((route: TrackRoute): boolean => route.route !== MotionRoute.Evaluator)
			.map((route: TrackRoute): string => `${caseName}: ${route.slot}.${route.property} reports an engine route under a controlled clock`);
	}

	close(): void {
		this.disposeOwner();
		for (const handle of views.pool) { views.reset(handle); }
		setFrameDriver(null);
	}
}

const routeFailures: string[] = [];
let routesChecked: int32 = 0;

class DirectCompositionConformance {
	stage: Stage | null = null;
	adapter: ConformanceAdapter;
	caseName: string = "";

	constructor() {
		this.adapter = {
			name: "neon direct composition",
			support: (testCase: ConformanceCase): ConformanceSupport => {
				this.caseName = testCase.name;
				return ConformanceSupport.Evaluator;
			},
			begin: (properties: ConformanceProperty[], policy: MotionPolicy): void => {
				this.stage = new Stage(properties, policy);
			},
			player: (document: MotionDocument, timing: ConformanceTiming, emit: (event: string) => void): ConformancePlayer => {
				const stage = this.live();
				return stage.player(boundDocument(document), stage.signals, timing, emit);
			},
			value: (property: string, composition: Composition): ConformanceValue => this.live().value(property, composition),
			clock: (): Clock => neonClock(),
			advanceTo: (time: float64): void => { this.live().advanceTo(time); },
			read: (property: string): float64 => this.live().read(property),
			end: (): void => {
				const stage = this.stage;
				this.stage = null;
				if (stage !== null) {
					for (const failure of stage.routeFailures(this.caseName)) { routeFailures.push(failure); }
					stage.close();
				}
			},
		};
	}

	live(): Stage {
		const stage = this.stage;
		if (stage === null) { throw new Error("conformance windows: no case running"); }
		return stage;
	}
}

function calibrate(): float64 {
	const handle = views.pool[0];
	let worst: float64 = 0;
	for (const target of CALIBRATION) {
		views.engine.write(handle.node, LayerProperty.Transform, [1, 1, target, 0, 0]);
		const shown = views.translateX(0);
		worst = Math.max(worst, Math.abs(shown - target));
		console.log(`calibration translateX ${target} reads ${shown.toFixed(4)}`);
	}
	views.reset(handle);
	return worst;
}

function fadeDocument(): MotionDocument {
	const track = [linearKeyframe("a", 0, 0), linearKeyframe("b", 1000, 1)];
	return {
		version: 1,
		root: "main",
		clips: [{
			id: "main",
			duration: 1000,
			tracks: [{ slot: "fade", property: "opacity", kind: track[0].value.kind, keyframes: track }],
			placements: [],
			labels: [],
		}],
	};
}

function busyWait(ms: float64): void {
	const from = performance.now();
	while (performance.now() - from < ms) {}
}

function steppedFollowsScreen(): string[] {
	const stage = new Stage([], new MotionPolicy());
	const failures: string[] = [];
	const player = stage.player(fadeDocument(), fadeSignals, conformanceTiming(), (event: string): void => {});
	const steps: float64[] = [0, 250, 500, 1000];
	for (const stepped of steps) {
		stage.advanceTo(stepped);
		const shown = views.brightness();
		console.log(`controlled clock at ${stepped} ms: fade box brightness ${shown.toFixed(4)}, want ${(stepped / 1000).toFixed(4)}`);
		if (Math.abs(shown - stepped / 1000) > BRIGHTNESS_TOLERANCE) {
			failures.push(`stepped ${stepped} ms shows brightness ${shown}, want ${stepped / 1000}`);
		}
		if (stepped === 500) {
			busyWait(300);
			const later = views.brightness();
			console.log(`controlled clock held at 500 ms across 300 ms of wall time: ${later.toFixed(4)}`);
			if (Math.abs(later - 0.5) > BRIGHTNESS_TOLERANCE) { failures.push(`wall time moved the stepped fade to ${later}`); }
		}
	}
	player.dispose();
	for (const failure of stage.routeFailures("stepped fade")) { failures.push(failure); }
	stage.close();
	return failures;
}

function run(): void {
	const failures: string[] = [];
	const worst = calibrate();
	const tolerance = Math.max(0.01, Math.ceil(worst * 200) / 100);
	console.log(`pixel reader: worst translateX error ${worst.toFixed(4)} px at ${cfScreenScale(TITLE)}x, tolerance ${tolerance}`);
	const adapter = new DirectCompositionConformance().adapter;
	const cases = conformanceCases().filter((testCase: ConformanceCase): boolean => !UNREADABLE.includes(testCase.name));
	const sharp = cases.filter((testCase: ConformanceCase): boolean => testCase.tolerance < tolerance);
	const loose = cases.filter((testCase: ConformanceCase): boolean => testCase.tolerance >= tolerance);
	const results = runConformance(adapter, sharp, CONFORMANCE_GOLDEN, tolerance).concat(runConformance(adapter, loose, CONFORMANCE_GOLDEN));
	let passed: int32 = 0;
	for (const result of results) {
		const ok = result.failures.length === 0;
		if (ok) { passed += 1; }
		console.log(`${ok ? "ok  " : "FAIL"} ${result.name} [${result.support === ConformanceSupport.Refused ? "Refused" : "Evaluator"}]`);
		for (const failure of result.failures) { failures.push(failure); }
	}
	console.log(`neon direct composition conformance: ${passed}/${results.length} passed; Evaluator ${results.filter((r): boolean => r.support === ConformanceSupport.Evaluator).length}, Refused ${results.filter((r): boolean => r.support === ConformanceSupport.Refused).length}, not readable on screen ${UNREADABLE.join(", ")}`);
	for (const failure of routeFailures) { failures.push(failure); }
	for (const failure of steppedFollowsScreen()) { failures.push(failure); }
	console.log(`track routes reported under the controlled clock: ${routesChecked}, none on an engine route unless listed below`);
	for (const failure of failures) { console.log("FAIL " + failure); }
	exit(failures.length as int32);
}

function App(): NeonNode {
	const slots: int32[] = [0, 1, 2];
	const fadeRef = fadeSignals.ref("fade");
	return <View style={{ width: 420, height: 170, backgroundColor: "#000000" }}
		ref={(handle: ViewHandle): void => {
			if (views.started) { return; }
			views.started = true;
			setTimeout(run, 300);
			setTimeout((): void => {
				console.log("FAIL timeout");
				exit(2);
			}, 120000);
		}}>
		{slots.map((i: int32): NeonNode => <View
			ref={(handle: ViewHandle): void => { views.pool.push(handle); }}
			style={{ position: "absolute", left: BOX_LEFT, top: 10 + i * ROW_PITCH, width: BOX_WIDTH, height: BOX_HEIGHT, backgroundColor: "#ffffff" }} />)}
		<View
			ref={(handle: ViewHandle): void => { views.fade = handle; fadeRef(handle); }}
			style={[{ position: "absolute", left: BOX_LEFT, top: 10 + FADE_ROW * ROW_PITCH, width: BOX_WIDTH, height: BOX_HEIGHT, backgroundColor: "#ffffff" }, fadeSignals.style("fade")]} />
	</View>;
}

const options = nativeWindowOptions(TITLE, 420, 170);
options.topmost = true;
exit(runNativeWindow(options, App, null));
