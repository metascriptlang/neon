// A track handed to DirectComposition with a start and a playhead holds the playhead until the start, then runs
// on its curve and ends where the clip ends; read from the screen, as ionConformance reads it.
//   msc build examples/windowsNative/ionHandover.ms --output=out/windowsIonHandover.exe
//   A hands opacity 0 -> 1 over 1000 ms at playhead 500 ms with a 400 ms start. B, C and D release a player from a
//   stepped clock back to the wall (C with the stepped clock ahead of the wall) and check the hand-over Neon makes.

import { runNativeWindow, nativeWindowOptions } from "../../src/platform/windows/ion";
import { createRoot } from "../../src/core/owner";
import { getOwner } from "../../src/core/runtime";
import { Computation } from "../../src/core/types";
import { NeonNode } from "../../src/render/node";
import { HostNode } from "../../src/render/hostTypes";
import { View, ViewHandle } from "../../src/components/primitives";
import { setFrameDriver } from "../../src/animation/frame";
import { MotionSignals, neonClock, useMotion } from "../../src/motion/neon";
import {
	LayerEngine,
	LayerProperty,
	LayerTiming,
	installLayerEngine,
	layerEngine,
} from "../../src/platform/native/layerEngine";
import { MotionDocument, linearKeyframe } from "pulse/src/document";
import { MotionPlayer, motionOptions } from "pulse/src/player";
import { CONFORMANCE_FRAME_MS } from "pulse/src/headless";
import { cfPresent, cfReadBlue } from "./conformanceHarness.h";
import { exit } from "std/process";

when (windows) {
	@compile("./conformanceHarness.cpp");
	@passL("-lgdi32");
	@passL("-ldwmapi");
}

const TITLE = "Neon hand-over on DirectComposition";
const BOX_LEFT: float64 = 10;
const BOX_WIDTH: float64 = 40;
const BOX_HEIGHT: float64 = 30;
const ROW_PITCH: float64 = 40;
const TOLERANCE: float64 = 0.04;
const HOLD_TOLERANCE: float64 = 0.02;
const SETTLE_MS: float64 = 1500;

class Boxes {
	handles: ViewHandle[] = [];
	started: boolean = false;
	failures: int32 = 0;
}

const boxes = new Boxes();
const releaseSignals: MotionSignals[] = [new MotionSignals(), new MotionSignals(), new MotionSignals()];
for (const signals of releaseSignals) { signals.number("fade", "opacity", 0); }

function expect(name: string, ok: boolean, detail: string): void {
	console.log(`${ok ? "ok  " : "FAIL"} ${name}: ${detail}`);
	if (!ok) { boxes.failures += 1; }
}

function blueAt(row: int32): float64 {
	const blue = cfReadBlue(TITLE, BOX_LEFT + BOX_WIDTH / 2, 10 + (row as float64) * ROW_PITCH + BOX_HEIGHT / 2);
	if (Number.isNaN(blue)) { throw new Error(`ionHandover: row ${row} could not be read`); }
	return blue;
}

function sampleLater(row: int32, from: float64, offsets: float64[], done: (shown: float64[], at: float64[]) => void): void {
	const shown: float64[] = [];
	const at: float64[] = [];
	for (const offset of offsets) {
		setTimeout((): void => {
			at.push(performance.now() - from);
			shown.push(blueAt(row));
			if (shown.length === offsets.length) { done(shown, at); }
		}, offset);
	}
}

function predicted(timing: LayerTiming, durationMs: float64, t: float64): float64 {
	const active = timing.offsetMs + Math.max(0, t + timing.lagMs - timing.startMs) * timing.speed;
	return Math.min(active / durationMs, 1);
}

function checkTrace(name: string, timing: LayerTiming, durationMs: float64, shown: float64[], at: float64[]): void {
	let worst: float64 = 0;
	for (let i: int32 = 0; i < shown.length; i += 1) {
		const want = predicted(timing, durationMs, at[i]);
		worst = Math.max(worst, Math.abs(shown[i] - want));
		console.log(`${name} at ${at[i].toFixed(0)} ms shows ${shown[i].toFixed(4)}, want ${want.toFixed(4)}`);
	}
	expect(`${name} follows the hold-then-run curve`, worst < TOLERANCE, `worst ${worst.toFixed(4)}`);
}

function engine(): LayerEngine {
	return layerEngine() as LayerEngine;
}

function directHandover(next: () => void): void {
	const node = boxes.handles[0].node;
	const timing: LayerTiming = { durationMs: 1000, repeatCount: 1, autoreverses: false, startMs: 400, offsetMs: 500, speed: 1, lagMs: 0 };
	const from = performance.now();
	engine().write(node, LayerProperty.Opacity, [1]);
	engine().animate(node, LayerProperty.Opacity, [0, 1], [0, 1], timing);
	sampleLater(0, from, [100, 250, 600, 800, 1200], (shown: float64[], at: float64[]): void => {
		checkTrace("A", timing, 1000, shown, at);
		expect("A holds the playhead before its start", Math.abs(shown[0] - 0.5) < HOLD_TOLERANCE && Math.abs(shown[1] - 0.5) < HOLD_TOLERANCE, `${shown[0].toFixed(4)} ${shown[1].toFixed(4)}`);
		expect("A ends on the clip's end value", Math.abs(shown[4] - 1) < HOLD_TOLERANCE, `${shown[4].toFixed(4)}`);
		next();
	});
}

function fadeDocument(): MotionDocument {
	const track = [linearKeyframe("a", 0, 0), linearKeyframe("b", 2000, 1)];
	return {
		version: 1,
		root: "main",
		clips: [{
			id: "main",
			duration: 2000,
			tracks: [{ slot: "fade", property: "opacity", kind: track[0].value.kind, keyframes: track }],
			placements: [],
			labels: [],
		}],
	};
}

