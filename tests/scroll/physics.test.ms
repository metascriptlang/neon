// Flutter's scroll_physics_test.dart and range_maintaining_scroll_physics_test.dart (@f101991), the cases that read no widget.
import { AxisDirection, ScrollMetrics } from "../../src/scroll/metrics";
import {
	ScrollPhysics, BouncingScrollPhysics, ClampingScrollPhysics, RangeMaintainingScrollPhysics, AlwaysScrollableScrollPhysics,
	NeverScrollableScrollPhysics,
} from "../../src/scroll/physics";
import { ScrollDecelerationRate } from "pulse/src/scrollSimulation";
import { Simulation } from "../../src/scroll/simulation";

function metrics(pixels: float64, maxScrollExtent: float64 = 1000.0, viewportDimension: float64 = 100.0): ScrollMetrics {
	return { minScrollExtent: 0.0, maxScrollExtent, pixels, viewportDimension, axisDirection: AxisDirection.Down, devicePixelRatio: 3.0 };
}

function near(a: float64, b: float64): boolean { return Math.abs(a - b) < 1e-9; }

const bouncing = new BouncingScrollPhysics();
const desktop = new BouncingScrollPhysics(ScrollDecelerationRate.Fast);

test "BouncingScrollPhysics: overscroll is progressively harder" {
	const less = bouncing.applyPhysicsToUserOffset(metrics(-20.0), 10.0);
	const more = bouncing.applyPhysicsToUserOffset(metrics(-40.0), 10.0);
	assert less > 1.0 && less < 20.0, `less ${less}`;
	assert more > 1.0 && more < 20.0, `more ${more}`;
	assert Math.abs(less) > Math.abs(more), `${less} vs ${more}`;
}

test "BouncingScrollPhysics: easing an overscroll still has resistance" {
	const easing = bouncing.applyPhysicsToUserOffset(metrics(-20.0), -10.0);
	assert easing < -1.0 && easing > -10.0, `${easing}`;
}

test "BouncingScrollPhysics: no resistance when not overscrolled" {
	assert bouncing.applyPhysicsToUserOffset(metrics(300.0), 10.0) === 10.0;
	assert bouncing.applyPhysicsToUserOffset(metrics(300.0), -10.0) === -10.0;
}

test "BouncingScrollPhysics: easing an overscroll meets less resistance than tensioning" {
	const easing = bouncing.applyPhysicsToUserOffset(metrics(-20.0), -10.0);
	const tensioning = bouncing.applyPhysicsToUserOffset(metrics(-20.0), 10.0);
	assert Math.abs(easing) > Math.abs(tensioning), `${easing} vs ${tensioning}`;
}

test "BouncingScrollPhysics: no easing resistance for ScrollDecelerationRate.fast" {
	const easing = desktop.applyPhysicsToUserOffset(metrics(-20.0), -10.0);
	const tensioning = desktop.applyPhysicsToUserOffset(metrics(-20.0), 10.0);
	assert Math.abs(tensioning) < Math.abs(easing), `${easing} vs ${tensioning}`;
	assert easing === -10.0, `${easing}`;
}

test "BouncingScrollPhysics: overscroll a small list and a big list works the same way" {
	const small = bouncing.applyPhysicsToUserOffset(metrics(-20.0, 10.0), 10.0);
	const big = bouncing.applyPhysicsToUserOffset(metrics(-20.0, 1000.0), 10.0);
	assert small === big, `${small} vs ${big}`;
	assert small > 1.0 && small < 20.0, `${small}`;
}

test "BouncingScrollPhysics: frictionFactor" {
	assert desktop.frictionFactor(0.0) === 0.26 && bouncing.frictionFactor(0.0) === 0.52;
	assert near(desktop.frictionFactor(0.4), 0.0936) && near(bouncing.frictionFactor(0.4), 0.1872);
	assert near(desktop.frictionFactor(0.8), 0.0104) && near(bouncing.frictionFactor(0.8), 0.0208);
}

test "BouncingScrollPhysics: the fling and drag constants of scroll_physics.dart" {
	assert bouncing.minFlingVelocity() === 100.0 && bouncing.maxFlingVelocity() === 8000.0 && desktop.maxFlingVelocity() === 64000.0;
	assert bouncing.dragStartDistanceMotionThreshold() === 3.5 && bouncing.applyBoundaryConditions(metrics(0.0), -50.0) === 0.0;
	assert near(bouncing.carriedMomentum(1000.0), 0.000816 * Math.pow(1000.0, 1.967)) && bouncing.carriedMomentum(-1e9) === -40000.0;
}

test "ClampingScrollPhysics: a call at the current position is refused by name" {
	let message = "";
	try { new ClampingScrollPhysics().applyBoundaryConditions(metrics(500.0), 500.0); } catch (e) { message = (e as Error).message; }
	assert message.includes("ClampingScrollPhysics.applyBoundaryConditions") && message.includes("500"), message;
}

