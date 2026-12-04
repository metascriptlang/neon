import { nativeViewOf } from "../../../src/platform/native/host";
import { createRoot, runWithOwner } from "../../../src/core/owner";
import { getOwner } from "../../../src/core/runtime";
import { Computation } from "../../../src/core/types";
import { NeonNode } from "../../../src/render/node";
import { View, ViewHandle } from "../../../src/components/primitives";
import { Style } from "../../../src/render/style";
import { render } from "../../../src/render/host";
import { Host, HostNode } from "../../../src/render/hostTypes";
import { MotionSignals, neonClock, useMotion } from "../../../src/motion/neon";
import { MotionDocument, MotionTrack, ValueKind, linearKeyframe } from "pulse/src/document";
import { MotionPlayer, motionOptions } from "pulse/src/player";
import { benchKeepAwake, benchLog, benchNativeAnimate, benchNativeStop } from "./bench.h";

when (android) {
	@compile("./bench.c");
}

export const ANIMATION_MS: float64 = 11000;
export const TRAVEL_DP: float64 = 24;
const COLUMNS: int32 = 60;
const CELL_DP: float64 = 6;

let stageHost: Host | null = null;
let stageParent: HostNode | null = null;
let started = false;

export function stageRoot(): HostNode { return stageParent as HostNode; }

export function log(line: string): void {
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
export function mount(mode: string, count: int32): () => void {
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

export function stageApp(onReady: () => void): NeonNode {
	const root: NeonNode = <View style={{ width: 360, height: 200, backgroundColor: "#101820" }}
		ref={(handle: ViewHandle): void => {
			if (started) { return; }
			started = true;
			stageParent = handle.node;
			benchKeepAwake(nativeViewOf(handle.node));
			setTimeout(onReady, 1000);
		}} />;
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		stageHost = host;
		root(host, parent, before);
	};
}
