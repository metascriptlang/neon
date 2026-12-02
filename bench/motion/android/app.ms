import { runApp } from "../../../src/platform/native/host";
import { nativeViewOf } from "../../../src/platform/native/host";
import { createRoot, runWithOwner } from "../../../src/core/owner";
import { getOwner } from "../../../src/core/runtime";
import { Computation } from "../../../src/core/types";
import { NeonNode } from "../../../src/render/node";
import { View, ViewHandle } from "../../../src/components/primitives";
import { Style } from "../../../src/render/style";
import { render } from "../../../src/render/host";
import { Host, HostNode } from "../../../src/render/hostTypes";
import { requestFrame } from "../../../src/animation/frame";
import { MotionSignals, neonClock, useMotion } from "../../../src/motion/neon";
import { MotionDocument, MotionTrack, ValueKind, linearKeyframe } from "pulse/src/document";
import { MotionPlayer, motionOptions } from "pulse/src/player";
import { benchChildCount, benchKeepAwake, benchLog, benchNativeAnimate, benchNativeStop } from "./bench.h";
import { exit } from "std/process";

when (android) {
	@compile("./bench.c");
}

const SIZES: int32[] = [1, 100, 500, 1000];
const MODES: string[] = ["neon", "objectAnimator", "viewPropertyAnimator"];
const ROUNDS: int32 = 5;
const WARMUP_MS: float64 = 1500;
const WINDOW_MS: float64 = 9000;
const GAP_MS: float64 = 500;
const ANIMATION_MS: float64 = WARMUP_MS + WINDOW_MS + 300;
const TRAVEL_DP: float64 = 24;
const COLUMNS: int32 = 60;
const CELL_DP: float64 = 6;

let stageHost: Host | null = null;
let stageParent: HostNode | null = null;
let started = false;

function log(line: string): void {
	benchLog(line);
}

const FIELD: Style = { position: "absolute", left: 0, top: 0, width: 360, height: 200 };
const BASE: Style = { position: "absolute", width: 4, height: 4, backgroundColor: "#2e86de" };

function place(i: int32): { left: float64; top: float64 } {
	return { left: 10 + (i % COLUMNS) * CELL_DP, top: 20 + Math.floor(i / COLUMNS) * CELL_DP };
}

function neonDocument(count: int32): MotionDocument {
	const tracks: MotionTrack[] = [];
	for (let i: int32 = 0; i < count; i += 1) {
		tracks.push({
			slot: `v${i}`,
			property: "translateX",
			kind: ValueKind.Number,
			keyframes: [linearKeyframe("a", 0, 0), linearKeyframe("b", ANIMATION_MS, TRAVEL_DP)],
		});
		tracks.push({
			slot: `v${i}`,
			property: "opacity",
			kind: ValueKind.Number,
			keyframes: [linearKeyframe("a", 0, 1), linearKeyframe("b", ANIMATION_MS, 0.3)],
		});
	}
	return {
		version: 1,
		root: "main",
		clips: [{ id: "main", duration: ANIMATION_MS, tracks, placements: [], labels: [] }],
	};
}

// render()'s dispose ends the reactive owner but leaves the views attached (as Solid's client render does, which
// also clears its container), so the field is detached through the host.
function mountField(host: Host, parent: HostNode, views: NeonNode[]): () => void {
	let node: HostNode | null = null;
	const dispose = render(<View style={FIELD} ref={(handle: ViewHandle): void => { node = handle.node; }}>{views}</View>, host, parent);
	return (): void => {
		dispose();
		host.removeChild(parent, node as HostNode);
	};
}

