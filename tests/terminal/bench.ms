import { exit } from "std/process";
import { flush } from "../../src/core/runtime";
import { NeonNode } from "../../src/render/node";
import { Host, HostNode } from "../../src/render/hostTypes";
import { Text } from "../../src/components/primitives";
import { useAnimatedValue } from "../../src/motion/neon";
import { TerminalClock, TerminalRun, runTerminal } from "../../src/platform/terminal/run";
import { terminalHost } from "../../src/platform/terminal/host";
import { paintTree } from "../../src/platform/terminal/paint";
import { ScreenDiff } from "../../src/platform/terminal/screen";
import { createTerminalNode } from "../../src/platform/terminal/types";
import { TerminalSize, TerminalSurface } from "../../src/platform/terminal/tty";
import { timing } from "pulse/src/value";
import { Easing } from "pulse/src/easing";

const FRAME_MS: float64 = 16;
const FRAMES = 120;
const WALL_MS = 1500;
const ANIMATION_MS = 60000;
const TARGET: float64 = 6000000;
const COLUMNS = 80;
const SIZES: int32[] = [10, 100, 1000];
const BAR_SIZE: int32 = 100;
const BAR_SHARE = 0.25;

class Counting {
	writes: int32 = 0;
	bytes: int32 = 0;
	rows: int32;

	constructor(rows: int32) {
		this.rows = rows;
	}

	surface(): TerminalSurface {
		return {
			size: (): TerminalSize => ({ columns: COLUMNS, rows: this.rows }),
			write: (chunk: string): void => {
				this.writes += 1;
				this.bytes += chunk.length;
			},
			attach: (restore: string, resized: () => void): (() => void) => (): void => {},
			readInput: (onBytes: (bytes: int32[]) => void): (() => void) => (): void => {},
			interrupt: (): void => {},
			crash: (message: string): never => { throw new Error("bench: " + message); },
		};
	}
}

class Timer {
	at: float64;
	wake: () => void;
	live: boolean = true;

	constructor(at: float64, wake: () => void) {
		this.at = at;
		this.wake = wake;
	}
}

class StepClock {
	time: float64 = 0;
	private timers: Timer[] = [];

	clock(): TerminalClock {
		return {
			now: (): number => this.time,
			wakeAt: (time: number, wake: () => void): (() => void) => {
				const timer = new Timer(time, wake);
				this.timers.push(timer);
				return (): void => { timer.live = false; };
			},
		};
	}

	step(): boolean {
		let next: Timer | null = null;
		for (const timer of this.timers) {
			if (timer.live && (next === null || timer.at < (next as Timer).at)) { next = timer; }
		}
		if (next === null) { return false; }
		const due = next as Timer;
		due.live = false;
		this.timers = this.timers.filter((timer: Timer): boolean => timer.live);
		this.time = Math.max(this.time, due.at);
		due.wake();
		flush();
		return true;
	}
}

function cell(index: int32): NeonNode {
	const [read, value] = useAnimatedValue(0);
	value.animate(timing(TARGET, { duration: ANIMATION_MS, easing: Easing.linear }), null);
	return <Text>{"cell " + index.toString() + " " + Math.round(read()).toString()}</Text>;
}

function still(index: int32): NeonNode {
	return <Text>{"cell " + index.toString() + " static"}</Text>;
}

function board(n: int32, animated: int32 = n): NeonNode {
	return (h: Host, parent: HostNode, before: HostNode | null): void => {
		for (let i: int32 = 0; i < n; i += 1) { (i < animated ? cell(i) : still(i))(h, parent, before); }
	};
}

function fixed(value: number, digits: int32): string {
	const scale = Math.pow(10, digits);
	return (Math.round(value * scale) / scale).toString();
}

function measureEvaluator(n: int32, animated: int32 = n): [number, number] {
	const counting = new Counting(n);
	const clock = new StepClock();
	const run = runTerminal(board(n, animated), { surface: counting.surface(), clock: clock.clock(), input: false });
	while (counting.writes < 4) { if (!clock.step()) { throw new Error(`bench: the app stopped asking for frames at n=${n}`); } }
	const startWrites = counting.writes;
	const startBytes = counting.bytes;
	const started = performance.now();
	while (counting.writes - startWrites < FRAMES) { if (!clock.step()) { throw new Error(`bench: the app stopped asking for frames at n=${n}`); } }
	const elapsed = performance.now() - started;
	const frames = counting.writes - startWrites;
	const bytes = counting.bytes - startBytes;
	run.stop();
	if (frames !== FRAMES) { throw new Error(`bench: ${frames} frames presented of ${FRAMES} asked at n=${n}`); }
	return [elapsed / frames, bytes / frames];
}

