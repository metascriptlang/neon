import { holdClock, advanceClock, releaseClock, nextTimerDueMs } from "std/clock";
import { FrameDriver, currentFrameDriver, retimeFrameDriver } from "./frame";

// The native counterpart of the guest clock (src/platform/raiser/native.ms holdGuestClock): msc's std/clock holds the
// home loop's timers and performance.now(), and the frames run on the held grid heldAt + k * 1000 / 60, as Exact
// presents virtual frames inside an advance. Debug builds on the C backend only, as std/clock is.

class HeldFrames {
	heldAt: number;
	lastFrame: number;
	frames: int32 = 0;
	live: FrameDriver;
	pending: ((target: number) => void) | null = null;

	constructor(heldAt: number, live: FrameDriver) {
		this.heldAt = heldAt;
		this.lastFrame = heldAt;
		this.live = live;
	}
}

export interface NativeAdvance {
	nowMs: number;
	frames: int32;
}

let held: HeldFrames | null = null;

function gridFrame(h: HeldFrames, k: number): number {
	return h.heldAt + k * 1000 / 60;
}

// A held timer fires on a whole millisecond, so a delay is rounded up: one rounded down would fire before its frame and
// ask again, until std/clock refuses the advance at 4096 timers.
function heldDelay(time: number): number {
	return Math.ceil(Math.max(0, time - performance.now()));
}

function nextFrame(h: HeldFrames): number {
	const now = performance.now();
	let k = Math.floor((now - h.heldAt) * 60 / 1000);
	while (gridFrame(h, k) < now || gridFrame(h, k) <= h.lastFrame) { k = k + 1; }
	return gridFrame(h, k);
}

function heldWake(time: number, wake: () => void): () => void {
	const timer = setTimeout(wake, heldDelay(time));
	return (): void => { clearTimeout(timer); };
}

// A held frame is no timer: the driver keeps the frame asked for, and advanceNativeClock presents it at its grid
// time, as Exact presents virtual frames inside a seek (Agent.swift:1118-1133). So only the app's own timers make
// an advance wait for I/O in flight, which std/clock does since msc eb094108a5c2.
function heldDriver(h: HeldFrames): FrameDriver {
	return {
		now: (): number => performance.now(),
		schedule: (fire: (target: number) => void): void => { h.pending = fire; },
		wakeAt: heldWake,
	};
}

export function holdNativeClock(epochMs: number): void {
	if (held !== null) { throw new Error("holdNativeClock: the clock is already held"); }
	holdClock(epochMs);
	const h = new HeldFrames(performance.now(), currentFrameDriver());
	held = h;
	retimeFrameDriver(heldDriver(h));
}

const STEP_LIMIT: int32 = 100000;

export function advanceNativeClock(toMs: number): NativeAdvance {
	const h = held;
	if (h === null) { throw new Error("advanceNativeClock: the clock is not held; call holdNativeClock first"); }
	const frames = h as HeldFrames;
	const start = performance.now();
	if (!(toMs >= start)) { throw new Error(`advanceNativeClock: ${toMs} is before the held clock's ${start}`); }
	const before = frames.frames;
	for (let step: int32 = 0; step < STEP_LIMIT; step++) {
		const now = performance.now();
		const due = nextTimerDueMs();
		const timerAt = due < 0 ? Infinity : Math.max(due, now);
		const frameAt = frames.pending === null ? Infinity : nextFrame(frames);
		const at = Math.min(timerAt, frameAt);
		if (at > toMs) {
			advanceClock(toMs - now);
			return { nowMs: performance.now(), frames: frames.frames - before };
		}
		advanceClock(at - now);
		const fire = frames.pending;
		if (fire !== null && frameAt === at) {
			frames.pending = null;
			frames.lastFrame = at;
			frames.frames = frames.frames + 1;
			(fire as (target: number) => void)(at);
		}
	}
	throw new Error(`advanceNativeClock: ${STEP_LIMIT} steps did not reach ${toMs}; a timer or a frame keeps falling due at the held time`);
}

const CATCH_UP_POLL_MS = 16;

function catchUpWake(time: number, wake: () => void): () => void {
	const timer = setTimeout(wake, Math.max(0, time - performance.now()));
	return (): void => { clearTimeout(timer); };
}

// After a release, std/clock floors performance.now() at the held time until the wall passes it, so nothing goes back.
// Until then the frames keep a driver that is not the wall's: the frame clock stands still, and motion/native keeps
// Core Animation held at the same time instead of letting it run on media time ahead of the model.
function catchUp(live: FrameDriver, floor: number): void {
	const driver: FrameDriver = {
		now: (): number => performance.now(),
		schedule: live.schedule,
		wakeAt: catchUpWake,
	};
	retimeFrameDriver(driver);
	const check = (): void => {
		if (currentFrameDriver() !== driver) { return; }
		if (performance.now() > floor) {
			retimeFrameDriver(live);
			return;
		}
		setTimeout(check, CATCH_UP_POLL_MS);
	};
	setTimeout(check, CATCH_UP_POLL_MS);
}

export function releaseNativeClock(): void {
	const h = held;
	if (h === null) { throw new Error("releaseNativeClock: the clock is not held"); }
	held = null;
	const floor = performance.now();
	releaseClock();
	const live = (h as HeldFrames).live;
	if (performance.now() > floor) {
		retimeFrameDriver(live);
	} else {
		catchUp(live, floor);
	}
}
