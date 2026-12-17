import { flush } from "../core/runtime";

when (!js && !raiser) {
	import { neonFrameDrainJobs } from "./frameJobs.h";
}

export interface FrameDriver {
	now: () => number;
	schedule: (fire: (target: number) => void) => void;
	wakeAt: (time: number, wake: () => void) => (() => void);
}

interface FrameRequest {
	id: int32;
	callback: (time: number) => void;
	live: boolean;
	due: number;
	kept: boolean;
}

interface DeferredFrame {
	time: number;
	request: FrameRequest;
}

// The fallback frame rate when no display rate can be read: 60 Hz, on a grid of wall-clock times so it never drifts.
const NATIVE_FRAME_MS = 1000.0 / 60.0;
// A test's frame: whole milliseconds, so a test reads its times as written (six steps are 96 ms).
const MANUAL_FRAME_MS = 16;
const MAX_TIMER_DELAY_MS = 2147483647;

// The next frame of the fallback driver after `now`: the next mark of its 60 Hz grid, so a late timer does not push
// the frames after it.
export function nextNativeFrameAt(now: number): number {
	return (Math.floor(now / NATIVE_FRAME_MS) + 1) * NATIVE_FRAME_MS;
}

export function wallClockWake(time: number, wake: () => void): () => void {
	const delay = Math.min(MAX_TIMER_DELAY_MS, Math.max(0, time - performance.now()));
	const timer = setTimeout(wake, delay);
	return (): void => { clearTimeout(timer); };
}

when (js) {
	extern function requestAnimationFrame(callback: (time: number) => void): number;

	function platformDriver(): FrameDriver {
		return {
			now: (): number => performance.now(),
			schedule: (fire: (target: number) => void): void => {
				requestAnimationFrame((time: number): void => { fire(time); });
			},
			wakeAt: wallClockWake,
		};
	}
} else {
	// Not vsync-aligned: WORKAROUND.md N1.
	function platformDriver(): FrameDriver {
		return {
			now: (): number => performance.now(),
			schedule: (fire: (target: number) => void): void => {
				const now = performance.now();
				setTimeout((): void => { fire(performance.now()); }, nextNativeFrameAt(now) - now);
			},
			wakeAt: wallClockWake,
		};
	}
}

let driver: FrameDriver | null = null;
let pending: FrameRequest[] = [];
let pendingInput: FrameRequest[] = [];
let deferred: DeferredFrame[] = [];
const requests = new Map<int32, FrameRequest>();
let cancelWake: (() => void) | null = null;
let wakeTime = Infinity;
let scheduled = false;
let nextId: int32 = 1;
let generation: int32 = 0;
let lastFrameTime = -Infinity;
let requestedAt = -Infinity;

let defaulted = false;

function currentDriver(): FrameDriver {
	if (driver === null) {
		driver = platformDriver();
		defaulted = true;
	}
	return driver as FrameDriver;
}

let driverListeners: (() => void)[] = [];

export function onFrameDriverChange(listener: () => void): () => void {
	driverListeners.push(listener);
	return (): void => {
		driverListeners = driverListeners.filter((entry: () => void): boolean => entry !== listener);
	};
}

function notifyDriverChange(): void {
	for (const listener of driverListeners.slice(0)) { listener(); }
}

export function setFrameDriver(next: FrameDriver | null): void {
	stopWake();
	deferred = [];
	requests.clear();
	driver = next;
	defaulted = false;
	pending = [];
	pendingInput = [];
	scheduled = false;
	generation += 1;
	lastFrameTime = -Infinity;
	requestedAt = -Infinity;
	notifyDriverChange();
}

// Swaps the driver under the frames already asked for: a pending frame and a deferred wake move to `next`, and the old
// driver's late fire or wake runs nothing. setFrameDriver starts over instead, dropping every request.
export function retimeFrameDriver(next: FrameDriver): void {
	const hadFrame = scheduled;
	stopWake();
	generation += 1;
	currentDriver();
	driver = next;
	defaulted = false;
	scheduled = false;
	if (hadFrame) { scheduleFrame(); }
	armWake();
	notifyDriverChange();
}

export function currentFrameDriver(): FrameDriver {
	return currentDriver();
}

export function frameDriverChosen(): boolean {
	return driver !== null && !defaulted;
}

export function installFrameDriver(next: FrameDriver): void {
	if (driver !== null) {
		throw new Error(defaulted
			? "installFrameDriver: the frame clock was read or a frame requested before the host installed its driver, so the platform's default driver is already running; start motion inside the host"
			: "installFrameDriver: a frame driver was already chosen with setFrameDriver; the host installs only when frameDriverChosen() is false");
	}
	driver = next;
}

export function frameClockIsWall(): boolean {
	return currentDriver().wakeAt === wallClockWake;
}

export function frameNow(): number {
	return currentDriver().now();
}

function drainJobs(): void {
	when (raiser) {
		return;
	} else {
		when (!js) {
			while (neonFrameDrainJobs() !== (0 as int32)) { flush(); }
		}
	}
}

let frameSerial: int32 = 0;
let framing = false;

export function frameMemo(read: () => number): () => number {
	let at: int32 = -1;
	let value: number = 0;
	return (): number => {
		if (!framing) { return read(); }
		if (at !== frameSerial) {
			value = read();
			at = frameSerial;
		}
		return value;
	};
}

