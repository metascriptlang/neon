import { runApp } from "../../../src/platform/native/host";
import { NeonNode } from "../../../src/render/node";
import { log, mount, stageApp } from "./field";
import { exit } from "std/process";

const SIZES: int32[] = [100, 500, 1000];
const HOLD_MS: float64 = 14000;
const GAP_MS: float64 = 1500;

function step(index: int32): void {
	if (index === SIZES.length) {
		log("PROFILE done");
		exit(0);
		return;
	}
	log(`PROFILE neon ${SIZES[index]}`);
	const stop = mount("neon", SIZES[index]);
	setTimeout((): void => {
		log(`PROFILE end neon ${SIZES[index]}`);
		stop();
		setTimeout((): void => { step(index + 1); }, GAP_MS);
	}, HOLD_MS);
}

export function MotionProfile(): NeonNode {
	return stageApp((): void => { step(0); });
}

runApp(MotionProfile);
