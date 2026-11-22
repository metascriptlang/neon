import { ConformanceCase, ConformanceSupport } from "pulse/src/conformance";
import { nativeLayerEngine } from "../../src/platform/native/host";
import { FrameDriver, ManualFrames, setFrameDriver, wallClockWake } from "../../src/animation/frame";
import { LayerEngine } from "../../src/platform/native/layerEngine";
import { nmLayerSetNow } from "./nativeBridgeMock.h";
import { wakeFires } from "../../src/motion/wake";

export function wallLikeDriver(clock: ManualFrames): FrameDriver {
	return {
		now: (): number => clock.time,
		schedule: (fire: (target: number) => void): void => { clock.fire = fire; },
		wakeAt: wallClockWake,
	};
}

export function controlledAt(time: number): ManualFrames {
	const clock = new ManualFrames();
	clock.time = time;
	setFrameDriver({
		now: (): number => clock.time,
		schedule: (fire: (target: number) => void): void => { clock.fire = fire; },
		wakeAt: (at: number, wake: () => void): (() => void) => {
			clock.wakeTime = at;
			clock.wake = wake;
			return (): void => { clock.wake = null; clock.wakeTime = Infinity; };
		},
	});
	return clock;
}

let holds: int32 = 0;

export struct StepMark {
	fires: int32;
	holds: int32;
	frames: int32;
}

export function markSteps(frames: ManualFrames): StepMark {
	return { fires: wakeFires(), holds, frames: frames.frames };
}

export function heldOnly(mark: StepMark, frames: ManualFrames, count: int32): string {
	if (wakeFires() !== mark.fires) {
		return "the app thread took " + (wakeFires() - mark.fires).toString() + " motion steps";
	}
	if (holds - mark.holds !== count || frames.frames - mark.frames !== count) {
		return "holds " + (holds - mark.holds).toString() + ", frames " + (frames.frames - mark.frames).toString() + " for " + count.toString() + " steps";
	}
	return "";
}

export function mockLayerEngine(): LayerEngine {
	const engine = nativeLayerEngine();
	return {
		owns: engine.owns,
		write: engine.write,
		read: engine.read,
		animate: engine.animate,
		remove: engine.remove,
		hold: (timeMs: float64): void => {
			holds += 1;
			nmLayerSetNow(timeMs);
		},
	};
}

// native.ms planLayers: a player that repeats with a repeat delay is not handable.
const REPEAT_DELAY: string[] = ["time.repeat"];
// NativeRuns.alignAll hands a run over only while the player runs; these stay paused.
const PAUSED_PLAYERS: string[] = ["seek.silent", "seek.events"];
// neon.ms useAnimatedValue: a value that is not Replace runs through signals, not the layer.
const NOT_REPLACE: string[] = ["contention.blend", "contention.none"];
// NativeElementValue.animate hands over spring and timing only.
const UNHANDED_SPECS: string[] = ["decay", "sequence"];
// The reads are derived values Pulse computes on the app thread.
const DERIVED_READS: string[] = ["derived", "derived.color"];

export function layerSupport(testCase: ConformanceCase): ConformanceSupport {
	const name = testCase.name;
	const evaluated = REPEAT_DELAY.includes(name) || PAUSED_PLAYERS.includes(name) ||
		NOT_REPLACE.includes(name) || UNHANDED_SPECS.includes(name) || DERIVED_READS.includes(name);
	return evaluated ? ConformanceSupport.Evaluator : ConformanceSupport.Engine;
}
