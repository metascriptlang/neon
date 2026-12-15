// Flutter's scroll activities (widgets/scroll_activity.dart @f101991). The ballistic one ticks its simulation as the
// unbounded AnimationController.animateWith it runs on does (animation/animation_controller.dart _tick).
import { AxisDirection, axisDirectionIsReversed } from "./metrics";
import { Simulation } from "./simulation";
import { Ticker, TickerProvider } from "./ticker";

export const PRECISION_ERROR_TOLERANCE = 1e-10;

export enum PointerDeviceKind {
	Touch,
	Mouse,
	Stylus,
	InvertedStylus,
	Trackpad,
	Unknown,
}

// The fields of Flutter's DragStartDetails, DragUpdateDetails and DragEndDetails (gestures/drag_details.dart) a scroll reads.
export struct DragDetails {
	sourceTimeStamp: float64 | null;
	primaryDelta: float64;
	primaryVelocity: float64;
	kind: PointerDeviceKind | null;
}

export abstract class ScrollActivityDelegate {
	abstract axisDirection(): AxisDirection;
	abstract setPixels(pixels: float64): float64;
	abstract applyUserOffset(delta: float64): void;
	abstract goIdle(): void;
	abstract goBallistic(velocity: float64): void;
}

export abstract class ScrollActivity {
	delegate: ScrollActivityDelegate;
	isDisposed: boolean = false;

	constructor(delegate: ScrollActivityDelegate) { this.delegate = delegate; }

	resetActivity(): void {}

	applyNewDimensions(): void {}

	abstract shouldIgnorePointer(): boolean;
	abstract isScrolling(): boolean;
	abstract velocity(): float64;

	dispose(): void { this.isDisposed = true; }
}

export class IdleScrollActivity extends ScrollActivity {
	constructor(delegate: ScrollActivityDelegate) { super(delegate); }

	applyNewDimensions(): void { this.delegate.goBallistic(0.0); }

	shouldIgnorePointer(): boolean { return false; }
	isScrolling(): boolean { return false; }
	velocity(): float64 { return 0.0; }
}

export class HoldScrollActivity extends ScrollActivity {
	onHoldCanceled: (() => void) | null;

	constructor(delegate: ScrollActivityDelegate, onHoldCanceled: (() => void) | null) {
		super(delegate);
		this.onHoldCanceled = onHoldCanceled;
	}

	shouldIgnorePointer(): boolean { return false; }
	isScrolling(): boolean { return false; }
	velocity(): float64 { return 0.0; }

	cancel(): void { this.delegate.goBallistic(0.0); }

	dispose(): void {
		const canceled = this.onHoldCanceled;
		if (canceled !== null) { canceled(); }
		super.dispose();
	}
}

const MOMENTUM_RETAIN_STATIONARY_MS = 20.0;
const MOMENTUM_RETAIN_VELOCITY_THRESHOLD_FACTOR = 0.5;
const MOTION_STOPPED_MS = 50.0;
const BIG_THRESHOLD_BREAK_DISTANCE = 24.0;

export class ScrollDragController {
	delegate: ScrollActivityDelegate;
	onDragCanceled: (() => void) | null;
	carriedVelocity: float64 | null;
	motionStartDistanceThreshold: float64 | null;
	lastNonStationaryTimestamp: float64 | null;
	retainMomentum: boolean;
	offsetSinceLastStop: float64 | null;
	kind: PointerDeviceKind | null;

	constructor(delegate: ScrollActivityDelegate, details: DragDetails, onDragCanceled: (() => void) | null,
		carriedVelocity: float64 | null, motionStartDistanceThreshold: float64 | null) {
		const threshold = motionStartDistanceThreshold;
		if (threshold !== null && !(threshold > 0.0)) {
			throw new Error(`ScrollDragController: motionStartDistanceThreshold ${threshold} must be positive or null`);
		}
		this.delegate = delegate;
		this.onDragCanceled = onDragCanceled;
		this.carriedVelocity = carriedVelocity;
		this.motionStartDistanceThreshold = threshold;
		this.retainMomentum = carriedVelocity !== null && carriedVelocity !== 0.0;
		this.lastNonStationaryTimestamp = details.sourceTimeStamp;
		this.kind = details.kind;
		this.offsetSinceLastStop = threshold === null ? null : 0.0;
	}

	reversed(): boolean { return axisDirectionIsReversed(this.delegate.axisDirection()); }

	maybeLoseMomentum(offset: float64, timestamp: float64 | null): void {
		if (this.retainMomentum && offset === 0.0 &&
			(timestamp === null || timestamp - (this.lastNonStationaryTimestamp as float64) > MOMENTUM_RETAIN_STATIONARY_MS)) {
			this.retainMomentum = false;
		}
	}

