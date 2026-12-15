// Flutter's ScrollPosition and ScrollPositionWithSingleContext (widgets/scroll_position.dart,
// scroll_position_with_single_context.dart @f101991), as one class: a Void scroller has one context.
import { AxisDirection, Axis, ScrollMetrics, axisOf, outOfRange } from "./metrics";
import { ScrollPhysics } from "./physics";
import {
	ScrollActivity, ScrollActivityDelegate, IdleScrollActivity, HoldScrollActivity, ScrollDragController, DragScrollActivity,
	BallisticScrollActivity, DrivenScrollActivity, InterpolationSimulation, DragDetails, PRECISION_ERROR_TOLERANCE,
} from "./activity";
import { EasingFunction } from "pulse/src/easing";
import { TickerProvider } from "./ticker";

const DEFAULT_TOLERANCE_DISTANCE = 1e-3;

export abstract class ScrollContext {
	abstract axisDirection(): AxisDirection;
	abstract vsync(): TickerProvider;
	abstract devicePixelRatio(): float64;
	abstract setIgnorePointer(value: boolean): void;
	abstract setCanDrag(value: boolean): void;
	// Where Flutter dispatches its scroll notifications from beginActivity, the RN events a host fires from the activity left and the one begun.
	abstract didChangeActivity(old: ScrollActivity | null, begun: ScrollActivity): void;
}

function nearEqual(a: float64 | null, b: float64, epsilon: float64): boolean {
	return a !== null && Math.abs((a as float64) - b) <= epsilon;
}

export class ScrollPosition extends ScrollActivityDelegate {
	physics: ScrollPhysics;
	context: ScrollContext;
	pixels: float64;
	minScrollExtent: float64 | null = null;
	maxScrollExtent: float64 | null = null;
	viewportDimension: float64 | null = null;
	haveDimensions: boolean = false;
	activity: ScrollActivity | null = null;
	listeners: (() => void)[] = [];
	heldPreviousVelocity: float64 = 0.0;
	currentDrag: ScrollDragController | null = null;
	didChangeViewportDimensionOrReceiveCorrection: boolean = true;
	pendingDimensions: boolean = false;
	lastAxis: Axis | null = null;

	constructor(physics: ScrollPhysics, context: ScrollContext, initialPixels: float64 = 0.0) {
		super();
		this.physics = physics;
		this.context = context;
		this.pixels = initialPixels;
		this.goIdle();
	}

	axisDirection(): AxisDirection { return this.context.axisDirection(); }

	axis(): Axis { return axisOf(this.axisDirection()); }

	metrics(): ScrollMetrics {
		const min = this.minScrollExtent;
		const max = this.maxScrollExtent;
		const viewport = this.viewportDimension;
		if (min === null || max === null || viewport === null) {
			throw new Error("ScrollPosition: its metrics are read before applyViewportDimension and applyContentDimensions gave its dimensions");
		}
		return {
			minScrollExtent: min as float64,
			maxScrollExtent: max as float64,
			pixels: this.pixels,
			viewportDimension: viewport as float64,
			axisDirection: this.axisDirection(),
			devicePixelRatio: this.context.devicePixelRatio(),
		};
	}

	outOfRange(): boolean { return this.metrics().outOfRange(); }

	shouldIgnorePointer(): boolean {
		const a = this.activity;
		return !this.outOfRange() && (a === null || a.shouldIgnorePointer());
	}

	addListener(listener: () => void): () => void {
		this.listeners.push(listener);
		return (): void => { this.listeners = this.listeners.filter((l: () => void): boolean => l !== listener); };
	}

	notifyListeners(): void {
		for (const listener of this.listeners.slice(0)) { listener(); }
	}

	setPixels(newPixels: float64): float64 {
		if (newPixels === this.pixels) { return 0.0; }
		const overscroll = this.applyBoundaryConditions(newPixels);
		const oldPixels = this.pixels;
		this.pixels = newPixels - overscroll;
		if (this.pixels !== oldPixels) {
			if (this.outOfRange()) { this.context.setIgnorePointer(false); }
			this.notifyListeners();
		}
		if (Math.abs(overscroll) > PRECISION_ERROR_TOLERANCE) { return overscroll; }
		return 0.0;
	}

	correctPixels(value: float64): void { this.pixels = value; }

	correctBy(correction: float64): void {
		this.pixels = this.pixels + correction;
		this.didChangeViewportDimensionOrReceiveCorrection = true;
	}

	forcePixels(value: float64): void {
		this.pixels = value;
		this.notifyListeners();
	}

	applyBoundaryConditions(value: float64): float64 {
		const result = this.physics.applyBoundaryConditions(this.metrics(), value);
		const delta = value - this.pixels;
		if (Math.abs(result) > Math.abs(delta)) {
			throw new Error(`ScrollPosition.applyBoundaryConditions: the physics returned an overscroll of ${result} for a move from ${this.pixels} to ${value}, a delta of ${delta}`);
		}
		return result;
	}

	applyViewportDimension(viewportDimension: float64): boolean {
		if (this.viewportDimension !== viewportDimension) {
			this.viewportDimension = viewportDimension;
			this.didChangeViewportDimensionOrReceiveCorrection = true;
		}
		return true;
	}

