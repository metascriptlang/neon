import { requestFrame } from "../../../src/animation/frame";

export { raiserDispatch, raiserDispose, raiserFrame } from "../../../src/platform/raiser/guest";

let log: number[] = [];

export function startInterval(ms: number): void {
	setInterval((): void => { log.push(performance.now()); }, ms);
}

export function startFrames(count: number): void {
	let left = count;
	const step = (time: number): void => {
		log.push(time);
		left = left - 1;
		if (left > 0) { requestFrame(step); }
	};
	requestFrame(step);
}

export function takeLog(): string {
	const out: string[] = [];
	for (const at of log) { out.push(`${at}`); }
	log = [];
	return out.join(",");
}

export function dateNow(): number {
	return Date.now();
}
