// A hundred views that move at once, on whichever host the build picked: what the main thread spends when each is given a
// track that runs without the program, and when the program moves each at every frame.
//   macOS: msc build bench/hosts/moves.ms --release [-d:neonSwiftUI] --output=out/moves && out/moves
//   iOS:   an entry like any other; the lines go to the app's console
import { exit } from "std/process";
import { NeonNode } from "../../src/render/node";
import { View, Text, ViewHandle } from "../../src/components/primitives";
import { createSignal } from "../../src/core/signal";
import { requestFrame } from "../../src/animation/frame";
import { MotionSignals, neonClock, useMotion } from "../../src/motion/neon";
import { linearKeyframe } from "pulse/src/document";
import { MotionPlayer, motionOptions } from "pulse/src/player";
import { motionMainMs } from "../../examples/layerMotion/harness.h";

when (neonSwiftUI) {
	@compile("../../examples/layerMotion/harness.m", "-fobjc-arc -DNEON_SWIFTUI");
} else when (macos || ios) {
	@compile("../../examples/layerMotion/harness.m", "-fobjc-arc");
}

const COUNT: int32 = 100;
const PART_MS: number = 3000;
const players: MotionPlayer[] = [];
const [shift, setShift] = createSignal<number>(0);
let frames: number = 0;
let writing = false;

function measure(name: string, then: () => void): void {
	frames = 0;
	const spent = motionMainMs();
	const from = performance.now();
	setTimeout((): void => {
		const wall = performance.now() - from;
		const main = motionMainMs() - spent;
		console.log(`${name}: main thread ${(main / wall * 100).toFixed(2)}%${frames > 0 ? `, ${(main / frames).toFixed(3)} ms a frame, ${(frames / wall * 1000).toFixed(0)} frames/s` : ""}`);
		then();
	}, PART_MS);
}

function Box(props: { index: int32 }): NeonNode {
	const signals = new MotionSignals();
	signals.number("box", "opacity", 1);
	signals.number("box", "translateX", 0);
	const ref = signals.ref("box");
	const kind = linearKeyframe("a", 0, 0).value.kind;
	const player = useMotion({
		version: 1,
		root: "main",
		clips: [{
			id: "main",
			duration: 1000,
			tracks: [
				{ slot: "box", property: "opacity", kind, keyframes: [linearKeyframe("a", 0, 1), linearKeyframe("b", 1000, 0.3)] },
				{ slot: "box", property: "translateX", kind, keyframes: [linearKeyframe("a", 0, 0), linearKeyframe("b", 1000, 30)] },
			],
			placements: [],
			labels: [],
		}],
	}, signals.bindings, { ...motionOptions(neonClock()), repeat: -1, yoyo: true, paused: true });
	players.push(player);
	const i = props.index;
	return <View style={{ position: "absolute", left: 10 + (i % 10) * 36, top: 80 + Math.floor(i / 10) * 36, transform: `translateX(${shift()}px)` }}>
		<View ref={(h: ViewHandle): void => { ref(h); }} style={[{ width: 30, height: 30, borderRadius: 6, backgroundColor: "#2e86de" }, signals.style("box")]}>
			<Text style={{ fontSize: 10, color: "#ffffff" }}>{`${i}`}</Text>
		</View>
	</View>;
}

function write(time: number): void {
	if (!writing) { return; }
	frames += 1;
	setShift(frames % 30);
	requestFrame(write);
}

function begin(): void {
	measure("idle", (): void => {
		const spent = motionMainMs();
		for (const player of players) { player.play(); }
		setTimeout((): void => {
			console.log(`100 tracks given: main thread ${(motionMainMs() - spent).toFixed(1)} ms in all`);
			measure("100 tracks", (): void => {
				for (const player of players) { player.pause(); }
				writing = true;
				requestFrame(write);
				setTimeout((): void => {
					measure("100 written", (): void => {
						writing = false;
						console.log("end");
						exit(0);
					});
				}, 500);
			});
		}, 1000);
	});
}

function Moves(): NeonNode {
	const boxes: int32[] = [];
	for (let i: int32 = 0; i < COUNT; i += 1) { boxes.push(i); }
	setTimeout(begin, 2000);
	return <View style={{ flex: 1, backgroundColor: "#101820" }}>
		{boxes.map((i: int32): NeonNode => <Box index={i} />)}
	</View>;
}

when (macos) {
	import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";

	exit(runNativeWindow(nativeWindowOptions("Neon moves", 400, 480), Moves, null));
} else {
	import { runApp } from "../../src/platform/native/host";

	runApp(Moves);
}
