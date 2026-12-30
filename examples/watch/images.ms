// Pictures on the SwiftUI host: from the network, from the program itself and one that is missing, in each resize mode.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { Style } from "../../src/render/style";
import { NeonEvent } from "../../src/render/event";
import { useSafeAreaInsets } from "../../src/render/environment";
import { Image } from "../../src/components/image";
import { ScrollView, Text, View } from "../../src/components/primitives";
import { runApp } from "../../src/platform/native/host";
import "../../src/platform/swiftui/library";

const PHOTO = "https://www.gstatic.com/webp/gallery/1.jpg";
const MISSING = "https://www.gstatic.com/webp/gallery/missing.jpg";
const TILE = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAKElEQVR42mPUzL7NgA2cUjiLVZyJgUQwqoEYwIIrvM0eGI+GEv00AAAfUQZIeFolrgAAAABJRU5ErkJggg==";
const frame: Style = { width: 84, height: 60, margin: 3, borderRadius: 10, backgroundColor: "#212633" };

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const [heard, setHeard] = createSignal("");
	const loaded = (name: string): ((e: NeonEvent) => void) => (e: NeonEvent): void => {
		console.error(`${name} ${String(e.width)}x${String(e.height)}`);
		setHeard(`${name} ${String(e.width)}x${String(e.height)}`);
	};
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000", paddingTop: insets().top, paddingLeft: 8, paddingRight: 8 }}>
			<ScrollView style={{ flex: 1 }}>
				<View style={{ flexDirection: "row", flexWrap: "wrap" }}>
					<Image style={frame} source={{ uri: PHOTO }} onLoad={loaded("cover")} />
					<Image style={frame} source={{ uri: PHOTO }} resizeMode="contain" onLoad={loaded("contain")} />
					<Image style={frame} source={{ uri: PHOTO }} resizeMode="stretch" />
					<Image style={frame} source={{ uri: TILE }} resizeMode="repeat" onLoad={loaded("tile")} />
					<Image style={frame} source={{ uri: TILE }} resizeMode="center" />
					<Image style={frame} source={{ uri: PHOTO }} blurRadius={6} />
					<Image style={frame} source={{ uri: MISSING }} onError={(e: NeonEvent): void => { console.error(`missing: ${e.value}`); }} />
				</View>
				<Text style={{ fontSize: 13, color: "#a8b2c7" }}>{heard()}</Text>
			</ScrollView>
		</View>
	);
}

runApp(App);
