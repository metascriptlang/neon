// ScrollPosition with its activities (Flutter scroll_position.dart, scroll_position_with_single_context.dart,
// scroll_activity.dart @f101991) on a context whose frames the test steps.
import { AxisDirection, ScrollMetrics } from "../../src/scroll/metrics";
import { ScrollPhysics, BouncingScrollPhysics, ClampingScrollPhysics, RangeMaintainingScrollPhysics } from "../../src/scroll/physics";
import { ScrollPosition, ScrollContext } from "../../src/scroll/position";
import {
	ScrollActivity, IdleScrollActivity, HoldScrollActivity, DrivenScrollActivity, DragScrollActivity, BallisticScrollActivity, DragDetails, PointerDeviceKind,
} from "../../src/scroll/activity";
import { Simulation } from "../../src/scroll/simulation";
import { Ticker, TickerProvider } from "../../src/scroll/ticker";
import { ScrollDecelerationRate } from "pulse/src/scrollSimulation";

class SteppedTicker extends Ticker {
	onTick: (elapsedMs: float64) => void;
	active: boolean = false;
	startedAt: float64 = -1.0;
	frames: SteppedFrames;

	constructor(frames: SteppedFrames, onTick: (elapsedMs: float64) => void) {
		super();
		this.frames = frames;
		this.onTick = onTick;
	}

	start(): void {
		this.active = true;
		this.startedAt = -1.0;
	}

	stop(): void { this.active = false; }

	isActive(): boolean { return this.active; }
}

class SteppedFrames extends TickerProvider {
	tickers: SteppedTicker[] = [];
	now: float64 = 0.0;

	createTicker(onTick: (elapsedMs: float64) => void): Ticker {
		const t = new SteppedTicker(this, onTick);
		this.tickers.push(t);
		return t;
	}

	frame(ms: float64): void {
		this.now += ms;
		for (const t of this.tickers.slice(0)) {
			if (!t.active) { continue; }
			if (t.startedAt < 0.0) { t.startedAt = this.now; }
			t.onTick(this.now - t.startedAt);
		}
	}

	running(): int32 {
		let n: int32 = 0;
		for (const t of this.tickers) { if (t.active) { n += 1; } }
		return n;
	}
}

class TestContext extends ScrollContext {
	frames: SteppedFrames = new SteppedFrames();
	ignoring: boolean = false;
	canDrag: boolean = false;
	changes: int32 = 0;

	axisDirection(): AxisDirection { return AxisDirection.Down; }
	vsync(): TickerProvider { return this.frames; }
	devicePixelRatio(): float64 { return 1.0; }
	setIgnorePointer(value: boolean): void { this.ignoring = value; }
	setCanDrag(value: boolean): void { this.canDrag = value; }
	didChangeActivity(old: ScrollActivity | null, begun: ScrollActivity): void { this.changes += 1; }
}

class LinearSimulation extends Simulation {
	from: float64;
	velocityPerSecond: float64;
	durationMs: float64;

	constructor(from: float64, velocityPerSecond: float64, durationMs: float64) {
		super();
		this.from = from;
		this.velocityPerSecond = velocityPerSecond;
		this.durationMs = durationMs;
	}

	x(tMs: float64): float64 { return this.from + this.velocityPerSecond * Math.min(tMs, this.durationMs) / 1000.0; }
	dx(tMs: float64): float64 { return tMs < this.durationMs ? this.velocityPerSecond : 0.0; }
	isDone(tMs: float64): boolean { return tMs >= this.durationMs; }
}

class LinearFling extends ClampingScrollPhysics {
	constructor() { super(); }

	createBallisticSimulation(position: ScrollMetrics, velocity: float64): Simulation | null {
		return velocity === 0.0 ? null : new LinearSimulation(position.pixels, velocity, 500.0);
	}
}

function laidOut(physics: ScrollPhysics, max: float64 = 900.0): [ScrollPosition, TestContext] {
	const context = new TestContext();
	const p = new ScrollPosition(physics, context);
	p.applyViewportDimension(100.0);
	p.applyContentDimensions(0.0, max);
	return [p, context];
}

function drag(at: float64, delta: float64): DragDetails {
	return { sourceTimeStamp: at, primaryDelta: delta, primaryVelocity: 0.0, kind: PointerDeviceKind.Touch };
}

test "jumpTo puts the offset, tells the listeners and leaves the position idle" {
	const [p, context] = laidOut(new ClampingScrollPhysics());
	let heard: int32 = 0;
	p.addListener((): void => { heard += 1; });
	p.jumpTo(250.0);
	assert p.pixels === 250.0 && heard === 1, `${p.pixels} ${heard}`;
	assert p.activity instanceof IdleScrollActivity && context.frames.running() === 0;
}

test "pointerScroll clamps the wheel to the extents and never overscrolls" {
	const [p] = laidOut(new BouncingScrollPhysics());
	p.pointerScroll(-40.0);
	assert p.pixels === 0.0, `${p.pixels}`;
	p.pointerScroll(1200.0);
	assert p.pixels === 900.0, `${p.pixels}`;
}

