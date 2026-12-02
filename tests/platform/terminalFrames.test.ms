import { flush } from "../../src/core/runtime";
import { createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { View, Text } from "../../src/components/primitives";
import { ManualFrames, setFrameDriver } from "../../src/animation/frame";
import { useAnimatedValue } from "../../src/motion/neon";
import { TerminalClock, runTerminal } from "../../src/platform/terminal/run";
import { timing } from "pulse/src/value";

const FRAME_MS = 16;

function wallOf(manual: ManualFrames): TerminalClock {
	return {
		now: (): number => manual.time,
		wakeAt: (time: number, wake: () => void): (() => void) => {
			manual.wakeTime = time;
			manual.wake = wake;
			return (): void => { manual.wake = null; manual.wakeTime = Infinity; };
		},
	};
}

function Meter(): NeonNode {
	const [read, value] = useAnimatedValue(0);
	value.animate(timing(100, { duration: 160 }), null);
	return <View><Text>{"meter " + Math.round(read()).toString()}</Text></View>;
}

function meterOf(screen: string): number {
	const at = screen.indexOf("meter ");
	if (at < 0) { throw new Error("terminal frames: no meter on the screen: " + screen); }
	return parseInt(screen.substring(at + "meter ".length));
}

test "a terminal app presents one screen per frame while a value animates and sleeps once it settles" {
	const manual = new ManualFrames();
	const screens: string[] = [];
	const stop = runTerminal(<Meter />, {
		width: 20,
		write: (chunk: string): void => { screens.push(chunk); },
		clock: wallOf(manual),
	});
	assert screens.length === 1, "the first paint is one write, got " + screens.length.toString();
	assert meterOf(screens[0]) === 0, "the first paint shows the starting value";

	for (let i = 0; i < 14; i += 1) { manual.advance(FRAME_MS); }
	assert screens.length >= 6, "frames reached the screen while the value moved, got " + screens.length.toString();
	for (let i = 1; i < screens.length; i += 1) {
		assert meterOf(screens[i]) > meterOf(screens[i - 1]), "every presented screen shows a later value";
	}
	assert meterOf(screens[screens.length - 1]) === 100, "the value settled on its target";
	assert manual.wake === null && manual.fire === null, "a settled app has no frame or wake pending";

	const settled = screens.length;
	for (let i = 0; i < 60; i += 1) { manual.advance(FRAME_MS); }
	assert screens.length === settled, "an idle app writes nothing";
	stop();
	setFrameDriver(null);
}

test "a terminal app presents a change nothing animated, then sleeps again" {
	const manual = new ManualFrames();
	const screens: string[] = [];
	const [count, setCount] = createSignal<int32>(0);
	const stop = runTerminal(<Text>{"count " + count().toString()}</Text>, {
		width: 20,
		write: (chunk: string): void => { screens.push(chunk); },
		clock: wallOf(manual),
	});
	assert screens.length === 1, "the first paint is one write";
	manual.advance(FRAME_MS * 4);
	assert screens.length === 1, "no change, no write";

	setCount(7);
	flush();
	assert manual.wake !== null || manual.fire !== null, "a changed screen asks for a frame";
	manual.advance(FRAME_MS);
	assert screens.length === 2 && screens[1].indexOf("count 7") >= 0, "the change reaches the screen on the next frame";
	assert manual.wake === null && manual.fire === null, "the host sleeps again";
	stop();
	setFrameDriver(null);
}

test "a terminal app presents at most one screen per frame interval" {
	const manual = new ManualFrames();
	const screens: string[] = [];
	const stop = runTerminal(<Meter />, {
		width: 20,
		write: (chunk: string): void => { screens.push(chunk); },
		clock: wallOf(manual),
	});
	for (let i = 0; i < 50; i += 1) { manual.advance(4); }
	assert screens.length <= 14, "200 ms of 4 ms ticks fit one screen per 16 ms, got " + screens.length.toString();
	assert screens.length >= 6, "the cap does not starve the animation, got " + screens.length.toString();
	stop();
	setFrameDriver(null);
}
