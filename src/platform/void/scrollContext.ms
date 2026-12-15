// A Void scroller's ScrollContext: its axis, the area's pixel ratio, Flutter's IgnorePointer and canDrag flags, and
// tickers on the host frame clock (requestFrame, read through the node's program clock when one owns it) that report
// a running ballistic to motion settle, as the fling of sokol/touch.ms did.
import { ScrollContext, ScrollPosition } from "../../scroll/position";
import { AxisDirection } from "../../scroll/metrics";
import { Ticker, TickerProvider } from "../../scroll/ticker";
import { ScrollActivity, BallisticScrollActivity, DragScrollActivity, DrivenScrollActivity } from "../../scroll/activity";
import { Simulation } from "../../scroll/simulation";
import { requestFrame, cancelFrame, frameNow } from "../../animation/frame";
import { settleMotion } from "../../motion/settle";
import { NodeClock } from "../../render/voidClock";

const SETTLE_STEP_MS = 1000.0 / 60.0;
const SETTLE_SEARCH_MS = 60000.0;

// The first frame at which the simulation is done, Infinity when none is within a minute: Flutter's Simulation has no
// end time, and motion settle needs one.
function doneAfter(s: Simulation): float64 {
	for (let t = 0.0; t <= SETTLE_SEARCH_MS; t += SETTLE_STEP_MS) {
		if (s.isDone(t)) { return t; }
	}
	return Infinity;
}

class FrameTicker extends Ticker {
	context: VoidScrollContext;
	onTick: (elapsedMs: float64) => void;
	frame: int32 = -1;
	active: boolean = false;
	startedAt: float64 = -1.0;
	clock: NodeClock | null = null;
	settled: (() => void) | null = null;

	constructor(context: VoidScrollContext, onTick: (elapsedMs: float64) => void) {
		super();
		this.context = context;
		this.onTick = onTick;
	}

	now(): float64 {
		const c = this.clock;
		return c !== null ? (c as NodeClock).now() as float64 : frameNow() as float64;
	}

	start(): void {
		this.stop();
		this.active = true;
		this.startedAt = -1.0;
		this.clock = this.context.clockOf();
		const c = this.clock;
		const settle = c !== null ? (c as NodeClock).settle : settleMotion;
		this.settled = settle((): float64 | null => {
			if (!this.active) { return null; }
			const p = this.context.position;
			const a = p !== null ? (p as ScrollPosition).activity : null;
			if (!(a instanceof BallisticScrollActivity)) { return null; }
			const start = this.startedAt < 0.0 ? this.now() : this.startedAt;
			return start + doneAfter((a as BallisticScrollActivity).simulation);
		});
		this.schedule();
	}

	schedule(): void {
		this.frame = requestFrame((time: number): void => {
			this.frame = -1;
			if (!this.active) { return; }
			const now = this.now();
			if (this.startedAt < 0.0) { this.startedAt = now; }
			this.onTick(now - this.startedAt);
			if (this.active && this.frame < 0) { this.schedule(); }
		});
	}

	stop(): void {
		this.active = false;
		if (this.frame >= 0) { cancelFrame(this.frame); }
		this.frame = -1;
		const off = this.settled;
		this.settled = null;
		if (off !== null) { off(); }
	}

	isActive(): boolean { return this.active; }
}

class FrameTickers extends TickerProvider {
	context: VoidScrollContext;

	constructor(context: VoidScrollContext) {
		super();
		this.context = context;
	}

	createTicker(onTick: (elapsedMs: float64) => void): Ticker { return new FrameTicker(this.context, onTick); }
}

export class VoidScrollContext extends ScrollContext {
	horizontal: boolean = false;
	ignoringPointer: boolean = false;
	canDrag: boolean = false;
	momentum: boolean = false;
	position: ScrollPosition | null = null;
	pixelRatio: () => float64;
	clockOf: () => NodeClock | null;
	fire: (name: string) => void;
	tickers: FrameTickers;

	constructor(pixelRatio: () => float64, clockOf: () => NodeClock | null, fire: (name: string) => void) {
		super();
		this.pixelRatio = pixelRatio;
		this.clockOf = clockOf;
		this.fire = fire;
		this.tickers = new FrameTickers(this);
	}

	axisDirection(): AxisDirection { return this.horizontal ? AxisDirection.Right : AxisDirection.Down; }
	vsync(): TickerProvider { return this.tickers; }
	devicePixelRatio(): float64 { return this.pixelRatio(); }
	setIgnorePointer(value: boolean): void { this.ignoringPointer = value; }
	setCanDrag(value: boolean): void { this.canDrag = value; }

	// RN's drag and momentum events (ScrollView.js onScrollBeginDrag :537 to onMomentumScrollEnd :528 @693e9628e8c) from
	// the activity a scroller leaves and the one it begins. Momentum is what UIScrollView reports: the deceleration a drag
	// releases, or an animated scrollTo; a ballistic that only resettles the offset after a jump or a resize is neither.
	didChangeActivity(old: ScrollActivity | null, begun: ScrollActivity): void {
		const wasDrag = old instanceof DragScrollActivity;
		const isDrag = begun instanceof DragScrollActivity;
		const isMoving = begun instanceof BallisticScrollActivity || begun instanceof DrivenScrollActivity;
		if (isDrag && !wasDrag) { this.fire("onScrollBeginDrag"); }
		if (wasDrag && !isDrag) { this.fire("onScrollEndDrag"); }
		if (this.momentum && !isMoving) {
			this.momentum = false;
			this.fire("onMomentumScrollEnd");
		}
		if (!this.momentum && ((wasDrag && begun instanceof BallisticScrollActivity) || begun instanceof DrivenScrollActivity)) {
			this.momentum = true;
			if (wasDrag) { this.fire("onMomentumScrollBegin"); }
		}
	}
}
