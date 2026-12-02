// N animated values on Neon's clock, every one retargeted every frame, frames stepped by hand.
// Prints wall ms for the whole run. Native: msc build bench/motion/retargetStorm.ms; JS: --target=js, run under node.
import { AnimatedValue, timing } from "pulse/src/value";
import { MotionPolicy } from "pulse/src/policy";
import { neonClock } from "../../src/motion/neon";
import { useManualFrames } from "../../src/animation/frame";

const FRAMES: int32 = 200;
const counts: int32[] = [100, 1000, 4000];

function storm(count: int32): float64 {
	const frames = useManualFrames();
	const values: AnimatedValue[] = [];
	for (let i: int32 = 0; i < count; i += 1) {
		values.push(new AnimatedValue(0, neonClock(), new MotionPolicy()));
	}
	const started = performance.now();
	for (let f: int32 = 0; f < FRAMES; f += 1) {
		for (let i: int32 = 0; i < count; i += 1) {
			values[i].animate(timing(((f + i) % 7) * 10 + 5, { duration: 1000 }));
		}
		frames.step(1);
	}
	const elapsed = performance.now() - started;
	for (const value of values) { value.dispose(); }
	return elapsed;
}

for (const count of counts) {
	const total = storm(count);
	console.log("retarget storm n=" + count.toString() + " frames=" + FRAMES.toString() + ": " + total.toFixed(0) + " ms total, " + (total / FRAMES).toFixed(2) + " ms/frame");
}
