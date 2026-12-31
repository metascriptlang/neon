// What moves: a Modal's arrival, a layout animation, <Presence>, and a node with a text field, a switch and a scroller
// in it that is moved while they are in use. It plays by itself; MARK lines say when each part begins.
import { createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { View, Text, TextInput, ScrollView, ViewHandle } from "../../src/components/primitives";
import { Switch } from "../../src/components/switch";
import { Modal } from "../../src/components/modal";
import { Presence } from "../../src/motion/presence";
import { LayoutAnimation } from "../../src/motion/layoutAnimation";
import { MotionSignals, useAnimatedValue } from "../../src/motion/neon";
import { MotionPolicy } from "pulse/src/policy";
import { timing } from "pulse/src/value";
import { runApp } from "../../src/platform/native/host";

const [modal, setModal] = createSignal<"fade" | "slide" | "none">("none");
const [wide, setWide] = createSignal(false);
const [dim, setDim] = createSignal<number>(1);
const [there, setThere] = createSignal(false);

function at(ms: number, name: string, act: () => void): void {
	setTimeout((): void => {
		console.log(`MARK ${name} ${performance.now().toFixed(0)}`);
		act();
	}, ms);
}

function Moves(): NeonNode {
	const signals = new MotionSignals();
	signals.number("card", "translateY", 0);
	const ref = signals.ref("card");
	const card = useAnimatedValue(0, new MotionPolicy(), signals.target("card", "translateY"))[1];
	at(2000, "fade", (): void => { setModal("fade"); });
	at(3000, "closed", (): void => { setModal("none"); });
	at(3500, "slide", (): void => { setModal("slide"); });
	at(4500, "closed", (): void => { setModal("none"); });
	at(5000, "fade again", (): void => { setModal("fade"); });
	at(6000, "closed", (): void => { setModal("none"); });
	at(6500, "layout", (): void => {
		LayoutAnimation.configureNext(LayoutAnimation.create(600));
		setWide(true);
	});
	at(7500, "presence in", (): void => { setThere(true); });
	at(8500, "presence out", (): void => { setThere(false); });
	at(9200, "dimmed", (): void => { setDim(0.6); });
	at(9900, "bright", (): void => { setDim(1); });
	at(10300, "card", (): void => { card.animate(timing(60, { duration: 600 })); });
	at(11500, "end", (): void => {});
	return <View style={{ flex: 1, backgroundColor: "#101820" }}>
		<View style={{ position: "absolute", left: 20, top: 70, width: wide() ? 300 : 80, height: 60, backgroundColor: "#2e86de", borderRadius: 12 }}>
			<Text style={{ color: "#ffffff" }}>layout</Text>
		</View>
		<View style={{ position: "absolute", left: 20, top: 140, width: 200, height: 60 }}>
			<Presence when={there()} type="slide-right" duration={600} distance={150}>
				<View style={{ width: 120, height: 50, backgroundColor: "#27ae60" }}><Text style={{ color: "#ffffff" }}>presence</Text></View>
			</Presence>
		</View>
		<View style={{ position: "absolute", left: 0, top: 0, right: 0, bottom: 0, opacity: dim() }}><View ref={(h: ViewHandle): void => { ref(h); }} style={[{ position: "absolute", left: 20, top: 220, width: 330, height: 200, backgroundColor: "#34495e", borderRadius: 16, overflow: "hidden" }, signals.style("card")]}>
			<TextInput autoFocus defaultValue="typed" onFocus={(): void => { console.log("focus"); }} onBlur={(): void => { console.log("blur"); }} style={{ height: 40, margin: 8, color: "#101820", backgroundColor: "#ecf0f1" }} />
			<Switch value={true} />
			<ScrollView style={{ height: 90 }}>
				{[0, 1, 2, 3, 4, 5, 6, 7].map((i: int32): NeonNode => <View style={{ height: 30, backgroundColor: i % 2 === 0 ? "#e67e22" : "#8e44ad" }}><Text style={{ color: "#ffffff" }}>{`row ${i}`}</Text></View>)}
			</ScrollView>
		</View></View>
		<Modal visible={modal() !== "none"} transparent={true} animationType={modal()}>
			<View style={{ position: "absolute", left: 0, top: 0, right: 0, height: 160, backgroundColor: "#c0392b" }}><Text style={{ color: "#ffffff" }}>top of the screen</Text></View>
			<View style={{ position: "absolute", left: 60, top: 300, width: 200, height: 200, backgroundColor: "#f1c40f" }} />
		</Modal>
	</View>;
}

runApp(Moves);
