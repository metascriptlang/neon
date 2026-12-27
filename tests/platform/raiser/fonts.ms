import { NeonNode } from "../../../src/render/hostTypes";
import { element } from "../../../src/macros/ui/element";
import { View, Text, TextInput } from "../../../src/components/primitives";
import { FontFaces } from "../../../src/render/fontFaces";
import { mountGuest } from "../../../src/platform/raiser/guest";
import { useContext } from "../../../src/render/context";
import { assetScope } from "../../../src/render/assetScope";

export { raiserDispatch, raiserDispose, raiserFrame } from "../../../src/platform/raiser/guest";

const FONT = "tests/ios/voidArea/assets/font.ttf";

export function declared(root: int32): void {
	mountGuest(root, (): NeonNode => element(<FontFaces faces={[{ family: "Card", src: FONT, weight: "600" }]}>
		<View><Text style={{ fontFamily: "Card", fontWeight: "600" }}>card</Text></View>
	</FontFaces>));
}

export function declaredFields(root: int32): void {
	mountGuest(root, (): NeonNode => element(<FontFaces faces={[{ family: "Card", src: FONT, weight: "600" }]}>
		<View>
			<Text style={{ fontFamily: "Card", fontWeight: "600" }}>card</Text>
			<TextInput value="one line" style={{ fontFamily: "Card", fontWeight: "600" }} />
			<TextInput value="many lines" multiline={true} style={{ fontFamily: "Card", fontWeight: "600" }} />
		</View>
	</FontFaces>));
}

export function undeclared(root: int32): void {
	mountGuest(root, (): NeonNode => element(<View><Text style={{ fontFamily: "Nowhere Grotesk" }}>lost</Text></View>));
}

export function unreadable(root: int32): void {
	mountGuest(root, (): NeonNode => element(<FontFaces faces={[{ family: "Gone", src: "missing/gone.ttf" }]}><View /></FontFaces>));
}

function OwnRead(): NeonNode {
	const bytes = useContext(assetScope)(FONT);
	return element(<View><Text>{`read ${bytes.length}`}</Text></View>);
}

export function ownRead(root: int32): void {
	mountGuest(root, OwnRead);
}

export function plain(root: int32): void {
	mountGuest(root, (): NeonNode => element(<View>
		<Text>unnamed</Text>
		<Text style={{ fontWeight: "700" }}>bold</Text>
		<TextInput value="typed" />
		{"bare"}
	</View>));
}
