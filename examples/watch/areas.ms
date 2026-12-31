// <Void> beside the host's own views: two areas in a list, one of them in a clock that asks for each frame, one in a Modal.
import { Accessor, createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { NeonNode } from "../../src/render/node";
import { NeonEvent } from "../../src/render/event";
import { useSafeAreaInsets } from "../../src/render/environment";
import { useFrame } from "../../src/render/voidClock";
import { Modal } from "../../src/components/modal";
import { Pressable, ScrollView, Text, View, Void } from "../../src/components/primitives";
import "../../src/platform/native/voidArea";

function Button(props: { title: Accessor<string>, onPress: () => void }): NeonNode {
	return element(
		<Pressable accessibilityLabel={props.title()} style={{ padding: 8, borderRadius: 8, backgroundColor: "#2b59ff" }} onPress={props.onPress}>
			<Text style={{ color: "#ffffff", fontSize: 14 }}>{props.title()}</Text>
		</Pressable>
	);
}

function Pad(props: { name: string, color: string, heard: (what: string) => void }): NeonNode {
	const [x, setX] = createSignal(20.0);
	const [y, setY] = createSignal(20.0);
	const [size, setSize] = createSignal("");
	const move = (e: NeonEvent): void => {
		setX(e.x);
		setY(e.y);
	};
	return element(
		<View style={{ flex: 1, backgroundColor: props.color }} onLayout={(e: NeonEvent): void => { setSize(`${e.width}x${e.height}`); }}
			onTouchStart={move} onTouchMove={move} onTouchEnd={(e: NeonEvent): void => { props.heard(`${props.name} ${Math.round(e.x)},${Math.round(e.y)}`); }}>
			<Text style={{ color: "#ffffff", fontSize: 14 }}>{`${props.name} ${size()}`}</Text>
			<View style={{ position: "absolute", left: x() - 15, top: y() - 15, width: 30, height: 30, borderRadius: 15, backgroundColor: "#ffffff" }} />
		</View>
	);
}

function Clock(): NeonNode {
	const [frames, setFrames] = createSignal(0);
	useFrame((dt: number): void => { setFrames(frames() + 1); });
	return element(
		<View style={{ flex: 1, backgroundColor: "#5b2b8a" }}>
			<View style={{ width: 20 + frames() % 200, height: 20, backgroundColor: "#ffd166" }} />
		</View>
	);
}

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const [heard, setHeard] = createSignal("nothing");
	const hear = (what: string): void => { setHeard(what); };
	const [open, setOpen] = createSignal(false);
	const [clock, setClock] = createSignal(false);
	return element(
		<View style={{ flex: 1, backgroundColor: "#101218", paddingTop: insets().top }}>
			<Text style={{ color: "#ffffff", fontSize: 16, padding: 8 }}>{`heard ${heard()}`}</Text>
			<View style={{ flexDirection: "row", gap: 8, paddingLeft: 8 }}>
				<Button title="Modal" onPress={(): void => { setOpen(true); }} />
				<Button title={clock() ? "Stop" : "Clock"} onPress={(): void => { setClock(!clock()); }} />
			</View>
			<ScrollView style={{ flex: 1 }}>
				<View style={{ height: 200, margin: 12, borderRadius: 24, overflow: "hidden" }}>
					<Void style={{ flex: 1 }}><Pad name="first" color="#0a7d4f" heard={hear} /></Void>
				</View>
				<Show when={clock()}>
					<View style={{ height: 60, margin: 12 }}><Void style={{ flex: 1 }}><Clock /></Void></View>
				</Show>
				{[0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((row: int32): NeonNode => element(
					<View style={{ height: 90, margin: 6, borderRadius: 12, backgroundColor: "#262b36" }}><Text style={{ color: "#ffffff" }}>{`row ${row}`}</Text></View>
				))}
				<View style={{ height: 200, margin: 12 }}>
					<Void style={{ flex: 1 }}><Pad name="last" color="#9a3412" heard={hear} /></Void>
				</View>
			</ScrollView>
			<Modal visible={open()} animationType="slide" onRequestClose={(): void => { setOpen(false); }}>
				<View style={{ flex: 1, padding: 60, gap: 12 }}>
					<View style={{ height: 260 }}><Void style={{ flex: 1 }}><Pad name="modal" color="#1d4ed8" heard={hear} /></Void></View>
					<Button title="Close" onPress={(): void => { setOpen(false); }} />
				</View>
			</Modal>
		</View>
	);
}

when (macos) {
	import { nativeWindowOptions, runNativeWindow } from "../../src/platform/macos/ion";
	runNativeWindow(nativeWindowOptions("Void areas in a Neon app", 420, 760), App, null);
} else {
	import { runApp } from "../../src/platform/native/host";
	runApp(App);
}
