// Flutter's scroll physics (widgets/scroll_physics.dart @f101991), each a link in a parent chain that defers what it
// does not decide to its parent.
import { ScrollMetrics, outOfRange } from "./metrics";
import { Simulation, BouncingSimulation, ClampingSimulation, SpringSimulation } from "./simulation";
import { Tolerance } from "pulse/src/friction";
import {
	ScrollDecelerationRate, bouncingScrollSpring, rubberBandSpring, scrollTolerance, createBouncingScroll, createClampingScroll,
	createScrollSpring,
} from "pulse/src/scrollSimulation";
import { SpringConfig } from "pulse/src/spring";

export const TOUCH_SLOP = 18.0;
export const MIN_FLING_VELOCITY = 50.0;
export const MAX_FLING_VELOCITY = 8000.0;

export class ScrollPhysics {
	parent: ScrollPhysics | null;

	constructor(parent: ScrollPhysics | null = null) {
		this.parent = parent;
	}

	applyPhysicsToUserOffset(position: ScrollMetrics, offset: float64): float64 {
		const p = this.parent;
		return p !== null ? p.applyPhysicsToUserOffset(position, offset) : offset;
	}

	allowUserScrolling(): boolean { return true; }

	allowImplicitScrolling(): boolean { return true; }

	shouldAcceptUserOffset(position: ScrollMetrics): boolean {
		if (!this.allowUserScrolling()) { return false; }
		const p = this.parent;
		if (p === null) { return position.pixels !== 0.0 || position.minScrollExtent !== position.maxScrollExtent; }
		return p.shouldAcceptUserOffset(position);
	}

	applyBoundaryConditions(position: ScrollMetrics, value: float64): float64 {
		const p = this.parent;
		return p !== null ? p.applyBoundaryConditions(position, value) : 0.0;
	}

	adjustPositionForNewDimensions(oldPosition: ScrollMetrics, newPosition: ScrollMetrics, isScrolling: boolean, velocity: float64): float64 {
		const p = this.parent;
		return p !== null ? p.adjustPositionForNewDimensions(oldPosition, newPosition, isScrolling, velocity) : newPosition.pixels;
	}

	createBallisticSimulation(position: ScrollMetrics, velocity: float64): Simulation | null {
		const p = this.parent;
		return p !== null ? p.createBallisticSimulation(position, velocity) : null;
	}

	toleranceFor(metrics: ScrollMetrics): Tolerance {
		const p = this.parent;
		return p !== null ? p.toleranceFor(metrics) : scrollTolerance(metrics.devicePixelRatio);
	}

	spring(): SpringConfig {
		const p = this.parent;
		return p !== null ? p.spring() : bouncingScrollSpring(ScrollDecelerationRate.Normal);
	}

	minFlingDistance(): float64 {
		const p = this.parent;
		return p !== null ? p.minFlingDistance() : TOUCH_SLOP;
	}

	minFlingVelocity(): float64 {
		const p = this.parent;
		return p !== null ? p.minFlingVelocity() : MIN_FLING_VELOCITY;
	}

	maxFlingVelocity(): float64 {
		const p = this.parent;
		return p !== null ? p.maxFlingVelocity() : MAX_FLING_VELOCITY;
	}

	carriedMomentum(existingVelocity: float64): float64 {
		const p = this.parent;
		return p !== null ? p.carriedMomentum(existingVelocity) : 0.0;
	}

	dragStartDistanceMotionThreshold(): float64 | null {
		const p = this.parent;
		return p !== null ? p.dragStartDistanceMotionThreshold() : null;
	}
}

export class RangeMaintainingScrollPhysics extends ScrollPhysics {
	constructor(parent: ScrollPhysics | null = null) { super(parent); }