test "B1: content that shrinks under an idle offset resettles it at once to the new end" {
	const [p] = laidOut(new BouncingScrollPhysics(ScrollDecelerationRate.Normal, new RangeMaintainingScrollPhysics()), 200.0);
	p.jumpTo(200.0);
	assert !p.applyContentDimensions(0.0, 20.0), "the first pass corrects the offset and asks for another";
	assert p.pixels === 20.0, `${p.pixels}`;
	assert p.applyContentDimensions(0.0, 20.0) && p.pixels === 20.0 && p.activity instanceof IdleScrollActivity;
}

test "a drag past the leading edge on Bouncing meets resistance, and the motion threshold eats the first 3.5 px" {
	const [p] = laidOut(new BouncingScrollPhysics());
	const d = p.drag(drag(0.0, 0.0), null);
	assert p.activity instanceof DragScrollActivity;
	d.update(drag(10.0, 2.0));
	assert p.pixels === 0.0, `under the threshold: ${p.pixels}`;
	d.update(drag(20.0, 30.0));
	assert p.pixels === -30.0, `the first move past the threshold applies whole above 24 px: ${p.pixels}`;
	d.update(drag(30.0, 10.0));
	assert p.pixels < -30.0 && p.pixels > -40.0, `then friction: ${p.pixels}`;
}

test "a ballistic runs frame by frame from the first frame's 0 ms, and ends idle when its simulation is done" {
	const [p, context] = laidOut(new LinearFling());
	p.goBallistic(1000.0);
	assert p.activity instanceof BallisticScrollActivity && context.frames.running() === 1;
	context.frames.frame(16.0);
	assert p.pixels === 0.0, `the first frame reads 0 ms: ${p.pixels}`;
	context.frames.frame(100.0);
	assert p.pixels === 100.0, `${p.pixels}`;
	context.frames.frame(400.0);
	assert p.pixels === 500.0 && p.activity instanceof IdleScrollActivity && context.frames.running() === 0, `${p.pixels}`;
}

test "B3: a ballistic that reaches the edge under Clamping stops there and goes idle, with no more frames" {
	const [p, context] = laidOut(new LinearFling());
	p.jumpTo(850.0);
	p.goBallistic(1000.0);
	context.frames.frame(16.0);
	context.frames.frame(100.0);
	assert p.pixels === 900.0, `${p.pixels}`;
	assert p.activity instanceof IdleScrollActivity && context.frames.running() === 0;
}

test "B4: the pointer is ignored while a touch drag or its ballistic runs, and heard again once idle" {
	const [p, context] = laidOut(new LinearFling());
	const d = p.drag(drag(0.0, 0.0), null);
	assert context.ignoring, "a touch drag ignores the pointer";
	d.end({ sourceTimeStamp: 50.0, primaryDelta: 0.0, primaryVelocity: -1000.0, kind: PointerDeviceKind.Touch });
	assert p.activity instanceof BallisticScrollActivity && context.ignoring, "its ballistic keeps ignoring it";
	context.frames.frame(16.0);
	context.frames.frame(600.0);
	assert p.activity instanceof IdleScrollActivity && !context.ignoring, "idle hears it";
}

test "B5: jumpTo during a ballistic ends it and stops its frames" {
	const [p, context] = laidOut(new LinearFling());
	p.goBallistic(1000.0);
	context.frames.frame(16.0);
	context.frames.frame(100.0);
	p.jumpTo(10.0);
	context.frames.frame(100.0);
	assert p.pixels === 10.0 && p.activity instanceof IdleScrollActivity && context.frames.running() === 0, `${p.pixels}`;
}

test "a hold catches a ballistic and keeps its velocity for the next drag's carried momentum" {
	const [p, context] = laidOut(new LinearFling());
	p.goBallistic(1000.0);
	context.frames.frame(16.0);
	context.frames.frame(100.0);
	const h = p.hold(null);
	assert p.activity instanceof HoldScrollActivity && context.frames.running() === 0 && p.heldPreviousVelocity === 1000.0;
	h.cancel();
	assert p.activity instanceof IdleScrollActivity;
}

test "a short list on plain Bouncing cannot be dragged, as shouldAcceptUserOffset asks for room" {
	const [p, context] = laidOut(new BouncingScrollPhysics(), 0.0);
	assert !context.canDrag;
	const [q, other] = laidOut(new BouncingScrollPhysics(), 50.0);
	assert other.canDrag && q.pixels === 0.0;
}

test "animateTo drives the offset along its curve to the target, then goes idle" {
	const [p, context] = laidOut(new ClampingScrollPhysics());
	p.animateTo(400.0, 500.0, (t: number): number => t);
	assert p.activity instanceof DrivenScrollActivity && context.ignoring;
	context.frames.frame(16.0);
	context.frames.frame(250.0);
	assert Math.abs(p.pixels - 200.0) < 1e-9, `half way: ${p.pixels}`;
	context.frames.frame(260.0);
	assert p.pixels === 400.0 && p.activity instanceof IdleScrollActivity && context.frames.running() === 0, `${p.pixels}`;
}

test "animateTo to where the offset already is jumps and runs no frames" {
	const [p, context] = laidOut(new ClampingScrollPhysics());
	let done: int32 = 0;
	p.animateTo(0.5, 500.0, (t: number): number => t, (): void => { done += 1; });
	assert p.pixels === 0.5 && done === 1 && context.frames.running() === 0, `${p.pixels}`;
}
