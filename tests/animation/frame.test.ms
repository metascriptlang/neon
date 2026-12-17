import { Accessor, accessor, createSignal } from "../../src/core/signal";
import { createRoot } from "../../src/core/owner";
import { createRenderEffect } from "../../src/core/effect";
import { Cleanup } from "../../src/core/types";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Errored, Show } from "../../src/macros/ui/flow";
import { MockNode, HostNode, mockNode, mockHost, render, mockToString } from "../../src/render/host";
import { Host, NeonNode } from "../../src/render/hostTypes";
import { View, Text } from "../../src/components/primitives";
import {
	FrameDriver, useManualFrames, framePending, frameRequested, setFrameDriver, wallClockWake,
	requestFrame, requestFrameAt, requestInputFrame, subscribeFrame, frameMemo, installFrameDriver, frameDriverChosen, cancelFrame, frameClockIsWall, frameNow, onFrameDriverChange, ManualFrames,
nextNativeFrameAt } from "../../src/animation/frame";
import { useFrame } from "../../src/render/voidClock";

function framed(fn: (dt: number, time: number) => void): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => { useFrame(fn); };
}

test "useFrame calls back every frame with the seconds since the last one" {
	const clock = useManualFrames();
	const dts: number[] = [];
	const times: number[] = [];
	const dispose = createRoot((dispose: () => void): () => void => {
		useFrame((dt: number, time: number): void => {
			dts.push(dt);
			times.push(time);
		});
		return dispose;
	});
	assert framePending(), "registering asks for a frame";
	clock.advance(16);
	clock.advance(32);
	assert dts.length === 2 && Math.abs(dts[0] - 0.016) < 1e-9 && Math.abs(dts[1] - 0.032) < 1e-9, "dt in seconds: " + dts.join(",");
	assert Math.abs(times[1] - 0.048) < 1e-9, "time in seconds on the frame clock: " + times.join(",");
	assert framePending(), "a live callback keeps the frames coming";
	dispose();
	assert !framePending(), "the last callback leaving stops the loop";
	clock.advance(16);
	assert dts.length === 2, "no call after the owner is gone";
	setFrameDriver(null);
}

test "an unmounted component's useFrame stops the loop" {
	const clock = useManualFrames();
	const [shown, setShown] = createSignal(true);
	let calls = 0;
	const root: MockNode = mockNode("root");
	render(Show({ when: accessor((): boolean => shown()), children: framed((dt: number, time: number): void => { calls += 1; }) }), mockHost(), root as unknown as HostNode);
	clock.step(3);
	assert calls === 3, "called once per frame: " + calls.toString();
	setShown(false);
	flush();
	assert !framePending(), "unmounting stops the loop";
	clock.runAll();
	assert calls === 3, "no call after the unmount: " + calls.toString();
	setFrameDriver(null);
}

test "two callbacks run in one frame, in the order they registered" {
	const clock = useManualFrames();
	const log: string[] = [];
	const dispose = createRoot((dispose: () => void): () => void => {
		useFrame((dt: number, time: number): void => { log.push("a"); });
		useFrame((dt: number, time: number): void => { log.push("b"); });
		return dispose;
	});
	clock.advance(16);
	assert log.join(",") === "a,b", log.join(",");
	assert clock.frames === 1, "one frame served both: " + clock.frames.toString();
	dispose();
	setFrameDriver(null);
}

test "a write inside the callback is flushed before the frame returns" {
	const clock = useManualFrames();
	const seen: int32[] = [];
	const dispose = createRoot((dispose: () => void): () => void => {
		const [n, setN] = createSignal<int32>(0);
		createRenderEffect<int32>((p: int32 | null): int32 => n(), (v: int32, p: int32 | null): Cleanup | null => { seen.push(v); return null; });
		useFrame((dt: number, time: number): void => { setN(n() + 1); });
		return dispose;
	});
	flush();
	clock.advance(16);
	assert seen.join(",") === "0,1", "the effect saw the frame's write within that frame: " + seen.join(",");
	dispose();
	setFrameDriver(null);
}

function frameLabel(label: Accessor<string>): MockNode {
	const root = mockNode("root");
	render(element(<Text>{label()}</Text>), mockHost(), root as unknown as HostNode);
	return root;
}

test "a promise reaction a frame callback starts lands in that frame" {
	const clock = useManualFrames();
	const [label, setLabel] = createSignal<string>("before");
	const root = frameLabel(label);
	requestFrame((time: number): void => {
		Promise.resolve(0).then((unused: int32): void => { setLabel("after"); });
	});
	clock.step(1);
	when (js) {
		await Promise.resolve(0);
		await Promise.resolve(0);
	}
	assert mockToString(root).includes("after"), "the reaction's write is in the frame's tree: " + mockToString(root);
	setFrameDriver(null);
}