	adjustPositionForNewDimensions(oldPosition: ScrollMetrics, newPosition: ScrollMetrics, isScrolling: boolean, velocity: float64): float64 {
		let maintainOverscroll = true;
		let enforceBoundary = true;
		if (velocity !== 0.0) {
			maintainOverscroll = false;
			enforceBoundary = false;
		}
		if (oldPosition.minScrollExtent === newPosition.minScrollExtent && oldPosition.maxScrollExtent === newPosition.maxScrollExtent) {
			maintainOverscroll = false;
		}
		if (oldPosition.pixels !== newPosition.pixels) {
			maintainOverscroll = false;
			if (Number.isFinite(oldPosition.minScrollExtent) && Number.isFinite(oldPosition.maxScrollExtent) &&
				Number.isFinite(newPosition.minScrollExtent) && Number.isFinite(newPosition.maxScrollExtent)) {
				enforceBoundary = false;
			}
		}
		if (oldPosition.pixels < oldPosition.minScrollExtent || oldPosition.pixels > oldPosition.maxScrollExtent) {
			enforceBoundary = false;
		}
		if (maintainOverscroll) {
			if (oldPosition.pixels < oldPosition.minScrollExtent && newPosition.minScrollExtent > oldPosition.minScrollExtent) {
				return newPosition.minScrollExtent - (oldPosition.minScrollExtent - oldPosition.pixels);
			}
			if (oldPosition.pixels > oldPosition.maxScrollExtent && newPosition.maxScrollExtent < oldPosition.maxScrollExtent) {
				return newPosition.maxScrollExtent + (oldPosition.pixels - oldPosition.maxScrollExtent);
			}
		}
		const result = super.adjustPositionForNewDimensions(oldPosition, newPosition, isScrolling, velocity);
		if (!enforceBoundary) { return result; }
		return Math.min(Math.max(result, newPosition.minScrollExtent), newPosition.maxScrollExtent);
	}
}

function applyFriction(extentOutside: float64, delta: float64, gamma: float64): float64 {
	let absDelta = delta;
	let total = 0.0;
	if (extentOutside > 0.0) {
		const deltaToLimit = extentOutside / gamma;
		if (absDelta < deltaToLimit) { return absDelta * gamma; }
		total += extentOutside;
		absDelta -= deltaToLimit;
	}
	return total + absDelta;
}

export class BouncingScrollPhysics extends ScrollPhysics {
	decelerationRate: ScrollDecelerationRate;

	constructor(decelerationRate: ScrollDecelerationRate = ScrollDecelerationRate.Normal, parent: ScrollPhysics | null = null) {
		super(parent);
		this.decelerationRate = decelerationRate;
	}

	frictionFactor(overscrollFraction: float64): float64 {
		const rate = this.decelerationRate === ScrollDecelerationRate.Fast ? 0.26 : 0.52;
		return Math.pow(1.0 - overscrollFraction, 2.0) * rate;
	}

	applyPhysicsToUserOffset(position: ScrollMetrics, offset: float64): float64 {
		if (offset === 0.0) { throw new Error("BouncingScrollPhysics.applyPhysicsToUserOffset: the offset is 0"); }
		if (position.minScrollExtent > position.maxScrollExtent) {
			throw new Error(`BouncingScrollPhysics.applyPhysicsToUserOffset: minScrollExtent ${position.minScrollExtent} is past maxScrollExtent ${position.maxScrollExtent}`);
		}
		if (!position.outOfRange()) { return offset; }
		const overscrollPastStart = Math.max(position.minScrollExtent - position.pixels, 0.0);
		const overscrollPastEnd = Math.max(position.pixels - position.maxScrollExtent, 0.0);
		const overscrollPast = Math.max(overscrollPastStart, overscrollPastEnd);
		const easing = (overscrollPastStart > 0.0 && offset < 0.0) || (overscrollPastEnd > 0.0 && offset > 0.0);
		const friction = easing
			? this.frictionFactor((overscrollPast - Math.abs(offset)) / position.viewportDimension)
			: this.frictionFactor(overscrollPast / position.viewportDimension);
		const direction = Math.sign(offset);
		if (easing && this.decelerationRate === ScrollDecelerationRate.Fast) { return direction * Math.abs(offset); }
		return direction * applyFriction(overscrollPast, Math.abs(offset), friction);
	}