	applyContentDimensions(minScrollExtent: float64, maxScrollExtent: float64): boolean {
		if (!nearEqual(this.minScrollExtent, minScrollExtent, DEFAULT_TOLERANCE_DISTANCE) ||
			!nearEqual(this.maxScrollExtent, maxScrollExtent, DEFAULT_TOLERANCE_DISTANCE) ||
			this.didChangeViewportDimensionOrReceiveCorrection || this.lastAxis !== this.axis()) {
			const old: ScrollMetrics | null = this.haveDimensions ? this.metrics() : null;
			this.minScrollExtent = minScrollExtent;
			this.maxScrollExtent = maxScrollExtent;
			this.lastAxis = this.axis();
			this.didChangeViewportDimensionOrReceiveCorrection = false;
			this.pendingDimensions = true;
			if (old !== null && !this.correctForNewDimensions(old as ScrollMetrics, this.metrics())) { return false; }
			this.haveDimensions = true;
		}
		if (this.pendingDimensions) {
			this.applyNewDimensions();
			this.pendingDimensions = false;
		}
		return true;
	}

	correctForNewDimensions(oldPosition: ScrollMetrics, newPosition: ScrollMetrics): boolean {
		const a = this.activity as ScrollActivity;
		const newPixels = this.physics.adjustPositionForNewDimensions(oldPosition, newPosition, a.isScrolling(), a.velocity());
		if (newPixels !== this.pixels) {
			this.correctPixels(newPixels);
			return false;
		}
		return true;
	}

	applyNewDimensions(): void {
		(this.activity as ScrollActivity).applyNewDimensions();
		this.context.setCanDrag(this.physics.shouldAcceptUserOffset(this.metrics()));
	}

	beginActivity(newActivity: ScrollActivity): void {
		this.heldPreviousVelocity = 0.0;
		let oldIgnorePointer = false;
		const old = this.activity;
		if (old !== null) {
			oldIgnorePointer = old.shouldIgnorePointer();
			old.dispose();
		}
		this.activity = newActivity;
		if (oldIgnorePointer !== newActivity.shouldIgnorePointer()) { this.context.setIgnorePointer(newActivity.shouldIgnorePointer()); }
		const drag = this.currentDrag;
		if (drag !== null) { drag.dispose(); }
		this.currentDrag = null;
		this.context.didChangeActivity(old, newActivity);
	}

	applyUserOffset(delta: float64): void {
		this.setPixels(this.pixels - this.physics.applyPhysicsToUserOffset(this.metrics(), delta));
	}

	goIdle(): void { this.beginActivity(new IdleScrollActivity(this)); }

	goBallistic(velocity: float64): void {
		const simulation = this.physics.createBallisticSimulation(this.metrics(), velocity);
		if (simulation !== null) {
			this.beginActivity(new BallisticScrollActivity(this, simulation, this.context.vsync(), this.shouldIgnorePointer()));
		} else {
			this.goIdle();
		}
	}

	animateTo(to: float64, durationMs: float64, curve: EasingFunction, done: (() => void) | null = null): void {
		if (nearEqual(to, this.pixels, this.physics.toleranceFor(this.metrics()).distance)) {
			this.jumpTo(to);
			if (done !== null) { done(); }
			return;
		}
		this.beginActivity(new DrivenScrollActivity(this, new InterpolationSimulation(this.pixels, to, durationMs, curve), this.context.vsync(), done));
	}

	jumpTo(value: float64): void {
		this.goIdle();
		if (this.pixels !== value) {
			this.forcePixels(value);
		}
		this.goBallistic(0.0);
	}

	pointerScroll(delta: float64): void {
		if (delta === 0.0) {
			this.goBallistic(0.0);
			return;
		}
		const m = this.metrics();
		const targetPixels = Math.min(Math.max(this.pixels + delta, m.minScrollExtent), m.maxScrollExtent);
		if (targetPixels === this.pixels) { return; }
		this.goIdle();
		this.forcePixels(targetPixels);
		this.goBallistic(0.0);
	}

	hold(holdCancelCallback: (() => void) | null): HoldScrollActivity {
		const previousVelocity = (this.activity as ScrollActivity).velocity();
		const holdActivity = new HoldScrollActivity(this, holdCancelCallback);
		this.beginActivity(holdActivity);
		this.heldPreviousVelocity = previousVelocity;
		return holdActivity;
	}

	drag(details: DragDetails, dragCancelCallback: (() => void) | null): ScrollDragController {
		const drag = new ScrollDragController(this, details, dragCancelCallback,
			this.physics.carriedMomentum(this.heldPreviousVelocity), this.physics.dragStartDistanceMotionThreshold());
		this.beginActivity(new DragScrollActivity(this, drag));
		this.currentDrag = drag;
		return drag;
	}

	dispose(): void {
		const drag = this.currentDrag;
		if (drag !== null) { drag.dispose(); }
		this.currentDrag = null;
		const a = this.activity;
		if (a !== null) { a.dispose(); }
		this.activity = null;
	}
}
