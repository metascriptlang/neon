import { argv, exit } from "std/process";
import { createSignal } from "../../src/core/signal";
import { NeonEvent } from "../../src/render/event";
import { NeonNode } from "../../src/render/node";
import { Host, HostNode } from "../../src/render/hostTypes";
import { View, Text, TextInput, Pressable } from "../../src/components/primitives";
import { frameNow, requestFrame } from "../../src/animation/frame";
import { useAnimatedValue } from "../../src/motion/neon";
import { TerminalRun, runTerminal } from "../../src/platform/terminal/run";
import { TerminalSize, TerminalSurface, ttySurface } from "../../src/platform/terminal/tty";
import { timing } from "pulse/src/value";
import { Easing } from "pulse/src/easing";

const ANIMATION_MS = 480;
const EXIT_AFTER_ANIMATION = 3;

function rule(): NeonNode {
	return (h: Host, parent: HostNode, before: HostNode | null): void => {
		h.insertBefore(parent, h.createElement("hr"), before);
	};
}

function meter(mode: string, stop: () => void): NeonNode {
	const [read, value] = useAnimatedValue(0);
	value.animate(timing(100, { duration: ANIMATION_MS, easing: Easing.linear }), (finished: boolean): void => {
		if (mode === "stop") { stop(); }
		if (mode === "exit") { exit(EXIT_AFTER_ANIMATION); }
		if (mode === "crash") {
			requestFrame((time: number): void => { throw new Error("the app failed after its animation"); });
		}
	});
	return <View>
		<Text>{"meter " + Math.round(read()).toString() + " @" + Math.round(frameNow()).toString()}</Text>
		{rule()}
	</View>;
}

function typing(): NeonNode {
	const [text, setText] = createSignal<string>("");
	const [count, setCount] = createSignal<int32>(0);
	const [last, setLast] = createSignal<string>("-");
	return <View>
		<TextInput
			value={text}
			placeholder="type here"
			onChangeText={(t: string): void => { setText(t); }}
			onKeyDown={(e: NeonEvent): void => { setLast(e.key); }}
		/>
		<Pressable onPress={(e: NeonEvent): void => { setCount(count() + 1); }}><Text>{"press count " + count().toString()}</Text></Pressable>
		<Text>{"typed [" + text() + "]"}</Text>
		<Text>{"last key " + last()}</Text>
	</View>;
}

function main(): void {
	const mode = argv.length > 1 ? argv[1] : "hold";
	let run: TerminalRun | null = null;
	const stop = (): void => {
		if (run !== null) { (run as TerminalRun).stop(); }
	};
	const app: NeonNode = mode === "input" ? typing() : (h: Host, parent: HostNode, before: HostNode | null): void => {
		meter(mode, stop)(h, parent, before);
	};
	const real = ttySurface();
	let presentStarted: number = 0;
	const stamped: TerminalSurface = {
		size: (): TerminalSize => {
			presentStarted = performance.now();
			return real.size();
		},
		write: (chunk: string): void => {
			real.write(chunk);
			if (chunk.indexOf("\x1b[?2026h") >= 0) { real.write("\x1b]2;present " + presentStarted.toString() + "\x07"); }
		},
		attach: real.attach,
		readInput: real.readInput,
		interrupt: real.interrupt,
		crash: real.crash,
	};
	run = runTerminal(app, { surface: stamped });
}
main();