	applyBoundaryConditions(position: ScrollMetrics, value: float64): float64 { return 0.0; }

	createBallisticSimulation(position: ScrollMetrics, velocity: float64): Simulation | null {
		const tolerance = this.toleranceFor(position);
		const isStationary = Math.abs(velocity) < tolerance.velocity;
		const isRubberBand = isStationary && position.outOfRange();
		if (isStationary && !position.outOfRange()) { return null; }
		return new BouncingSimulation(createBouncingScroll(position.pixels, velocity, position.minScrollExtent, position.maxScrollExtent,
			isRubberBand ? rubberBandSpring() : this.spring(), tolerance,
			this.decelerationRate === ScrollDecelerationRate.Fast ? 1400.0 : 0.0));
	}

	spring(): SpringConfig {
		return this.decelerationRate === ScrollDecelerationRate.Fast ? bouncingScrollSpring(ScrollDecelerationRate.Fast) : super.spring();
	}

	minFlingVelocity(): float64 { return MIN_FLING_VELOCITY * 2.0; }

	carriedMomentum(existingVelocity: float64): float64 {
		return Math.sign(existingVelocity) * Math.min(0.000816 * Math.pow(Math.abs(existingVelocity), 1.967), 40000.0);
	}

	dragStartDistanceMotionThreshold(): float64 | null { return 3.5; }

	maxFlingVelocity(): float64 {
		return this.decelerationRate === ScrollDecelerationRate.Fast ? MAX_FLING_VELOCITY * 8.0 : super.maxFlingVelocity();
	}
}

export class ClampingScrollPhysics extends ScrollPhysics {
	constructor(parent: ScrollPhysics | null = null) { super(parent); }

	applyBoundaryConditions(position: ScrollMetrics, value: float64): float64 {
		if (value === position.pixels) {
			throw new Error(`ClampingScrollPhysics.applyBoundaryConditions: called with the current position ${value}, which changes nothing`);
		}
		if (value < position.pixels && position.pixels <= position.minScrollExtent) { return value - position.pixels; }
		if (position.maxScrollExtent <= position.pixels && position.pixels < value) { return value - position.pixels; }
		if (value < position.minScrollExtent && position.minScrollExtent < position.pixels) { return value - position.minScrollExtent; }
		if (position.pixels < position.maxScrollExtent && position.maxScrollExtent < value) { return value - position.maxScrollExtent; }
		return 0.0;
	}

	createBallisticSimulation(position: ScrollMetrics, velocity: float64): Simulation | null {
		const tolerance = this.toleranceFor(position);
		if (position.outOfRange()) {
			const end = position.pixels > position.maxScrollExtent ? position.maxScrollExtent : position.minScrollExtent;
			return new SpringSimulation(createScrollSpring(this.spring(), position.pixels, end, Math.min(0.0, velocity), tolerance));
		}
		if (Math.abs(velocity) < tolerance.velocity) { return null; }
		if (velocity > 0.0 && position.pixels >= position.maxScrollExtent) { return null; }
		if (velocity < 0.0 && position.pixels <= position.minScrollExtent) { return null; }
		return new ClampingSimulation(createClampingScroll(position.pixels, velocity));
	}
}

export class AlwaysScrollableScrollPhysics extends ScrollPhysics {
	constructor(parent: ScrollPhysics | null = null) { super(parent); }

	shouldAcceptUserOffset(position: ScrollMetrics): boolean { return true; }
}

export class NeverScrollableScrollPhysics extends ScrollPhysics {
	constructor(parent: ScrollPhysics | null = null) { super(parent); }

	allowUserScrolling(): boolean { return false; }

	allowImplicitScrolling(): boolean { return false; }
}
