import { requestFrame } from "../../../src/animation/frame";

export { raiserDispatch, raiserDispose, raiserFrame } from "../../../src/platform/raiser/guest";

let log: number[] = [];
let intervals: number[] = [];

export function startInterval(ms: number): void {
	intervals.push(setInterval((): void => { log.push(performance.now()); }, ms));
}

export function reset(): void {
	for (const id of intervals) { clearInterval(id); }
	intervals = [];
	log = [];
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
