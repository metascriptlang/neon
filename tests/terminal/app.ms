import { argv, exit } from "std/process";
import { NeonNode } from "../../src/render/node";
import { Host, HostNode } from "../../src/render/hostTypes";
import { View, Text } from "../../src/components/primitives";
import { frameNow, requestFrame } from "../../src/animation/frame";
import { useAnimatedValue } from "../../src/motion/neon";
import { TerminalRun, runTerminal } from "../../src/platform/terminal/run";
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

function main(): void {
	const mode = argv.length > 1 ? argv[1] : "hold";
	let run: TerminalRun | null = null;
	const stop = (): void => {
		if (run !== null) { (run as TerminalRun).stop(); }
	};
	const app: NeonNode = (h: Host, parent: HostNode, before: HostNode | null): void => {
		meter(mode, stop)(h, parent, before);
	};
	run = runTerminal(app);
}
main();
