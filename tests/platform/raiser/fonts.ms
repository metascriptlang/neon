import { NeonNode } from "../../../src/render/hostTypes";
import { element } from "../../../src/macros/ui/element";
import { View, Text } from "../../../src/components/primitives";
import { FontFaces } from "../../../src/render/fontFaces";
import { mountGuest } from "../../../src/platform/raiser/guest";

export { raiserDispatch, raiserDispose, raiserFrame } from "../../../src/platform/raiser/guest";

const FONT = "tests/ios/voidArea/assets/font.ttf";

export function declared(root: int32): void {
	mountGuest(root, (): NeonNode => element(<FontFaces faces={[{ family: "Card", src: FONT, weight: "600" }]}>
		<View><Text style={{ fontFamily: "Card", fontWeight: "600" }}>card</Text></View>
	</FontFaces>));
}

export function undeclared(root: int32): void {
	mountGuest(root, (): NeonNode => element(<View><Text style={{ fontFamily: "Nowhere Grotesk" }}>lost</Text></View>));
}

export function unreadable(root: int32): void {
	mountGuest(root, (): NeonNode => element(<FontFaces faces={[{ family: "Gone", src: "missing/gone.ttf" }]}><View /></FontFaces>));
}
