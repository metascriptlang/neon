// What the SwiftUI host tells an app of itself, and an alert it asks for.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { useSafeAreaInsets } from "../../src/render/environment";
import { Pressable, Text, View } from "../../src/components/primitives";
import { Alert } from "../../src/api/alert";
import { AppState } from "../../src/api/appState";
import { PixelRatio } from "../../src/api/pixelRatio";
import { Platform } from "../../src/api/platform";
import { runApp } from "../../src/platform/native/host";
import "../../src/platform/swiftui/library";

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const [answer, setAnswer] = createSignal("not asked");
	AppState.addEventListener("change", (next): void => { console.error(`state ${next}`); });
	const say = (what: string): void => { console.error(what); setAnswer(what); };
	const ask = (): void => {
		Alert.alert("Delete message?", "It cannot be brought back.", [
			{ text: "Keep", style: "cancel", onPress: (): void => { say("kept"); } },
			{ text: "Delete", style: "destructive", onPress: (): void => { say("deleted"); } },
		]);
	};
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000", paddingTop: insets().top, paddingLeft: 10, paddingRight: 10 }}>
			<Text style={{ fontSize: 15, color: "#ffffff" }}>{Platform.OS} {String(Platform.Version)}, {String(PixelRatio.get())}x</Text>
			<Text style={{ fontSize: 15, color: "#a6e3a1", marginBottom: 6 }}>{answer()}</Text>
			<Pressable accessibilityLabel="ask" onPress={ask} style={{ height: 40, borderRadius: 12, justifyContent: "center", alignItems: "center", backgroundColor: "#f38ba8" }}>
				<Text style={{ fontSize: 15, color: "#11111b" }}>Delete</Text>
			</Pressable>
		</View>
	);
}

runApp(App);