// One run of one mode at one size: the views mount, the animation starts, and `stop` takes it all down.
function mount(mode: string, count: int32): () => void {
	const host = stageHost as Host;
	const parent = stageParent as HostNode;
	if (mode === "neon") {
		const signals = new MotionSignals();
		for (let i: int32 = 0; i < count; i += 1) {
			signals.number(`v${i}`, "translateX", 0);
			signals.number(`v${i}`, "opacity", 1);
		}
		const views: NeonNode[] = [];
		for (let i: int32 = 0; i < count; i += 1) {
			const at = place(i);
			const slot = `v${i}`;
			views.push(<View style={[BASE, { left: at.left, top: at.top }, signals.style(slot)]} />);
		}
		const field = mountField(host, parent, views);
		let disposeOwner: () => void = (): void => {};
		const owner = createRoot((release: () => void): Computation | null => {
			disposeOwner = release;
			return getOwner();
		});
		const player = runWithOwner(owner, (): MotionPlayer =>
			useMotion(neonDocument(count), signals.bindings, motionOptions(neonClock())));
		return (): void => {
			player.dispose();
			disposeOwner();
			field();
		};
	}
	const nodes: HostNode[] = [];
	const views: NeonNode[] = [];
	for (let i: int32 = 0; i < count; i += 1) {
		const at = place(i);
		views.push(<View
			ref={(handle: ViewHandle): void => { nodes.push(handle.node); }}
			style={[BASE, { left: at.left, top: at.top }]} />);
	}
	const field = mountField(host, parent, views);
	const code = mode === "objectAnimator" ? 1 : 2;
	for (const node of nodes) { benchNativeAnimate(nativeViewOf(node), code, ANIMATION_MS, TRAVEL_DP); }
	return (): void => {
		benchNativeStop();
		field();
	};
}

function runConfig(index: int32, configs: string[][]): void {
	if (index === configs.length) {
		log("BENCH done");
		exit(0);
		return;
	}
	const mode = configs[index][0];
	const count = parseInt(configs[index][1]) as int32;
	const label = `${mode} ${count}`;
	log(`BENCH mount ${label} round ${configs[index][2]}`);
	const stop = mount(mode, count);
	setTimeout((): void => {
		log(`BENCH window ${label} round ${configs[index][2]}`);
		let ticks: int32 = 0;
		let last: float64 = 0;
		let worst: float64 = 0;
		let counting = mode === "neon";
		const tick = (time: float64): void => {
			if (!counting) { return; }
			ticks += 1;
			if (last > 0) { worst = Math.max(worst, time - last); }
			last = time;
			requestFrame(tick);
		};
		if (counting) { requestFrame(tick); }
		setTimeout((): void => {
			counting = false;
			if (mode === "neon") { log(`BENCH ticks ${ticks} worst gap ${worst.toFixed(1)} ms in ${label} round ${configs[index][2]}`); }
			log(`BENCH end ${label} round ${configs[index][2]}`);
			stop();
			log(`BENCH left ${benchChildCount(nativeViewOf(stageParent as HostNode))} fields after ${label}`);
			setTimeout((): void => { runConfig(index + 1, configs); }, GAP_MS);
		}, WINDOW_MS);
	}, WARMUP_MS);
}

function run(): void {
	const configs: string[][] = [];
	for (let round: int32 = 1; round <= ROUNDS; round += 1) {
		for (let s: int32 = 0; s < SIZES.length; s += 1) {
			const size = SIZES[round % 2 === 1 ? s : SIZES.length - 1 - s];
			for (let m: int32 = 0; m < MODES.length; m += 1) {
				configs.push([MODES[(m + round) % MODES.length], size.toString(), round.toString()]);
			}
		}
	}
	runConfig(0, configs);
}

export function MotionBench(): NeonNode {
	const root: NeonNode = <View style={{ width: 360, height: 200, backgroundColor: "#101820" }}
		ref={(handle: ViewHandle): void => {
			if (started) { return; }
			started = true;
			stageParent = handle.node;
			benchKeepAwake(nativeViewOf(handle.node));
			setTimeout(run, 1000);
		}} />;
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		stageHost = host;
		root(host, parent, before);
	};
}

runApp(MotionBench);