test "ClampingScrollPhysics: the overscroll past each edge" {
	const clamping = new ClampingScrollPhysics();
	assert clamping.applyBoundaryConditions(metrics(0.0), -30.0) === -30.0;
	assert clamping.applyBoundaryConditions(metrics(1000.0), 1040.0) === 40.0;
	assert clamping.applyBoundaryConditions(metrics(20.0), -30.0) === -30.0;
	assert clamping.applyBoundaryConditions(metrics(990.0), 1040.0) === 40.0;
	assert clamping.applyBoundaryConditions(metrics(500.0), 600.0) === 0.0;
}

test "the parent chain: AlwaysScrollable accepts a short list, NeverScrollable refuses any, the base asks for room" {
	const short = metrics(0.0, 0.0);
	assert !new ScrollPhysics().shouldAcceptUserOffset(short);
	assert new AlwaysScrollableScrollPhysics(new BouncingScrollPhysics()).shouldAcceptUserOffset(short);
	assert !new NeverScrollableScrollPhysics(new AlwaysScrollableScrollPhysics()).shouldAcceptUserOffset(metrics(10.0));
	assert new AlwaysScrollableScrollPhysics(desktop).maxFlingVelocity() === 64000.0, "a link that does not decide defers to its parent";
}

test "RangeMaintainingScrollPhysics: a shrink clamps an in-range offset, and an overscroll keeps its distance past a moved edge" {
	const range = new RangeMaintainingScrollPhysics();
	assert range.adjustPositionForNewDimensions(metrics(900.0), metrics(900.0, 500.0), false, 0.0) === 500.0;
	assert range.adjustPositionForNewDimensions(metrics(1030.0), metrics(1030.0, 800.0), false, 0.0) === 830.0;
	assert range.adjustPositionForNewDimensions(metrics(900.0), metrics(900.0, 500.0), true, 300.0) === 900.0;
}

test "creating the simulation does not alter the velocity for time 0" {
	const at: ScrollMetrics = { minScrollExtent: 0.0, maxScrollExtent: 100.0, pixels: 20.0, viewportDimension: 500.0, axisDirection: AxisDirection.Down, devicePixelRatio: 1.0 };
	const bounce = bouncing.createBallisticSimulation(at, 1000.0) as Simulation;
	const clamp = new ClampingScrollPhysics().createBallisticSimulation(at, 1000.0) as Simulation;
	assert Math.abs(bounce.dx(0.0) - 1000.0) < 1e-6 && Math.abs(clamp.dx(0.0) - 1000.0) < 1e-6, `${bounce.dx(0.0)} ${clamp.dx(0.0)}`;
}

function edgeOverscroll(pixels: float64): ScrollMetrics {
	return { minScrollExtent: 0.0, maxScrollExtent: 1000.0, pixels, viewportDimension: 500.0, axisDirection: AxisDirection.Down, devicePixelRatio: 1.0 };
}

test "BouncingScrollPhysics selects the rubber band spring on a leading edge overscroll at rest" {
	const still = bouncing.createBallisticSimulation(edgeOverscroll(-500.0), 0.0) as Simulation;
	const moving = bouncing.createBallisticSimulation(edgeOverscroll(-500.0), -100.0) as Simulation;
	const want = [-185.7511436536831, -69.00628466755506, -25.635736232654022, -9.523639409892818];
	for (let i: int32 = 0; i < 4; i += 1) {
		const x = still.x((i + 1) as float64 * 100.0);
		assert Math.abs(x - want[i]) < 0.01, `${(i + 1) * 100} ms: ${x}`;
	}
	assert Math.abs(still.x(200.0) - moving.x(200.0)) > 1e-10, "a moving release takes the other spring";
}

test "BouncingScrollPhysics selects the rubber band spring on a trailing edge overscroll at rest" {
	const still = bouncing.createBallisticSimulation(edgeOverscroll(1500.0), 0.0) as Simulation;
	const moving = bouncing.createBallisticSimulation(edgeOverscroll(1500.0), -100.0) as Simulation;
	const want = [1185.7511436536831, 1069.006284667555, 1025.635736232654, 1009.5236394098928];
	for (let i: int32 = 0; i < 4; i += 1) {
		const x = still.x((i + 1) as float64 * 100.0);
		assert Math.abs(x - want[i]) < 0.01, `${(i + 1) * 100} ms: ${x}`;
	}
	assert Math.abs(still.x(200.0) - moving.x(200.0)) > 1e-10, "a moving release takes the other spring";
}

test "a release at rest in range makes no simulation on either physics" {
	assert bouncing.createBallisticSimulation(edgeOverscroll(300.0), 0.0) === null;
	assert new ClampingScrollPhysics().createBallisticSimulation(edgeOverscroll(300.0), 0.0) === null;
	assert new ClampingScrollPhysics().createBallisticSimulation(edgeOverscroll(1000.0), 500.0) === null, "clamping at the end flinging on";
}
