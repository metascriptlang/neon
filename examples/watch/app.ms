// A counter over a list, sized for a watch. Drawn by Void through SceneKit inside the SwiftUI shell of
// void/src/platform/watchos; void/scripts/watch-sim.sh builds and runs it on the simulator.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { useSafeAreaInsets } from "../../src/render/environment";
import { Pressable, ScrollView, Text, View, Void } from "../../src/components/primitives";
import { canvasOptions, runCanvas } from "../../src/platform/sokol/canvas";

function Card(props: { index: number }): NeonNode {
	const [marked, setMarked] = createSignal(false);
	return element(
		<Pressable
			style={{
				flexDirection: "row", alignItems: "center", gap: 10, height: 54, marginBottom: 6,
				paddingLeft: 12, borderRadius: 14,
				backgroundColor: marked() ? "#296bdb" : "#212633",
			}}
			onPress={(): void => { setMarked(!marked()); }}
		>
			<View style={{ width: 30, height: 30, borderRadius: 15, backgroundColor: "#f38ba8" }} />
			<View>
				<Text style={{ fontSize: 16, color: "#ffffff" }}>Message {String(props.index + 1)}</Text>
				<Text style={{ fontSize: 12, color: "#a8b2c7" }}>{marked() ? "Marked" : "Drawn by Neon"}</Text>
			</View>
		</Pressable>
	);
}

function App(): NeonNode {
	const [count, setCount] = createSignal(0);
	const insets = useSafeAreaInsets();
	return element(
		<Void style={{ backgroundColor: "#000000", paddingLeft: 6, paddingRight: 6 }}>
			<View style={{ flexDirection: "row", alignItems: "center", height: insets().top, paddingLeft: 6 }}>
				<Pressable
					style={{ paddingLeft: 10, paddingRight: 10, height: 26, borderRadius: 13, justifyContent: "center", backgroundColor: "#fab387" }}
					onPress={(): void => { setCount(count() + 1); }}
				>
					<Text style={{ fontSize: 15, color: "#11111b" }}>Taps {String(count())}</Text>
				</Pressable>
			</View>
			<ScrollView style={{ flexGrow: 1, flexShrink: 1 }}>
				<Card index={0} />
				<Card index={1} />
				<Card index={2} />
				<Card index={3} />
				<Card index={4} />
				<Card index={5} />
				<Card index={6} />
				<Card index={7} />
				<Card index={8} />
				<Card index={9} />
				<View style={{ height: insets().bottom }} />
			</ScrollView>
		</Void>
	);
}

runCanvas(canvasOptions(208, 248), App);