	adjustForScrollStartThreshold(offset: float64, timestamp: float64 | null): float64 {
		if (timestamp === null) { return offset; }
		if (offset === 0.0) {
			if (this.motionStartDistanceThreshold !== null && this.offsetSinceLastStop === null &&
				timestamp - (this.lastNonStationaryTimestamp as float64) > MOTION_STOPPED_MS) {
				this.offsetSinceLastStop = 0.0;
			}
			return 0.0;
		}
		const since = this.offsetSinceLastStop;
		if (since === null) { return offset; }
		const moved = since + offset;
		this.offsetSinceLastStop = moved;
		const threshold = this.motionStartDistanceThreshold as float64;
		if (Math.abs(moved) <= threshold) { return 0.0; }
		this.offsetSinceLastStop = null;
		if (Math.abs(offset) > BIG_THRESHOLD_BREAK_DISTANCE) { return offset; }
		return Math.min(threshold / 3.0, Math.abs(offset)) * Math.sign(offset);
	}

	update(details: DragDetails): void {
		let offset = details.primaryDelta;
		if (offset !== 0.0) { this.lastNonStationaryTimestamp = details.sourceTimeStamp; }
		this.maybeLoseMomentum(offset, details.sourceTimeStamp);
		offset = this.adjustForScrollStartThreshold(offset, details.sourceTimeStamp);
		if (offset === 0.0) { return; }
		if (this.reversed()) { offset = -offset; }
		this.delegate.applyUserOffset(offset);
	}

	end(details: DragDetails): void {
		let velocity = -details.primaryVelocity;
		if (this.reversed()) { velocity = -velocity; }
		const carried = this.carriedVelocity;
		if (this.retainMomentum && carried !== null) {
			const sameDirection = Math.sign(velocity) === Math.sign(carried);
			const notSubstantiallyLess = Math.abs(velocity) > Math.abs(carried) * MOMENTUM_RETAIN_VELOCITY_THRESHOLD_FACTOR;
			if (sameDirection && notSubstantiallyLess) { velocity += carried; }
		}
		this.delegate.goBallistic(velocity);
	}

	cancel(): void { this.delegate.goBallistic(0.0); }

	dispose(): void {
		const canceled = this.onDragCanceled;
		if (canceled !== null) { canceled(); }
	}
}

export class DragScrollActivity extends ScrollActivity {
	controller: ScrollDragController | null;

	constructor(delegate: ScrollActivityDelegate, controller: ScrollDragController) {
		super(delegate);
		this.controller = controller;
	}

	shouldIgnorePointer(): boolean {
		const c = this.controller;
		return c === null || c.kind !== PointerDeviceKind.Trackpad;
	}

	isScrolling(): boolean { return true; }
	velocity(): float64 { return 0.0; }

	dispose(): void {
		this.controller = null;
		super.dispose();
	}
}

export class BallisticScrollActivity extends ScrollActivity {
	simulation: Simulation;
	ticker: Ticker;
	lastElapsedMs: float64 = 0.0;
	ignorePointer: boolean;

	constructor(delegate: ScrollActivityDelegate, simulation: Simulation, vsync: TickerProvider, shouldIgnorePointer: boolean) {
		super(delegate);
		this.simulation = simulation;
		this.ignorePointer = shouldIgnorePointer;
		this.ticker = vsync.createTicker((elapsedMs: float64): void => { this.tick(elapsedMs); });
		this.ticker.start();
	}

	resetActivity(): void { this.delegate.goBallistic(this.velocity()); }

	applyNewDimensions(): void { this.delegate.goBallistic(this.velocity()); }

	tick(elapsedMs: float64): void {
		this.lastElapsedMs = elapsedMs;
		const done = this.simulation.isDone(elapsedMs);
		if (done) { this.ticker.stop(); }
		if (!this.applyMoveTo(this.simulation.x(elapsedMs))) {
			this.delegate.goIdle();
			return;
		}
		if (done && !this.isDisposed) { this.delegate.goBallistic(0.0); }
	}

	applyMoveTo(value: float64): boolean {
		return Math.abs(this.delegate.setPixels(value)) < PRECISION_ERROR_TOLERANCE;
	}

	shouldIgnorePointer(): boolean { return this.ignorePointer; }
	isScrolling(): boolean { return true; }

	velocity(): float64 {
		return this.ticker.isActive() ? this.simulation.dx(this.lastElapsedMs) : 0.0;
	}

	dispose(): void {
		this.ticker.stop();
		super.dispose();
	}
}
