// Text on the SwiftUI host: stretches in styles of their own, one that takes a tap, cut lines, and a list that is pulled
// to refresh.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { Style } from "../../src/render/style";
import { useColorScheme, useSafeAreaInsets } from "../../src/render/environment";
import { ScrollView, Text, View } from "../../src/components/primitives";
import { runApp } from "../../src/platform/native/host";
import "../../src/platform/swiftui/library";

const line: Style = { fontSize: 15, color: "#ffffff", marginBottom: 6 };
const LONG = "One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen";

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const scheme = useColorScheme();
	const [taps, setTaps] = createSignal(0);
	const [pulls, setPulls] = createSignal(0);
	const [refreshing, setRefreshing] = createSignal(false);
	const pull = (): void => {
		console.error("pull");
		setPulls(pulls() + 1);
		setRefreshing(true);
		setTimeout((): void => { setRefreshing(false); console.error("settled"); }, 800);
	};
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000", paddingTop: insets().top, paddingLeft: 8, paddingRight: 8 }}>
			<ScrollView style={{ flex: 1 }} refreshing={refreshing()} onRefresh={pull} showsVerticalScrollIndicator={false}>
				<Text style={line}>
					Plain, <Text style={{ fontWeight: "bold" }}>bold</Text>, <Text style={{ fontStyle: "italic", color: "#f38ba8" }}>pink</Text>, <Text style={{ textDecorationLine: "underline" }}>under</Text>, <Text style={{ fontSize: 22 }}>big</Text>
				</Text>
				<Text style={line}>
					Tap <Text style={{ color: "#89b4fa" }} onPress={(): void => { setTaps(taps() + 1); console.error("tap"); }}>here</Text>: {String(taps())}
				</Text>
				<Text style={{ fontSize: 15, color: "#a6e3a1", fontFamily: "monospace", marginBottom: 6 }}>mono 0O1l</Text>
				<Text style={line} numberOfLines={2}>{LONG}</Text>
				<Text style={line} numberOfLines={1} ellipsizeMode="middle">{LONG}</Text>
				<Text style={line}>{scheme()}, pulled {String(pulls())}</Text>
			</ScrollView>
		</View>
	);
}

runApp(App);