test "a pending promise a frame callback resolves lands its awaiting write in that frame" {
	const clock = useManualFrames();
	const [label, setLabel] = createSignal<string>("before");
	const root = frameLabel(label);
	let resolveIt: ((value: int32) => void) | null = null;
	const pending = new Promise<int32>((resolve: (value: int32) => void): void => { resolveIt = resolve; });
	pending.then((unused: int32): void => { setLabel("after"); });
	requestFrame((time: number): void => { (resolveIt as (value: int32) => void)(1); });
	clock.step(1);
	when (js) {
		await Promise.resolve(0);
		await Promise.resolve(0);
	}
	assert mockToString(root).includes("after"), "the awaiting write is in the frame's tree: " + mockToString(root);
	setFrameDriver(null);
}

test "a synchronous write in a frame callback is in that frame's tree" {
	const clock = useManualFrames();
	const [label, setLabel] = createSignal<string>("before");
	const root = frameLabel(label);
	requestFrame((time: number): void => { setLabel("after"); });
	clock.step(1);
	assert mockToString(root).includes("after"), "the write is in the frame's tree: " + mockToString(root);
	setFrameDriver(null);
}

test "an error inside the callback goes to the Errored around its owner, and reset resumes it" {
	const clock = useManualFrames();
	const failed = new Error("frame 7");
	let fail = false;
	let calls = 0;
	let again: (() => void) | null = null;
	const root: MockNode = mockNode("root");
	render(element(<View>
		<Errored fallback={(err: Accessor<Error>, reset: () => void): NeonNode => {
			again = reset;
			return element(<Text>{err().message}</Text>);
		}}>
			{framed((dt: number, time: number): void => {
				calls += 1;
				if (fail) { throw failed; }
			})}
		</Errored>
	</View>), mockHost(), root as unknown as HostNode);
	clock.advance(16);
	fail = true;
	clock.advance(16);
	flush();
	assert mockToString(root).includes("frame 7"), "the boundary shows the frame error: " + mockToString(root);
	assert !framePending(), "a failed callback lets the loop sleep";
	assert calls === 2, "called until it failed: " + calls.toString();
	fail = false;
	(again as () => void)();
	flush();
	assert framePending(), "reset wakes the loop";
	clock.advance(16);
	assert calls === 3, "reset resumed the callback: " + calls.toString();
	setFrameDriver(null);
}


test "a second error after reset reaches the Errored again" {
	const clock = useManualFrames();
	const first = new Error("first");
	const second = new Error("second");
	let failWith = first;
	let fail = false;
	let again: (() => void) | null = null;
	const root: MockNode = mockNode("root");
	render(element(<View>
		<Errored fallback={(err: Accessor<Error>, reset: () => void): NeonNode => {
			again = reset;
			return element(<Text>{err().message}</Text>);
		}}>
			{framed((dt: number, time: number): void => {
				if (fail) { throw failWith; }
			})}
		</Errored>
	</View>), mockHost(), root as unknown as HostNode);
	clock.advance(16);
	fail = true;
	clock.advance(16);
	flush();
	assert mockToString(root).includes("first"), "the boundary shows the first error: " + mockToString(root);
	failWith = second;
	(again as () => void)();
	flush();
	clock.advance(16);
	flush();
	assert mockToString(root).includes("second"), "the boundary shows the second error: " + mockToString(root);
	setFrameDriver(null);
}

test "useFrame outside any owner throws an Error naming the reason" {
	let message = "";
	try {
		useFrame((dt: number, time: number): void => {});
	} catch (e) {
		message = e.message;
	}
	assert message === "useFrame: call it under an owner (a component or a root); the callback lives as long as that owner", message;
}

test "useFrame callbacks run in priority order, whatever order they mounted in" {
	const clock = useManualFrames();
	const log: string[] = [];
	const dispose = createRoot((dispose: () => void): () => void => {
		useFrame((dt: number, time: number): void => { log.push("late"); }, 5.0);
		useFrame((dt: number, time: number): void => { log.push("mid-a"); });
		useFrame((dt: number, time: number): void => { log.push("early"); }, -1.0);
		useFrame((dt: number, time: number): void => { log.push("mid-b"); }, 0.0);
		return dispose;
	});
	clock.advance(16);
	assert log.join(",") === "early,mid-a,mid-b,late", "lowest first, mount order among equals: " + log.join(",");
	dispose();
	setFrameDriver(null);
}

