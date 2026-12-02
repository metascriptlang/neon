// Hidden app: a frame loop that never stops, and a 1 s timer that logs how many frames ran in that second.
// Send the app to the background and back; the lines logged meanwhile show whether the OS kept delivering frames.
import { createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { View, Text } from "../../src/components/primitives";
import { requestFrame } from "../../src/animation/frame";

export function FramesHidden(): NeonNode {
	const [count, setCount] = createSignal<number>(0);
	const start = performance.now();
	let frames: number = 0;
	const tick = (time: number): void => {
		frames += 1;
		setCount(frames);
		requestFrame(tick);
	};
	requestFrame(tick);
	let last: number = 0;
	setInterval((): void => {
		const t = Math.round((performance.now() - start) / 100) / 10;
		console.log("hidden t " + t.toString() + " s frames " + (frames - last).toString());
		last = frames;
	}, 1000);
	return <View style={{ flex: 1, backgroundColor: "#1e1e2e", justifyContent: "center", padding: 24 }}>
		<Text style={{ color: "#cdd6f4", fontSize: 16 }}>{"frames " + count().toString()}</Text>
	</View>;
}
