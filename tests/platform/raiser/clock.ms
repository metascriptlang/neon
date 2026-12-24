import { cancelFrame, requestFrame } from "../../../src/animation/frame";
import { element } from "../../../src/macros/ui/element";
import { View } from "../../../src/components/primitives";
import { NeonEvent } from "../../../src/render/event";
import { NeonNode } from "../../../src/render/hostTypes";
import { createAnimatedValue } from "../../../src/motion/neonValues";
import { timing } from "pulse/src/value";
import { mountGuest } from "../../../src/platform/raiser/guest";

export { raiserDispatch, raiserDispose, raiserFrame } from "../../../src/platform/raiser/guest";

let log: number[] = [];
let intervals: number[] = [];
let frames: int32[] = [];

export function startInterval(ms: number): void {
	intervals.push(setInterval((): void => { log.push(performance.now()); }, ms));
}

export function reset(): void {
	for (const id of intervals) { clearInterval(id); }
	for (const id of frames) { cancelFrame(id); }
	intervals = [];
	frames = [];
	log = [];
}

export function eventAge(root: int32): void {
	mountGuest(root, (): NeonNode => element(<View onPointerDown={(e: NeonEvent): void => { log.push(performance.now() - e.timeStamp); }} />));
}

export function startFrames(count: number): void {
	let left = count;
	const step = (time: number): void => {
		log.push(time);
		left = left - 1;
		if (left > 0) { frames = [requestFrame(step)]; }
	};
	frames = [requestFrame(step)];
}

export function glide(to: number): void {
	const [shown, value] = createAnimatedValue(0.0);
	value.subscribe((next: number): void => { log.push(next); });
	value.animate(timing(to, { duration: 200 }));
}

export function startTimeout(ms: number): void {
	setTimeout((): void => { log.push(-1); }, ms);
}

export function logLength(): number {
	return log.length;
}

export function takeLog(): string {
	const out: string[] = [];
	for (const at of log) { out.push(`${at}`); }
	log = [];
	return out.join(",");
}

extern function clockTestAsk(): Promise<number> from "clockTest.ask";

export function ask(): void {
	clockTestAsk().then((answer: number): void => { log.push(answer); });
}

extern function clockTestTurn(): void from "clockTest.turn";

export function turnHostLoop(): void {
	clockTestTurn();
}

export function dateNow(): number {
	return Date.now();
}
