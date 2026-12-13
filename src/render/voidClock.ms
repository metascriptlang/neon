import { onCleanup } from "../core/cleanup";
import { RaiseError, createErrorRoute } from "../core/boundary";
import { useContext } from "./context";
import { requestFrame, cancelFrame, frameRequested, frameNow } from "../animation/frame";
import { getVoidAreaContext } from "./voidScope";
import { AreaHub } from "./voidAreaHandle";
import { HostNode } from "./hostTypes";

interface ClockSubscriber {
	active: () => boolean;
	priority: float64;
	advance: (seconds: float64) => void;
}

interface AreaClock {
	hub: AreaHub | null;
	subscribers: ClockSubscriber[];
	pending: int32;
	ticking: boolean;
	generation: int32;
	last: float64;
}

const clocks: AreaClock[] = [];

function anyActive(clock: AreaClock): boolean {
	for (const subscriber of clock.subscribers) {
		if (subscriber.active()) { return true; }
	}
	return false;
}

function cancel(clock: AreaClock): void {
	clock.generation += 1;
	if (clock.pending !== 0) { cancelFrame(clock.pending); clock.pending = 0; }
}

interface ClockSource {
	hub: AreaHub;
	now: () => number;
}

let sources: ClockSource[] = [];

// The time an area's clock reads: the frame time, unless the area belongs to a program with its own clock (a Raiser
// guest's Void, which reads the guest's held or live time), so its motion stands still while that clock is held and
// steps by what an advance moved.
function timeOf(clock: AreaClock, frameTime: number): number {
	for (const source of sources) {
		if (source.hub === clock.hub) { return source.now(); }
	}
	return frameTime;
}

export function setAreaClockSource(hub: AreaHub, now: () => number): () => void {
	for (const source of sources) {
		if (source.hub === hub) { throw new Error("setAreaClockSource: the area already reads another clock"); }
	}
	const entry: ClockSource = { hub, now };
	sources.push(entry);
	for (const clock of clocks) {
		if (clock.hub === hub) { clock.last = now(); }
	}
	return (): void => { sources = sources.filter((other: ClockSource): boolean => other !== entry); };
}

// The clock of a program that owns host nodes in another program's Void host (a Raiser guest's tree): motion the host
// runs for those nodes, a touch fling, reads that clock and ends in that program's settle, so it holds and steps with it.
export interface NodeClock {
	owns: (node: HostNode) => boolean;
	now: () => number;
	settle: (end: () => float64 | null) => () => void;
}

let nodeClocks: NodeClock[] = [];

export function setNodeClock(clock: NodeClock): () => void {
	nodeClocks.push(clock);
	return (): void => { nodeClocks = nodeClocks.filter((other: NodeClock): boolean => other !== clock); };
}

// The clock of the first node on the path, leaf first, that a program owns; null when the host's own frame clock runs it.
export function nodeClockOf(path: HostNode[]): NodeClock | null {
	for (const node of path) {
		for (const clock of nodeClocks) {
			if (clock.owns(node)) { return clock; }
		}
	}
	return null;
}

function schedule(clock: AreaClock): void {
	const token = clock.generation;
	clock.pending = requestFrame((frameTime: number): void => {
		// cancelFrame cannot remove callbacks already copied into the due batch.
		if (token !== clock.generation) { return; }
		const now = timeOf(clock, frameTime);
		clock.pending = 0;
		clock.ticking = true;
		const seconds = Math.max(0.0, now - clock.last) / 1000.0;
		clock.last = now;
		let advanced = false;
		for (const subscriber of clock.subscribers.slice(0)) {
			if (clock.subscribers.indexOf(subscriber) >= 0 && subscriber.active()) {
				subscriber.advance(seconds);
				advanced = true;
			}
		}
		clock.ticking = false;
		const hub = clock.hub;
		if (advanced && hub !== null) { hub.handle.requestFrame(); }
		if (anyActive(clock)) { schedule(clock); }
	});
}

function wake(clock: AreaClock): void {
	if (clock.ticking) { return; }
	if (!anyActive(clock)) { cancel(clock); return; }
	if (clock.pending !== 0 && frameRequested(clock.pending)) { return; }
	clock.last = timeOf(clock, frameNow());
	schedule(clock);
}

function clockOf(hub: AreaHub | null): AreaClock {
	for (const clock of clocks) {
		if (clock.hub === hub) { return clock; }
	}
	const clock: AreaClock = { hub, subscribers: [], pending: 0, ticking: false, generation: 0, last: 0.0 };
	clocks.push(clock);
	return clock;
}

function join(clock: AreaClock, priority: float64, active: () => boolean, advance: (seconds: float64) => void): () => void {
	if (!Number.isFinite(priority)) { throw new Error("useFrame: priority must be a finite number"); }
	const subscriber: ClockSubscriber = { active, priority, advance };
	let at = clock.subscribers.length;
	while (at > 0 && clock.subscribers[at - 1].priority > priority) { at -= 1; }
	clock.subscribers.splice(at, 0, subscriber);
	let live = true;
	onCleanup((): void => {
		live = false;
		clock.subscribers.splice(clock.subscribers.indexOf(subscriber), 1);
		if (clock.subscribers.length > 0) { wake(clock); return; }
		cancel(clock);
		clocks.splice(clocks.indexOf(clock), 1);
	});
	return (): void => { if (live) { wake(clock); } };
}

// One clock per Void area: `advance` runs once per frame while `active` holds, with the seconds
// since the previous tick. `advance` only moves state; scene writes belong in an effect, so a
// failure reaches the owner's error boundary instead of the shared frame. Call the returned wake
// after anything that may change `active`.
export function useVoidClock(
	active: () => boolean,
	advance: (seconds: float64) => void,
): () => void {
	const area = useContext(getVoidAreaContext());
	if (area === null) { throw new Error("useVoidClock: mount within Void"); }
	return join(clockOf(area.hub), 0.0, active, advance);
}

interface FrameUser {
	stopped: boolean;
	wake: (() => void) | null;
}

// Lower `priority` runs first and equal priorities run in mount order, as in R3F's subscriber sort;
// R3F's rule that a positive priority takes over rendering has no counterpart, since a Scene3D
// paints as an area layer. Within Void it ticks on that area's clock and keeps the area painting; elsewhere on one clock
// with no area to paint.
export function useFrame(callback: (dt: number, time: number) => void, priority: float64 = 0.0): void {
	const user: FrameUser = { stopped: false, wake: null };
	const raise = createErrorRoute((): void => {
		user.stopped = false;
		(user.wake as () => void)();
	});
	if (raise === null) { throw new Error("useFrame: call it under an owner (a component or a root); the callback lives as long as that owner"); }
	const area = useContext(getVoidAreaContext());
	const clock = clockOf(area === null ? null : area.hub);
	user.wake = join(clock, priority, (): boolean => !user.stopped, (seconds: float64): void => {
		try {
			callback(seconds, clock.last / 1000.0);
		} catch (e) {
			user.stopped = true;
			(raise as RaiseError)(e);
		}
	});
	(user.wake as () => void)();
}
