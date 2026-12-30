// Controls on the SwiftUI host: a switch the program follows, one it refuses, one that is off for good, and spinners.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { Style } from "../../src/render/style";
import { useSafeAreaInsets } from "../../src/render/environment";
import { ScrollView, Text, View } from "../../src/components/primitives";
import { Switch } from "../../src/components/switch";
import { ActivityIndicator } from "../../src/components/activityIndicator";
import { runApp } from "../../src/platform/native/host";
import "../../src/platform/swiftui/library";

const row: Style = { flexDirection: "row", alignItems: "center", justifyContent: "space-between", height: 44 };
const name: Style = { fontSize: 15, color: "#ffffff" };

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const [on, setOn] = createSignal(false);
	const [asked, setAsked] = createSignal(0);
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000", paddingTop: insets().top, paddingLeft: 10, paddingRight: 10 }}>
			<ScrollView style={{ flex: 1 }}>
				<View style={row}>
					<Text style={name}>{on() ? "On" : "Off"}</Text>
					<Switch accessibilityLabel="follows" value={on()} trackColorOn="#f38ba8" onValueChange={(v: boolean): void => { console.error(`follows ${String(v)}`); setOn(v); }} />
				</View>
				<View style={row}>
					<Text style={name}>Refused {String(asked())}</Text>
					<Switch accessibilityLabel="refused" value={false} onValueChange={(v: boolean): void => { console.error(`refused ${String(v)}`); setAsked(asked() + 1); }} />
				</View>
				<View style={row}>
					<Text style={name}>Disabled</Text>
					<Switch accessibilityLabel="disabled" value={true} disabled />
				</View>
				<View style={row}>
					<Text style={name}>Busy while off</Text>
					<ActivityIndicator animating={!on()} color="#89b4fa" />
				</View>
			</ScrollView>
		</View>
	);
}

runApp(App);
