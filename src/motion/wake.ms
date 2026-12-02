import { Clock } from "pulse/src/clock";
import { MotionPlayer } from "pulse/src/player";

const MARK_EPSILON_MS: float64 = 1e-8;

export type Sleep = (ms: float64, fire: (time: float64) => void) => (() => void);

export function deadlineSleep(source: Clock): Sleep | null {
	const requestAt = source.requestAt;
	if (requestAt === null) { return null; }
	const at = requestAt as (time: float64, callback: (time: float64) => void) => int32;
	return (ms: float64, fire: (time: float64) => void): (() => void) => {
		const id = at(source.now() + ms, fire);
		return (): void => { source.cancel(id); };
	};
}

let fires: int32 = 0;

export function wakeFires(): int32 {
	return fires;
}

export class WakeClock {
	clock: Clock;
	wake: (() => float64 | null) | null = null;
	private source: Clock;
	private sleep: Sleep | null;
	private callback: ((time: float64) => void) | null = null;
	private kept: boolean = false;
	private ticket: int32 = 0;
	private frame: int32 = 0;
	private wakeUp: (() => void) | null = null;
	private deferredUntil: float64 = -1;
	private latest: float64 = -Infinity;
	private onFrame: (time: float64) => void = (time: float64): void => {
		if (!this.kept) { this.frame = 0; }
		this.fire(time, false);
	};
	private onWake: (time: float64) => void = (time: float64): void => {
		this.wakeUp = null;
		this.fire(time, false);
	};

	constructor(source: Clock, sleep: Sleep | null) {
		this.source = source;
		this.sleep = sleep;
		this.clock = {
			now: (): float64 => this.now(),
			request: (callback: (time: float64) => void): int32 => this.request(callback, false),
			cancel: (id: int32): void => { if (id === this.ticket) { this.drop(); } },
		};
		if (source.subscribe !== null) {
			this.clock.subscribe = (callback: (time: float64) => void): int32 => this.request(callback, true);
		}
	}

	now(): float64 {
		this.latest = Math.max(this.latest, this.source.now());
		return this.latest;
	}

	flush(): void {
		if (this.callback !== null) { this.fire(this.now(), true); }
	}

	defer(ms: float64): void {
		this.deferredUntil = this.now() + ms;
		this.reschedule();
	}

	undefer(): void {
		this.deferredUntil = -1;
	}

	reschedule(): void {
		if (this.callback === null) { return; }
		this.unschedule();
		this.schedule();
	}

	private request(callback: (time: float64) => void, kept: boolean): int32 {
		this.drop();
		this.callback = callback;
		this.kept = kept;
		this.ticket += 1;
		this.schedule();
		return this.ticket;
	}

	private waitMs(): float64 | null {
		const wake = this.wake;
		if (wake !== null) { return wake(); }
		if (this.deferredUntil < 0) { return null; }
		const left = this.deferredUntil - this.now();
		if (left <= 0) {
			this.deferredUntil = -1;
			return null;
		}
		return left;
	}

	private schedule(): void {
		const sleep = this.sleep;
		const wait = sleep === null ? null : this.waitMs();
		if (wait === null) {
			this.cancelSleep();
			if (this.frame === 0) {
				this.frame = this.kept ? (this.source.subscribe as (callback: (time: float64) => void) => int32)(this.onFrame)
					: this.source.request(this.onFrame);
			}
			return;
		}
		this.cancelFrame();
		this.cancelSleep();
		this.wakeUp = (sleep as Sleep)(wait, this.onWake);
	}

	private cancelFrame(): void {
		if (this.frame !== 0) {
			this.source.cancel(this.frame);
			this.frame = 0;
		}
	}

	private cancelSleep(): void {
		const wakeUp = this.wakeUp;
		if (wakeUp !== null) {
			this.wakeUp = null;
			wakeUp();
		}
	}

	private unschedule(): void {
		this.cancelFrame();
		this.cancelSleep();
	}

	private drop(): void {
		this.unschedule();
		this.callback = null;
	}

	private fire(time: float64, renew: boolean): void {
		this.latest = Math.max(this.latest, time);
		const callback = this.callback;
		if (callback === null) { return; }
		if (!this.kept) {
			this.drop();
			fires += 1;
			callback(this.latest);
			return;
		}
		if (renew) { this.unschedule(); }
		const ticket = this.ticket;
		fires += 1;
		callback(this.latest);
		if (this.ticket === ticket && this.callback !== null) { this.schedule(); }
	}
}

export function untilMark(player: MotionPlayer, marks: float64[]): float64 | null {
	const at = player.rawTime;
	const forward = player.timeScale > 0;
	const cycle = player.duration;
	const index = Math.floor(at / cycle);
	const all = marks.concat([0, player.totalDuration, index * cycle, (index + 1) * cycle]);
	let next = forward ? Infinity : -Infinity;
	for (const mark of all) {
		if (Math.abs(mark - at) < MARK_EPSILON_MS) {
			const interior = forward ? mark < player.totalDuration : mark > 0;
			if (interior) { return 1; }
			continue;
		}
		if (forward ? mark > at && mark < next : mark < at && mark > next) {
			next = mark;
		}
	}
	if (!Number.isFinite(next)) { return null; }
	return Math.abs(next - at) / Math.abs(player.timeScale);
}