function measurePresent(n: int32): [number, number] {
	const host = terminalHost();
	const root = createTerminalNode("box");
	const texts: HostNode[] = [];
	for (let i: int32 = 0; i < n; i += 1) {
		const box = host.createElement("text");
		const text = host.createText("cell " + i.toString() + " 0");
		host.append(box, text);
		host.append(root as unknown as HostNode, box);
		texts.push(text);
	}
	const diff = new ScreenDiff();
	let paintMs: number = 0;
	let drawMs: number = 0;
	for (let frame = 0; frame < FRAMES; frame += 1) {
		for (let i: int32 = 0; i < n; i += 1) { host.setText(texts[i], "cell " + i.toString() + " " + (frame * 1000 + i).toString()); }
		const a = performance.now();
		const lines = paintTree(root, COLUMNS);
		const b = performance.now();
		diff.draw(lines, COLUMNS, n);
		const c = performance.now();
		paintMs += b - a;
		drawMs += c - b;
	}
	return [paintMs / FRAMES, drawMs / FRAMES];
}

function measureBaseline(n: int32): [number, number] {
	let bytes = 0;
	let sink = 0;
	const started = performance.now();
	for (let frame = 0; frame < FRAMES; frame += 1) {
		const value = Math.min(TARGET, (TARGET * frame * FRAME_MS) / ANIMATION_MS);
		let chunk = "\x1b[?2026h";
		for (let i: int32 = 0; i < n; i += 1) {
			chunk += "\x1b[" + (i + 1).toString() + ";1H" + "cell " + i.toString() + " " + Math.round(value).toString() + "\x1b[K";
		}
		chunk += "\x1b[?2026l";
		bytes += chunk.length;
		sink += chunk.length;
	}
	const elapsed = performance.now() - started;
	if (sink !== bytes) { throw new Error("bench: baseline sink drifted"); }
	return [elapsed / FRAMES, bytes / FRAMES];
}

const wallResults: string[] = [];

function wall(index: int32, finish: () => void): void {
	if (index >= SIZES.length) {
		finish();
		return;
	}
	const n = SIZES[index];
	const counting = new Counting(n);
	const run = runTerminal(board(n), { surface: counting.surface(), input: false });
	const started = performance.now();
	setTimeout((): void => {
		const seconds = (performance.now() - started) / 1000;
		run.stop();
		wallResults.push(`N=${n} wall clock: ${fixed(counting.writes / seconds, 1)} frames/s against the cap ${fixed(1000 / FRAME_MS, 1)}`);
		wall(index + 1, finish);
	}, WALL_MS);
}

function main(): void {
	let barOk = true;
	for (const n of SIZES) {
		const [evaluator, bytes] = measureEvaluator(n);
		const [baseline, baselineBytes] = measureBaseline(n);
		const [paint, draw] = measurePresent(n);
		console.log(`N=${n} of that, paintTree ${fixed(paint, 3)} ms and the screen diff ${fixed(draw, 3)} ms per frame`);
		const share = evaluator / FRAME_MS;
		console.log(`N=${n} evaluator ${fixed(evaluator, 3)} ms/frame (${fixed(share * 100, 1)}% of ${FRAME_MS} ms), ${fixed(bytes, 0)} bytes/frame; baseline ${fixed(baseline, 3)} ms/frame, ${fixed(baselineBytes, 0)} bytes/frame; ratio ${fixed(evaluator / baseline, 1)}x`);
		if (n === BAR_SIZE && share > BAR_SHARE) { barOk = false; }
	}
	const [sparse, sparseBytes] = measureEvaluator(1000, 10);
	console.log(`N=1000 with 10 animated: evaluator ${fixed(sparse, 3)} ms/frame (${fixed(sparse / FRAME_MS * 100, 1)}% of ${FRAME_MS} ms), ${fixed(sparseBytes, 0)} bytes/frame`);
	wall(0, (): void => {
		for (const line of wallResults) { console.log(line); }
		console.log(barOk ? `PASS N=${BAR_SIZE} evaluator is within ${BAR_SHARE * 100}% of a frame` : `FAIL N=${BAR_SIZE} evaluator exceeds ${BAR_SHARE * 100}% of a frame`);
		exit(barOk ? 0 : 1);
	});
}

main();