function runFrame(target: number): void {
	frameSerial += 1;
	framing = true;
	try {
		runFrameBody(target);
	} finally {
		framing = false;
	}
}

function runFrameBody(target: number): void {
	const time = Math.max(Math.max(target, lastFrameTime), requestedAt);
	lastFrameTime = time;
	const input = pendingInput;
	pendingInput = [];
	try {
		flush((): void => {
			for (const request of input) {
				requests.delete(request.id);
				if (request.live) { request.callback(time); }
			}
		});
		drainJobs();
	} finally {
		scheduled = false;
	}
	const due = pending;
	pending = [];
	flush((): void => {
		for (const request of due) {
			if (!request.live) { continue; }
			if (!request.kept) {
				requests.delete(request.id);
				request.callback(time);
				continue;
			}
			try {
				request.callback(time);
			} finally {
				if (request.live) {
					pending.push(request);
					scheduleFrame();
				}
			}
		}
	});
	drainJobs();
	for (const request of pendingInput) {
		if (request.live) { scheduleFrame(); break; }
	}
}

function newRequest(callback: (time: number) => void, kept: boolean = false): FrameRequest {
	const id = nextId;
	nextId += 1;
	const request: FrameRequest = { id, callback, live: true, due: Infinity, kept };
	requests.set(id, request);
	return request;
}

function scheduleFrame(): void {
	if (!scheduled) {
		scheduled = true;
		requestedAt = currentDriver().now();
		const owner = generation;
		currentDriver().schedule((target: number): void => {
			if (owner === generation) { runFrame(target); }
		});
	}
}

function enqueue(into: FrameRequest[], callback: (time: number) => void, kept: boolean = false): int32 {
	const request = newRequest(callback, kept);
	into.push(request);
	scheduleFrame();
	return request.id;
}

function stopWake(): void {
	const cancel = cancelWake;
	cancelWake = null;
	wakeTime = Infinity;
	if (cancel !== null) { cancel(); }
}

function armWake(): void {
	let next = Infinity;
	deferred = deferred.filter((entry: DeferredFrame): boolean => entry.request.live);
	for (const entry of deferred) { next = Math.min(next, entry.time); }
	if (next === wakeTime) { return; }
	stopWake();
	if (next === Infinity) { return; }
	wakeTime = next;
	const owner = generation;
	const wake = (): void => {
		if (owner !== generation) { return; }
		cancelWake = null;
		wakeTime = Infinity;
		const due = deferred;
		deferred = [];
		const now = frameNow();
		let ready = false;
		for (const entry of due) {
			if (!entry.request.live) { continue; }
			if (entry.time > now) { deferred.push(entry); }
			else { pending.push(entry.request); ready = true; }
		}
		if (ready) { scheduleFrame(); }
		armWake();
	};
	cancelWake = currentDriver().wakeAt(next, wake);
}

export function requestFrame(callback: (time: number) => void): int32 {
	return enqueue(pending, callback);
}

export function subscribeFrame(callback: (time: number) => void): int32 {
	return enqueue(pending, callback, true);
}

export function requestFrameAt(time: number, callback: (time: number) => void): int32 {
	if (!Number.isFinite(time)) {
		throw new Error("requestFrameAt: time must be a finite frame-clock timestamp");
	}
	if (time <= frameNow()) { return requestFrame(callback); }
	const request = newRequest(callback);
	request.due = time;
	deferred.push({ time, request });
	armWake();
	return request.id;
}

export function requestInputFrame(callback: (time: number) => void): int32 {
	return enqueue(pendingInput, callback);
}

export function cancelFrame(id: int32): void {
	const request = requests.get(id);
	if (request === null) { return; }
	request.live = false;
	requests.delete(id);
	if (request.due !== Infinity && request.due === wakeTime) { armWake(); }
}

export function frameRequested(id: int32): boolean {
	return requests.has(id);
}

export function framePending(): boolean {
	return requests.size > 0;
}

export class ManualFrames {
	time: number = 0;
	fire: ((target: number) => void) | null = null;
	frames: int32 = 0;
	wake: (() => void) | null = null;
	wakeTime: number = Infinity;

	constructor() {}

	advance(ms: number): void {
		this.time += ms;
		const wake = this.wake;
		if (wake !== null && this.time >= this.wakeTime) {
			this.wake = null;
			this.wakeTime = Infinity;
			wake();
		}
		const f = this.fire;
		if (f === null) { return; }
		this.fire = null;
		this.frames += 1;
		(f as (target: number) => void)(this.time);
	}

	step(count: int32): void {
		for (let i = 0; i < count; i += 1) { this.advance(MANUAL_FRAME_MS); }
	}

	runAll(): int32 {
		let ran: int32 = 0;
		while ((this.fire !== null || this.wake !== null) && ran < 100000) {
			const delay = this.fire !== null ? MANUAL_FRAME_MS :
				Math.max(MANUAL_FRAME_MS, this.wakeTime - this.time);
			this.advance(delay);
			ran += 1;
		}
		return ran;
	}
}

export function useManualFrames(): ManualFrames {
	const clock = new ManualFrames();
	setFrameDriver({
		now: (): number => clock.time,
		schedule: (fire: (target: number) => void): void => { clock.fire = fire; },
		wakeAt: (time: number, wake: () => void): (() => void) => {
			clock.wakeTime = time;
			clock.wake = wake;
			return (): void => { clock.wake = null; clock.wakeTime = Infinity; };
		},
	});
	return clock;
}
