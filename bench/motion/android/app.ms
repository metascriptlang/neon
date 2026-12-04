import { runApp, nativeViewOf } from "../../../src/platform/native/host";
import { requestFrame } from "../../../src/animation/frame";
import { benchChildCount } from "./bench.h";
import { ANIMATION_MS, log, mount, stageApp, stageRoot } from "./field";
import { NeonNode } from "../../../src/render/node";
import { exit } from "std/process";

const SIZES: int32[] = [1, 100, 500, 1000];
const MODES: string[] = ["neon", "objectAnimator", "viewPropertyAnimator"];
const ROUNDS: int32 = 5;
const WARMUP_MS: float64 = 1500;
const WINDOW_MS: float64 = 9000;
const GAP_MS: float64 = 500;

function runConfig(index: int32, configs: string[][]): void {
	if (index === configs.length) {
		log("BENCH done");
		exit(0);
		return;
	}
	const mode = configs[index][0];
	const count = parseInt(configs[index][1]) as int32;
	const label = `${mode} ${count}`;
	log(`BENCH mount ${label} round ${configs[index][2]}`);
	const stop = mount(mode, count);
	setTimeout((): void => {
		log(`BENCH window ${label} round ${configs[index][2]}`);
		let ticks: int32 = 0;
		let last: float64 = 0;
		let worst: float64 = 0;
		let counting = mode === "neon";
		const tick = (time: float64): void => {
			if (!counting) { return; }
			ticks += 1;
			if (last > 0) { worst = Math.max(worst, time - last); }
			last = time;
			requestFrame(tick);
		};
		if (counting) { requestFrame(tick); }
		setTimeout((): void => {
			counting = false;
			if (mode === "neon") { log(`BENCH ticks ${ticks} worst gap ${worst.toFixed(1)} ms in ${label} round ${configs[index][2]}`); }
			log(`BENCH end ${label} round ${configs[index][2]}`);
			stop();
			log(`BENCH left ${benchChildCount(nativeViewOf(stageRoot()))} fields after ${label}`);
			setTimeout((): void => { runConfig(index + 1, configs); }, GAP_MS);
		}, WINDOW_MS);
	}, WARMUP_MS);
}

function run(): void {
	const configs: string[][] = [];
	for (let round: int32 = 1; round <= ROUNDS; round += 1) {
		for (let s: int32 = 0; s < SIZES.length; s += 1) {
			const size = SIZES[round % 2 === 1 ? s : SIZES.length - 1 - s];
			for (let m: int32 = 0; m < MODES.length; m += 1) {
				configs.push([MODES[(m + round) % MODES.length], size.toString(), round.toString()]);
			}
		}
	}
	runConfig(0, configs);
}

export function MotionBench(): NeonNode {
	return stageApp(run);
}

runApp(MotionBench);
