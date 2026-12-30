// What the SwiftUI host reaches of the system: a count kept between launches, and the network as it changes.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { useSafeAreaInsets } from "../../src/render/environment";
import { Text, View } from "../../src/components/primitives";
import { AsyncStorage } from "../../src/api/asyncStorage";
import { useNetInfo } from "../../src/api/netInfo";
import { runApp } from "../../src/platform/native/host";
import "../../src/platform/swiftui/library";

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const net = useNetInfo();
	const [launches, setLaunches] = createSignal<number>(0);
	const count = async (): Promise<void> => {
		const kept = await AsyncStorage.getItem("launches");
		const now = kept === null ? 1 : parseInt(kept as string) + 1;
		await AsyncStorage.setItem("launches", String(now));
		console.error(`launch ${String(now)}`);
		setLaunches(now);
	};
	count();
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000", paddingTop: insets().top, paddingLeft: 10 }}>
			<Text style={{ fontSize: 16, color: "#ffffff" }}>Launch {String(launches())}</Text>
			<Text style={{ fontSize: 16, color: "#a6e3a1" }}>Network: {net().type}</Text>
		</View>
	);
}

runApp(App);