function releaseFromStepped(row: int32, signals: MotionSignals, base: float64, name: string, next: () => void): void {
	let time = base;
	let fire: ((target: number) => void) | null = null;
	let wake: (() => void) | null = null;
	let wakeTime = Infinity;
	setFrameDriver({
		now: (): number => time,
		schedule: (callback: (target: number) => void): void => { fire = callback; },
		wakeAt: (at: number, callback: () => void): (() => void) => {
			wakeTime = at;
			wake = callback;
			return (): void => { wake = null; wakeTime = Infinity; };
		},
	});
	const real = engine();
	const handed: LayerTiming[] = [];
	installLayerEngine({
		...real,
		animate: (node: HostNode, property: LayerProperty, keyTimes: float64[], values: float64[], timing: LayerTiming): void => {
			handed.push(timing);
			real.animate(node, property, keyTimes, values, timing);
		},
	});
	let player: MotionPlayer | null = null;
	let dispose: () => void = (): void => {};
	createRoot((disposeRoot: () => void): Computation | null => {
		dispose = disposeRoot;
		signals.ref("fade")(boxes.handles[row]);
		player = useMotion(fadeDocument(), signals.bindings, motionOptions(neonClock()));
		return getOwner();
	});
	const end = base + 1000;
	while (time < end) {
		time += Math.min(CONFORMANCE_FRAME_MS, end - time);
		const due = wake;
		if (due !== null && time >= wakeTime) { wake = null; wakeTime = Infinity; due(); }
		const fired = fire;
		fire = null;
		if (fired !== null) { fired(time); }
	}
	flushScreen();
	const steppedShown = blueAt(row);
	expect(`${name} shows the stepped playhead before release`, Math.abs(steppedShown - 0.5) < TOLERANCE, `${steppedShown.toFixed(4)}`);
	const before = handed.length;
	const from = performance.now();
	setFrameDriver(null);
	installLayerEngine(real);
	if (handed.length === before) {
		console.log(`${name} made no layer animation on release`);
		sampleLater(row, from, [60, 300, 600, 1200], (shown: float64[], at: float64[]): void => {
			for (let i: int32 = 0; i < shown.length; i += 1) { console.log(`${name} at ${at[i].toFixed(0)} ms shows ${shown[i].toFixed(4)}`); }
			expect(`${name} never shows a value before its playhead`, shown[0] >= 0.5 - HOLD_TOLERANCE, `${shown[0].toFixed(4)}`);
			expect(`${name} ends on the clip's end value`, Math.abs(shown[3] - 1) < HOLD_TOLERANCE, `${shown[3].toFixed(4)}`);
			dispose();
			next();
		});
		return;
	}
	const timing = handed[handed.length - 1];
	console.log(`${name} handed startMs ${timing.startMs.toFixed(1)} offsetMs ${timing.offsetMs.toFixed(1)} lagMs ${timing.lagMs.toFixed(1)} speed ${timing.speed}`);
	const remaining = (2000 - timing.offsetMs) / timing.speed;
	const offsets: float64[] = [60, Math.max(60, timing.startMs - 200), timing.startMs + remaining * 0.3, timing.startMs + remaining * 0.6, timing.startMs + remaining + 300];
	sampleLater(row, from, offsets, (shown: float64[], at: float64[]): void => {
		checkTrace(name, timing, 2000, shown, at);
		expect(`${name} is not ahead of its playhead`, shown[0] <= 0.5 + 0.1 + HOLD_TOLERANCE, `${shown[0].toFixed(4)}`);
		if (timing.startMs > 200) {
			expect(`${name} holds the playhead until the wall catches up`, Math.abs(shown[1] - 0.5) < HOLD_TOLERANCE, `${shown[1].toFixed(4)}`);
		}
		expect(`${name} ends on the clip's end value`, Math.abs(shown[4] - 1) < HOLD_TOLERANCE, `${shown[4].toFixed(4)}`);
		dispose();
		next();
	});
}

function flushScreen(): void {
	cfPresent();
}

function run(): void {
	directHandover((): void => {
		releaseFromStepped(1, releaseSignals[0], 0, "B stepped clock earlier than the wall", (): void => {
			releaseFromStepped(2, releaseSignals[1], performance.now() + 5000, "C stepped clock ahead of the wall", (): void => {
				releaseFromStepped(3, releaseSignals[2], performance.now() + 800, "D stepped clock a little ahead of the wall", (): void => {
					console.log(`failures ${boxes.failures}`);
					exit(boxes.failures);
				});
			});
		});
	});
}

function App(): NeonNode {
	const rows: int32[] = [0, 1, 2, 3];
	return <View style={{ width: 120, height: 170, backgroundColor: "#000000" }}
		ref={(handle: ViewHandle): void => {
			if (boxes.started) { return; }
			boxes.started = true;
			setTimeout(run, 300);
			setTimeout((): void => {
				console.log("FAIL timeout");
				exit(2);
			}, 60000);
		}}>
		{rows.map((i: int32): NeonNode => <View
			ref={(handle: ViewHandle): void => { boxes.handles.push(handle); }}
			style={[{ position: "absolute", left: BOX_LEFT, top: 10 + (i as float64) * ROW_PITCH, width: BOX_WIDTH, height: BOX_HEIGHT, backgroundColor: "#ffffff" },
				i === 0 ? { opacity: 0 } : releaseSignals[i - 1].style("fade")]} />)}
	</View>;
}

const options = nativeWindowOptions(TITLE, 120, 170);
options.topmost = true;
exit(runNativeWindow(options, App, null));
