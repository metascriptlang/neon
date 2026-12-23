import { FrameDriver, requestFrame, requestFrameAt, retimeFrameDriver, setFrameDriver, frameNow, frameClockIsWall, wallClockWake } from "../../src/animation/frame";
import { holdNativeClock, advanceNativeClock, releaseNativeClock } from "../../src/animation/nativeClock";
import { nextTimerDueMs } from "std/clock";

class StubDriver {
	time: number = 0;
	fires: ((target: number) => void)[] = [];
	wakes: number[] = [];
	cancelled: int32 = 0;

	driver(): FrameDriver {
		return {
			now: (): number => this.time,
			schedule: (fire: (target: number) => void): void => { this.fires.push(fire); },
			wakeAt: (time: number, wake: () => void): (() => void) => {
				this.wakes.push(time);
				return (): void => { this.cancelled += 1; };
			},
		};
	}
}

test "retimeFrameDriver keeps a pending frame and a deferred wake, and drops the old driver's late fire" {
	const a = new StubDriver();
	const b = new StubDriver();
	setFrameDriver(a.driver());
	const seen: number[] = [];
	requestFrame((time: number): void => { seen.push(time); });
	requestFrameAt(500, (time: number): void => { seen.push(-time); });
	assert a.fires.length === 1 && a.wakes.length === 1;
	b.time = 10;
	retimeFrameDriver(b.driver());
	assert a.cancelled === 1, "the old driver's wake is cancelled";
	assert b.fires.length === 1 && b.wakes.length === 1 && b.wakes[0] === 500, "the new driver carries the frame and the wake";
	a.fires[0](3);
	assert seen.length === 0, "the old driver's fire runs nothing";
	b.fires[0](16);
	assert seen.length === 1 && seen[0] === 16, `${seen.join(",")}`;
	setFrameDriver(null);
}

test "a release ahead of the wall gives the frames back at once, and the clock runs on from the held time" {
	setFrameDriver(null);
	holdNativeClock(1000);
	const at = frameNow();
	advanceNativeClock(at + 5000);
	releaseNativeClock();
	assert frameClockIsWall(), "the frames are the wall's again";
	const released = frameNow();
	assert released >= at + 5000, "the frame clock never goes back";
	const seen: number[] = [];
	requestFrame((time: number): void => { seen.push(time); });
	await new Promise<int32>((resolve: (value: int32) => void): void => { setTimeout((): void => { resolve(0); }, 100); });
	const passed = frameNow() - released;
	assert passed >= 90 && passed < 2000, `100 ms of the wall moved the frame clock ${passed} ms`;
	assert seen.length === 1 && seen[0] >= released, `a frame came at ${seen.join(",")} after ${released}`;
	setFrameDriver(null);
}

test "a held native clock presents frames on the held grid and fires timers at their held times" {
	setFrameDriver(null);
	const live = frameNow();
	holdNativeClock(1000);
	assert !frameClockIsWall(), "a held clock is not the wall";
	const at = frameNow();
	const log: string[] = [];
	let frames: int32 = 0;
	const step = (time: number): void => {
		frames += 1;
		if (frames <= 2) { log.push(`f${(time - at).toFixed(1)}`); }
		requestFrame(step);
	};
	requestFrame(step);
	assert nextTimerDueMs() === -1, "a held frame asked for is no timer, so an advance waits for no I/O on its account";
	const beat = setInterval((): void => { log.push(`t${(performance.now() - at).toFixed(0)}`); }, 1000);
	const advanced = advanceNativeClock(at + 3500);
	clearInterval(beat);
	assert advanced.nowMs === at + 3500, `${advanced.nowMs - at}`;
	assert advanced.frames === 210, `${advanced.frames} frames`;
	assert frames === 210, `${frames} frame callbacks`;
	assert log.join(" ") === "f16.7 f33.3 t1000 t2000 t3000", log.join(" ");
	releaseNativeClock();
	assert frameNow() >= live, "the release never takes the frame clock back";
	setFrameDriver(null);
}
