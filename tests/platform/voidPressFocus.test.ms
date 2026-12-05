import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { View, TextInput, Pressable } from "../../src/components/primitives";
import { createVoidHostWith, VoidHost } from "../../src/platform/void/host";
import { Scene2D } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { rgba } from "../../../void/src/void2d/types";
import { FontId, addFont } from "../../../void/src/void2d/font";

function loadedFont(): FontId {
	const r = addFont("../void/assets/font.ttf");
	if (!r.ok) { throw new Error("the test font did not load from ../void/assets/font.ttf"); }
	return r.value;
}

function press(vh: VoidHost, x: float32, y: float32): void {
	vh.pointerDown(x, y, 1);
	vh.pointerUp(x, y, 1);
}

test "a press on a cover that takes no focus is not looked through: the field under it stays unfocused" {
	const log: string[] = [];
	const vh = createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), loadedFont());
	render(element(
		<View style={{ width: 300, height: 100 }}>
			<TextInput style={{ width: 200, height: 24 }}
				onFocus={(): void => { log.push("field focus"); }} />
			<Pressable style={{ position: "absolute", left: 0, top: 0, width: 300, height: 100 }}
				onPress={(): void => { log.push("press"); }} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	press(vh, 10.0, 10.0);
	assert log.join("|") === "press", log.join("|");
	assert vh.focused() === null, "nothing took focus";
}
