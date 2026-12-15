// Flutter's Simulation (physics/simulation.dart @f101991), with time in ms as pulse keeps it and velocity in px/s, over
// pulse's scroll simulations (pulse/src/scrollSimulation.ms), which are structs.
import {
	BouncingScrollSimulation, ClampingScrollSimulation, ScrollSpringSimulation, position, velocity, isDone,
} from "pulse/src/scrollSimulation";

export abstract class Simulation {
	abstract x(tMs: float64): float64;
	abstract dx(tMs: float64): float64;
	abstract isDone(tMs: float64): boolean;
}

export class BouncingSimulation extends Simulation {
	s: BouncingScrollSimulation;
	constructor(s: BouncingScrollSimulation) { super(); this.s = s; }
	x(tMs: float64): float64 { return this.s.position(tMs); }
	dx(tMs: float64): float64 { return this.s.velocity(tMs); }
	isDone(tMs: float64): boolean { return this.s.isDone(tMs); }
}

export class ClampingSimulation extends Simulation {
	s: ClampingScrollSimulation;
	constructor(s: ClampingScrollSimulation) { super(); this.s = s; }
	x(tMs: float64): float64 { return this.s.position(tMs); }
	dx(tMs: float64): float64 { return this.s.velocity(tMs); }
	isDone(tMs: float64): boolean { return this.s.isDone(tMs); }
}

export class SpringSimulation extends Simulation {
	s: ScrollSpringSimulation;
	constructor(s: ScrollSpringSimulation) { super(); this.s = s; }
	x(tMs: float64): float64 { return this.s.position(tMs); }
	dx(tMs: float64): float64 { return this.s.velocity(tMs); }
	isDone(tMs: float64): boolean { return this.s.isDone(tMs); }
}