test "a frame callback reads the driver's target time, never earlier than the last frame's" {
	let fire: ((target: number) => void) | null = null;
	setFrameDriver({
		now: (): number => 1000,
		schedule: (next: (target: number) => void): void => { fire = next; },
		wakeAt: (time: number, wake: () => void): (() => void) => { throw new Error("this driver never sleeps"); },
	});
	const seen: number[] = [];
	const frame = (target: number): void => {
		requestFrame((time: number): void => { seen.push(time); });
		(fire as (target: number) => void)(target);
	};
	frame(1016.6);
	frame(1033.3);
	frame(1020);
	assert seen.join(",") === "1016.6,1033.3,1033.3", "target time, clamped monotonic: " + seen.join(",");
	setFrameDriver(null);
}

test "a stale target, as Chrome's first animation frame after idle hands over, reads no earlier than the request" {
	let now = 5000;
	let fire: ((target: number) => void) | null = null;
	setFrameDriver({
		now: (): number => now,
		schedule: (next: (target: number) => void): void => { fire = next; },
		wakeAt: (time: number, wake: () => void): (() => void) => { throw new Error("this driver never sleeps"); },
	});
	const seen: number[] = [];
	requestFrame((time: number): void => { seen.push(time); });
	now = 5001;
	(fire as (target: number) => void)(3108.1);
	requestFrame((time: number): void => { seen.push(time); });
	(fire as (target: number) => void)(5016.6);
	assert seen.join(",") === "5000,5016.6", "clamped to the request time, then the display's target: " + seen.join(",");
	setFrameDriver(null);
}

test "a delayed frame sleeps until its deadline and fires once in a frame" {
	const clock = useManualFrames();
	const seen: number[] = [];
	const id = requestFrameAt(100, (time: number): void => { seen.push(time); });
	assert frameRequested(id) && framePending();
	clock.advance(99);
	assert clock.frames === 0 && seen.length === 0;
	clock.advance(1);
	assert clock.frames === 1 && seen.join(",") === "100";
	assert !frameRequested(id) && !framePending();
	clock.advance(200);
	assert clock.frames === 1 && seen.length === 1;
	setFrameDriver(null);
}

test "an earlier deadline preempts a later wake without losing either request" {
	const clock = useManualFrames();
	const seen: string[] = [];
	requestFrameAt(100, (time: number): void => { seen.push(`late ${time}`); });
	requestFrameAt(50, (time: number): void => { seen.push(`early ${time}`); });
	clock.advance(50);
	assert seen.join(",") === "early 50" && clock.frames === 1;
	clock.advance(49);
	assert clock.frames === 1;
	clock.advance(1);
	assert seen.join(",") === "early 50,late 100" && clock.frames === 2;
	setFrameDriver(null);
}

test "cancelling the last delayed frame removes its wake, including after rearming" {
	const clock = useManualFrames();
	let calls: int32 = 0;
	const late = requestFrameAt(100, (time: number): void => { calls += 1; });
	const early = requestFrameAt(50, (time: number): void => { calls += 1; });
	cancelFrame(early);
	assert !frameRequested(early) && frameRequested(late);
	clock.advance(50);
	assert clock.frames === 0;
	cancelFrame(late);
	assert !framePending();
	clock.advance(100);
	assert clock.frames === 0 && calls === 0;
	setFrameDriver(null);
}

test "a delayed request already due uses the next frame with the usual clock clamp" {
	const clock = useManualFrames();
	clock.advance(100);
	const seen: number[] = [];
	requestFrameAt(50, (time: number): void => { seen.push(time); });
	clock.advance(1);
	assert seen.join(",") === "101" && clock.frames === 1;
	setFrameDriver(null);
}

test "input and its reactive writes precede animation in the same frame" {
	const clock = useManualFrames();
	const [value, setValue] = createSignal<int32>(0);
	const seen: int32[] = [];
	requestFrame((time: number): void => { seen.push(value()); });
	requestInputFrame((time: number): void => {
		setValue(7);
		requestFrame((next: number): void => { seen.push(value() + 1); });
	});
	clock.advance(16);
	assert seen.join(",") === "7,8" && clock.frames === 1;
	setFrameDriver(null);
}

test "input requested during input is delivered on the next frame, not stranded" {
	const clock = useManualFrames();
	let calls: int32 = 0;
	requestInputFrame((time: number): void => {
		calls += 1;
		requestInputFrame((next: number): void => { calls += 1; });
	});
	clock.advance(16);
	assert calls === 1 && framePending();
	clock.advance(16);
	assert calls === 2 && !framePending();
	setFrameDriver(null);
}

