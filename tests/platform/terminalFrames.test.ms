import { flush } from "../../src/core/runtime";
import { createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { Host, HostNode } from "../../src/render/hostTypes";
import { View, Text } from "../../src/components/primitives";
import { framePending, requestFrame, setFrameDriver, useManualFrames } from "../../src/animation/frame";
import { useAnimatedValue } from "../../src/motion/neon";
import { TerminalClock, TerminalRun, runTerminal } from "../../src/platform/terminal/run";
import { TerminalSurface } from "../../src/platform/terminal/tty";
import { ENTER_INPUT, RESTORE_INPUT } from "../../src/platform/terminal/screen";
import { timing } from "pulse/src/value";
import { Easing } from "pulse/src/easing";
import { FakeSurface, ManualTerminal } from "./terminalHarness";

const FRAME_MS = 16;
const SYNC_BEGIN = "\x1b[?2026h";
const SYNC_END = "\x1b[?2026l";

function Meter(): NeonNode {
	const [read, value] = useAnimatedValue(0);
	value.animate(timing(100, { duration: 160, easing: Easing.linear }), null);
	return <View><Text>{"meter " + Math.round(read()).toString()}</Text></View>;
}

function rule(): NeonNode {
	return (h: Host, parent: HostNode, before: HostNode | null): void => {
		h.insertBefore(parent, h.createElement("hr"), before);
	};
}

function meterOf(fake: FakeSurface): number {
	const line = fake.screen.text(0);
	if (!line.startsWith("meter ")) { throw new Error("terminal frames: no meter on the first row: " + line); }
	return parseInt(line.substring("meter ".length)) as number;
}

function start(app: NeonNode, columns: int32 = 20, rows: int32 = 6): [TerminalRun, FakeSurface, ManualTerminal] {
	setFrameDriver(null);
	const fake = new FakeSurface(columns, rows);
	const terminal = new ManualTerminal();
	const run = runTerminal(app, { surface: fake.surface(), clock: terminal.clock(), frameMs: FRAME_MS });
	return [run, fake, terminal];
}

test "a terminal app takes the terminal, paints once, and hands it back on stop" {
	const [run, fake, terminal] = start(<Text>hello</Text>);
	assert fake.attached, "the surface is claimed while the app runs";
	assert fake.restore === RESTORE_INPUT, "the surface is told the sequence that undoes the app";
	assert fake.writes[0] === ENTER_INPUT, "the alternate screen, hidden cursor and no wrap come first";
	assert fake.screen.alternate && !fake.screen.cursorVisible && !fake.screen.wrap, "the terminal is in the app's mode";
	assert fake.writes.length === 2, "enter and one frame, got " + fake.writes.length.toString();
	assert fake.writes[1].startsWith(SYNC_BEGIN) && fake.writes[1].endsWith(SYNC_END), "a frame is one synchronized write";
	assert fake.screen.text(0) === "hello", "the first paint holds the content";
	assert terminal.pending() === 0 && !framePending(), "a static app has nothing scheduled";

	run.stop();
	assert fake.writes[fake.writes.length - 1] === RESTORE_INPUT, "stop writes the restore sequence last";
	assert !fake.attached, "stop gives the terminal back";
	assert !fake.screen.alternate && fake.screen.cursorVisible && fake.screen.wrap && !fake.screen.syncOpen, "the terminal is as it was found";
	run.stop();
	assert fake.writes.length === 3, "a second stop writes nothing";
}

test "a terminal app presents one screen per frame while a value animates and sleeps once it settles" {
	const [run, fake, terminal] = start(<Meter />);
	assert meterOf(fake) === 0, "the first paint shows the starting value";
	const first = fake.writes.length;
	assert terminal.pending() === 1, "the running animation asked for its first frame";
	terminal.advance(FRAME_MS - 1);
	assert fake.writes.length === first, "the first frame waits one interval after the first paint";
	terminal.advance(1);
	assert fake.writes.length === first + 1 && meterOf(fake) === 10, "and then shows the value that interval reached";

	const shown: number[] = [meterOf(fake)];
	for (let i = 0; i < 12; i += 1) {
		terminal.advance(FRAME_MS);
		shown.push(meterOf(fake));
	}
	for (let i = 1; i < shown.length; i += 1) {
		assert shown[i] >= shown[i - 1], "the value never goes back";
	}
	assert meterOf(fake) === 100, "the value settled on its target";
	const frames = fake.writes.length - first;
	assert frames === 10, "one write per frame that moved the value, got " + frames.toString();
	for (let i = first; i < fake.writes.length; i += 1) {
		assert fake.writes[i].startsWith(SYNC_BEGIN) && fake.writes[i].endsWith(SYNC_END), "every frame is one synchronized write";
	}
	assert terminal.pending() === 0 && !framePending(), "a settled app has no frame or wake pending";

	const settled = fake.writes.length;
	terminal.advance(5000);
	assert fake.writes.length === settled, "an idle app writes nothing";
	run.stop();
}

test "a terminal app with no frameMs caps at 60 frames a second" {
	setFrameDriver(null);
	const fake = new FakeSurface(20, 6);
	const terminal = new ManualTerminal();
	const run = runTerminal(<Meter />, { surface: fake.surface(), clock: terminal.clock() });
	const first = fake.writes.length;
	terminal.advance(16);
	assert fake.writes.length === first, "16 ms is short of a 60 Hz frame";
	terminal.advance(1);
	assert fake.writes.length === first + 1, "17 ms reaches it";
	run.stop();
}

test "a terminal app presents a change nothing animated, then sleeps again" {
	const [count, setCount] = createSignal<int32>(0);
	const [run, fake, terminal] = start(<Text>{"count " + count().toString()}</Text>);
	const first = fake.writes.length;
	terminal.advance(FRAME_MS * 4);
	assert fake.writes.length === first, "no change, no write";

	setCount(7);
	flush();
	assert terminal.pending() === 1, "a changed screen asks for one frame";
	assert fake.screen.text(0) === "count 0", "nothing is written before the frame";
	terminal.advance(FRAME_MS);
	assert fake.screen.text(0) === "count 7", "the change reaches the screen on the next frame";
	assert fake.writes.length === first + 1, "as one write";
	assert terminal.pending() === 0, "the host sleeps again";
	run.stop();
}

test "a terminal app presents at most one screen per frame interval" {
	const [run, fake, terminal] = start(<Meter />);
	const first = fake.writes.length;
	for (let i = 0; i < 50; i += 1) { terminal.advance(4); }
	const frames = fake.writes.length - first;
	assert frames <= 13, "200 ms of 4 ms ticks fit one screen per 16 ms, got " + frames.toString();
	assert frames >= 8, "the cap does not starve the animation, got " + frames.toString();
	run.stop();
}

test "a terminal app repaints in full at the new size when the terminal resizes" {
	const [run, fake, terminal] = start(<View><Text>title</Text>{rule()}</View>, 20, 6);
	assert fake.screen.text(1) === "─".repeat(20), "the rule fills the first width";
	const before = fake.writes.length;

	fake.resize(40, 8);
	assert terminal.pending() === 1, "a resize asks for a frame";
	terminal.advance(FRAME_MS);
	assert fake.writes.length === before + 1, "one write repaints";
	assert fake.writes[before].indexOf("\x1b[2J") >= 0, "the repaint clears the screen first";
	assert fake.screen.text(0) === "title", "the content is painted again";
	assert fake.screen.text(1) === "─".repeat(40), "the rule fills the new width";
	assert terminal.pending() === 0, "and the host sleeps";
	run.stop();
}

test "an error in a frame gives the terminal back and reports the error" {
	const [run, fake, terminal] = start(<Text>hello</Text>);
	requestFrame((time: number): void => { throw new Error("boom in a frame"); });
	let thrown = "";
	try { terminal.advance(FRAME_MS); } catch (e) { thrown = String(e); }
	assert thrown.indexOf("boom in a frame") >= 0, "the surface was told the error: " + thrown;
	assert fake.crashed !== null && (fake.crashed as string).indexOf("boom in a frame") >= 0, "the crash names the error";
	assert fake.writes[fake.writes.length - 1] === RESTORE_INPUT, "the terminal was restored before the report";
	assert !fake.attached && !fake.screen.alternate && fake.screen.cursorVisible, "and handed back";
	assert terminal.pending() === 0, "no timer survives the crash";
	run.stop();
}

test "an error while mounting gives the terminal back and is thrown to the caller" {
	setFrameDriver(null);
	const fake = new FakeSurface(20, 6);
	const terminal = new ManualTerminal();
	const broken: NeonNode = (h: Host, parent: HostNode, before: HostNode | null): void => {
		throw new Error("boom in a mount");
	};
	let thrown = "";
	try { runTerminal(broken, { surface: fake.surface(), clock: terminal.clock() }); } catch (e) { thrown = String(e); }
	assert thrown.indexOf("boom in a mount") >= 0, "the caller sees the mount error: " + thrown;
	assert fake.writes[fake.writes.length - 1] === RESTORE_INPUT, "the terminal was restored";
	assert !fake.attached && !fake.screen.alternate && fake.screen.cursorVisible, "and handed back";
	assert !framePending(), "no frame stays requested";
}

test "a terminal app refuses to start after something already asked for a frame" {
	useManualFrames();
	requestFrame((time: number): void => {});
	const fake = new FakeSurface(20, 6);
	const terminal = new ManualTerminal();
	let thrown = "";
	try { runTerminal(<Text>hello</Text>, { surface: fake.surface(), clock: terminal.clock() }); } catch (e) { thrown = String(e); }
	assert thrown.indexOf("a frame was requested") >= 0, "the refusal names the cause: " + thrown;
	assert fake.writes.length === 0 && !fake.attached, "the terminal was never touched";
	setFrameDriver(null);
}

test "a frame interval that is not above zero is refused by name" {
	setFrameDriver(null);
	const fake = new FakeSurface(20, 6);
	let thrown = "";
	try { runTerminal(<Text>hello</Text>, { surface: fake.surface(), frameMs: 0 }); } catch (e) { thrown = String(e); }
	assert thrown.indexOf("frameMs") >= 0, thrown;
	assert fake.writes.length === 0, "the terminal was never touched";
}

test "a frame wake that fires early does not run the frame before its interval is over" {
	setFrameDriver(null);
	const fake = new FakeSurface(20, 6);
	const terminal = new ManualTerminal();
	const base = terminal.clock();
	let early = false;
	const clock: TerminalClock = {
		now: base.now,
		wakeAt: (time: number, wake: () => void): (() => void) => {
			if (early) {
				early = false;
				return base.wakeAt(time - 1, wake);
			}
			return base.wakeAt(time, wake);
		},
	};
	const run = runTerminal(<Text>hello</Text>, { surface: fake.surface(), clock, frameMs: FRAME_MS });
	let ran = 0;
	early = true;
	requestFrame((time: number): void => { ran += 1; });
	terminal.advance(FRAME_MS - 1);
	assert ran === 0, "the early wake found the interval unfinished and waited";
	terminal.advance(1);
	assert ran === 1, "the frame ran once the interval was over";
	run.stop();
}

function screenTimes(frameCosts: number[], writeMs: number): number[] {
	setFrameDriver(null);
	const fake = new FakeSurface(20, 6);
	const terminal = new ManualTerminal();
	const real = fake.surface();
	const stamps: number[] = [];
	const timed: TerminalSurface = {
		size: real.size,
		write: (chunk: string): void => {
			real.write(chunk);
			if (chunk.indexOf(SYNC_BEGIN) >= 0) {
				stamps.push(terminal.time);
				terminal.time += writeMs;
			}
		},
		attach: real.attach,
		readInput: real.readInput,
		interrupt: real.interrupt,
		crash: real.crash,
	};
	const [count, setCount] = createSignal<int32>(0);
	const run = runTerminal(<Text>{"n " + count().toString()}</Text>, { surface: timed, clock: terminal.clock(), input: false, frameMs: FRAME_MS });
	let frame = 0;
	const tick = (time: number): void => {
		terminal.time += frameCosts[frame % frameCosts.length];
		frame += 1;
		setCount(frame);
		flush();
		if (frame < 60) { requestFrame(tick); }
	};
	requestFrame(tick);
	terminal.advance(3000);
	run.stop();
	return stamps;
}

function gaps(stamps: number[]): [number, number] {
	let smallest: number = 1000000;
	let largest: number = 0;
	for (let i = 1; i < stamps.length; i += 1) {
		smallest = Math.min(smallest, stamps[i] - stamps[i - 1]);
		largest = Math.max(largest, stamps[i] - stamps[i - 1]);
	}
	return [smallest, largest];
}

test "a screen is never written less than the interval after the last one, whatever each frame cost" {
	const stamps = screenTimes([7, 0, 9, 1, 0, 8], 0);
	assert stamps.length > 40, "the screens kept coming: " + stamps.length.toString();
	const smallest = gaps(stamps)[0];
	assert smallest >= FRAME_MS, "the closest two screens were " + smallest.toString() + " ms apart";
}

test "a screen that takes time to write still comes once per interval" {
	const stamps = screenTimes([0], 5);
	assert stamps.length > 40, "the screens kept coming: " + stamps.length.toString();
	const [smallest, largest] = gaps(stamps);
	assert smallest >= FRAME_MS, "the closest two screens were " + smallest.toString() + " ms apart";
	assert largest <= FRAME_MS, "the write's own time pushed the next screen out to " + largest.toString() + " ms";
}
