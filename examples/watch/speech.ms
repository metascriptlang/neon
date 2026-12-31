// What a screen reader is told on the SwiftUI host: names, roles, states, values, actions, groups, and what it must not hear.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { NeonEvent } from "../../src/render/event";
import { Style } from "../../src/render/style";
import { useSafeAreaInsets } from "../../src/render/environment";
import { Pressable, ScrollView, Text, TextInput, View } from "../../src/components/primitives";
import { Switch } from "../../src/components/switch";
import { Svg, Circle } from "../../src/components/svg/elements";
import { ActivityIndicator } from "../../src/components/activityIndicator";
import { runApp } from "../../src/platform/native/host";

const row: Style = { minHeight: 26, marginBottom: 6, backgroundColor: "#313244" };
const words: Style = { fontSize: 15, color: "#ffffff" };

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const [last, setLast] = createSignal("nothing yet");
	const [on, setOn] = createSignal(false);
	const did = (what: string): (e: NeonEvent) => void => (e: NeonEvent): void => { setLast(what); console.error(what); };
	const acted = (e: NeonEvent): void => { setLast(`action ${e.value}`); console.error(`action ${e.value}`); };
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000", paddingTop: insets().top, paddingLeft: 8, paddingRight: 8 }}>
			<ScrollView style={{ flex: 1 }}>
				<Text style={words} accessibilityRole="header">Heading</Text>
				<Text style={words}>{last()}</Text>
				<Pressable style={row} onPress={did("press Buy")}>
					<Text style={words}>Buy</Text>
					<Text style={words}>one more</Text>
				</Pressable>
				<Pressable style={row} accessibilityLabel="Basket" accessibilityHint="Opens it" accessibilityRole="button" accessibilityState={{ selected: true }} onPress={did("press Basket")}>
					<Text style={words}>[=]</Text>
				</Pressable>
				<Pressable style={row} accessibilityLabel="Locked" accessibilityRole="button" accessibilityState={{ disabled: true }} onPress={did("press Locked")} />
				<Pressable style={row} accessible={false} onPress={did("press Apart")}>
					<Text style={words}>Apart</Text>
					<Text style={words}>and alone</Text>
				</Pressable>
				<Pressable style={row} accessibilityLabel="Menu" accessibilityRole="button" accessibilityActions={[{ name: "archive", label: "Archive" }, { name: "activate" }]} onAccessibilityAction={acted} onPress={did("press Menu")} />
				<View style={row} accessible={true} accessibilityLabel="Volume" accessibilityRole="adjustable" accessibilityValue={{ min: 0, max: 10, now: 4 }}
					accessibilityActions={[{ name: "increment" }, { name: "decrement" }]} onAccessibilityAction={acted} />
				<View style={row} accessible={true} accessibilityLabel="Tree" role="checkbox" accessibilityState={{ expanded: true }} accessibilityValue={{ text: "of three" }} />
				<View style={row} accessibilityLabel="Card">
					<Text style={words}>in the card</Text>
				</View>
				<View style={row} accessibilityRole="tablist" accessibilityLabel="Tabs">
					<Pressable accessibilityRole="tab" onPress={did("press tab")}><Text style={words}>First tab</Text></Pressable>
				</View>
				<View style={row} accessibilityElementsHidden={true}><Text style={words}>Secret</Text></View>
				<Text style={words} accessible={false}>Unheard</Text>
				<Text style={words} accessibilityLabel="Greeting">Hi</Text>
				<TextInput style={row} accessibilityLabel="Name" value="Ada" />
				<TextInput style={row} placeholder="Your town" />
				<Switch accessibilityLabel="Wi-Fi" value={on()} onValueChange={(v: boolean): void => { setOn(v); }} />
				<ActivityIndicator accessibilityLabel="Loading" />
				<Svg width={24} height={24} accessibilityLabel="Moon"><Circle cx={12} cy={12} r={10} fill="#89b4fa" /></Svg>
				<Svg width={24} height={24}><Circle cx={12} cy={12} r={10} fill="#f38ba8" /></Svg>
			</ScrollView>
		</View>
	);
}

runApp(App);