test "changing the driver cancels its delayed wake and forgets its requests" {
	const old = useManualFrames();
	let calls: int32 = 0;
	const id = requestFrameAt(50, (time: number): void => { calls += 1; });
	const next = useManualFrames();
	old.advance(100);
	next.advance(100);
	assert calls === 0 && !frameRequested(id) && !framePending();
	assert old.frames === 0 && next.frames === 0;
	setFrameDriver(null);
}

test "a delayed wake requests a frame but waits for a hidden driver's delivery" {
	let now = 0;
	let wake: (() => void) | null = null;
	let fire: ((target: number) => void) | null = null;
	setFrameDriver({
		now: (): number => now,
		schedule: (next: (target: number) => void): void => { fire = next; },
		wakeAt: (time: number, next: () => void): (() => void) => {
			wake = next;
			return (): void => { wake = null; };
		},
	});
	const seen: number[] = [];
	const id = requestFrameAt(100, (time: number): void => { seen.push(time); });
	assert fire === null;
	now = 100;
	(wake as () => void)();
	assert fire !== null && seen.length === 0 && frameRequested(id);
	now = 1000;
	(fire as (target: number) => void)(1008);
	assert seen.join(",") === "1008" && !frameRequested(id);
	setFrameDriver(null);
}

test "cancelling after a delayed wake suppresses its held frame callback" {
	const clock = useManualFrames();
	let calls: int32 = 0;
	const id = requestFrameAt(100, (time: number): void => { calls += 1; });
	clock.time = 100;
	(clock.wake as () => void)();
	cancelFrame(id);
	clock.advance(16);
	assert calls === 0 && !framePending();
	setFrameDriver(null);
}

test "ManualFrames.runAll advances directly to a sleeping frame's mark" {
	const clock = useManualFrames();
	let seen: number = 0;
	requestFrameAt(10000, (time: number): void => { seen = time; });
	assert clock.runAll() === 1;
	assert seen === 10000 && clock.frames === 1;
	setFrameDriver(null);
}

test "wallClockWake wakes a wall-time driver at its deadline" {
	let schedules: int32 = 0;
	let seen: number = -1;
	setFrameDriver({
		now: (): number => performance.now(),
		schedule: (fire: (target: number) => void): void => {
			schedules += 1;
			fire(performance.now());
		},
		wakeAt: wallClockWake,
	});
	const deadline = performance.now() + 10;
	requestFrameAt(deadline, (time: number): void => { seen = time; });
	assert schedules === 0;
	await new Promise<void>((resolve: () => void): void => {
		setTimeout(resolve, 100);
	});
	setFrameDriver(null);
	assert schedules === 1 && seen >= deadline, `${schedules}: ${seen} < ${deadline}`;
}

test "a delayed frame rejects non-finite deadlines by name" {
	for (const time of [NaN, Infinity, -Infinity]) {
		let message = "";
		try { requestFrameAt(time, (now: number): void => {}); }
		catch (e) { message = e.message; }
		assert message === "requestFrameAt: time must be a finite frame-clock timestamp", message;
	}
}

test "frameClockIsWall is true for the platform driver and a driver that passes wallClockWake, false for ManualFrames" {
	setFrameDriver(null);
	assert frameClockIsWall(), "the platform driver";
	useManualFrames();
	assert !frameClockIsWall(), "ManualFrames supplies its own clock";
	setFrameDriver({
		now: (): number => 0,
		schedule: (fire: (target: number) => void): void => {},
		wakeAt: wallClockWake,
	});
	assert frameClockIsWall(), "a driver that names wallClockWake";
	setFrameDriver({
		now: (): number => 0,
		schedule: (fire: (target: number) => void): void => {},
		wakeAt: (time: number, wake: () => void): (() => void) => (): void => {},
	});
	assert !frameClockIsWall(), "a driver with its own wakeAt";
	setFrameDriver(null);
	assert frameClockIsWall(), "restored";
}

test "onFrameDriverChange tells a listener after each swap, the new clock already current, and stops after it unsubscribes" {
	const first = useManualFrames();
	first.time = 40;
	const seen: string[] = [];
	const off = onFrameDriverChange((): void => {
		seen.push("after@" + frameNow().toString());
	});
	const second = new ManualFrames();
	second.time = 7;
	setFrameDriver({
		now: (): number => second.time,
		schedule: (fire: (target: number) => void): void => { second.fire = fire; },
		wakeAt: (time: number, wake: () => void): (() => void) => (): void => {},
	});
	assert seen.length === 1 && seen[0] === "after@7", seen.join(",");
	setFrameDriver(null);
	assert seen.length === 2, "a swap to the platform driver is a change too";
	off();
	useManualFrames();
	assert seen.length === 2, "unsubscribed";
	setFrameDriver(null);
}

test "a frame subscription fires every frame in the order it joined, with no re-request, until it is cancelled" {
	const clock = useManualFrames();
	const order: string[] = [];
	const first = subscribeFrame((time: number): void => { order.push("a" + time.toString()); });
	subscribeFrame((time: number): void => { order.push("b" + time.toString()); });
	clock.advance(16);
	clock.advance(16);
	assert order.join(",") === "a16,b16,a32,b32", order.join(",");
	assert frameRequested(first) && framePending(), "a subscription stays requested between frames";
	cancelFrame(first);
	assert !frameRequested(first);
	clock.advance(16);
	assert order.join(",") === "a16,b16,a32,b32,b48", order.join(",");
	setFrameDriver(null);
}

test "a subscription that cancels itself in its callback is not fired again, and a one-shot made meanwhile keeps its place" {
	const clock = useManualFrames();
	const order: string[] = [];
	let id: int32 = 0;
	let calls = 0;
	id = subscribeFrame((time: number): void => {
		calls += 1;
		order.push("s");
		if (calls === 2) {
			cancelFrame(id);
			requestFrame((later: number): void => { order.push("late"); });
		}
	});
	subscribeFrame((time: number): void => { order.push("t"); });
	clock.advance(16);
	clock.advance(16);
	clock.advance(16);
	assert order.join(",") === "s,t,s,t,late,t", order.join(",");
	setFrameDriver(null);
}

test "a one-shot made by a subscriber lands before that subscriber's own next turn, as a re-request would" {
	const clock = useManualFrames();
	const order: string[] = [];
	let spawned = false;
	subscribeFrame((time: number): void => { order.push("a"); });
	subscribeFrame((time: number): void => {
		order.push("b");
		if (!spawned) {
			spawned = true;
			requestFrame((later: number): void => { order.push("n"); });
		}
	});
	subscribeFrame((time: number): void => { order.push("c"); });
	clock.advance(16);
	clock.advance(16);
	assert order.join(",") === "a,b,c,a,n,b,c", order.join(",");
	setFrameDriver(null);
}

test "installFrameDriver throws by name once a driver is in place, whether chosen or the lazily built default" {
	setFrameDriver(null);
	const manual = new ManualFrames();
	const driver: FrameDriver = {
		now: (): number => manual.time,
		schedule: (fire: (target: number) => void): void => { manual.fire = fire; },
		wakeAt: wallClockWake,
	};
	assert !frameDriverChosen(), "nothing chosen yet";
	installFrameDriver(driver);
	assert frameNow() === 0 && frameDriverChosen(), "the first install takes";
	let message = "";
	try { installFrameDriver(driver); }
	catch (e) { message = e.message; }
	assert message.startsWith("installFrameDriver: a frame driver was already chosen"), message;
	setFrameDriver(null);
	frameNow();
	assert !frameDriverChosen(), "the lazily built default is not a choice";
	message = "";
	try { installFrameDriver(driver); }
	catch (e) { message = e.message; }
	assert message.startsWith("installFrameDriver: the frame clock was read or a frame requested before the host"), message;
	setFrameDriver(null);
	installFrameDriver(driver);
	setFrameDriver(null);
}

test "frameMemo reads its source once per frame for every subscriber, and on every call outside a frame" {
	const clock = useManualFrames();
	let reads = 0;
	const stamp = frameMemo((): number => {
		reads += 1;
		return clock.time * 10 + reads;
	});
	const seen: number[] = [];
	subscribeFrame((time: number): void => { seen.push(stamp()); });
	subscribeFrame((time: number): void => { seen.push(stamp()); });
	assert stamp() !== stamp(), "outside a frame every call reads";
	const outside = reads;
	clock.advance(16);
	assert reads === outside + 1 && seen.length === 2 && seen[0] === seen[1], "one read for both subscribers: " + seen.join(",");
	clock.advance(16);
	assert reads === outside + 2 && seen[2] === seen[3] && seen[2] !== seen[0], "a new frame reads again: " + seen.join(",");
	setFrameDriver(null);
}

test "the fallback driver ticks at 60 Hz on a wall-clock grid, so a late frame does not move the ones after it" {
	const period = 1000.0 / 60.0;
	assert nextNativeFrameAt(0) === period, `${nextNativeFrameAt(0)}`;
	assert Math.abs(nextNativeFrameAt(period + 5) - 2 * period) < 1e-9, "a frame 5 ms late still targets the next mark";
	assert Math.abs(nextNativeFrameAt(999) - 1000) < 1e-6, "the sixtieth mark is one second";
}
