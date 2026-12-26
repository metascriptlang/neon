import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { View, TextInput, Pressable } from "../../src/components/primitives";
import { createVoidHostWith, VoidHost } from "../../src/platform/void/host";
import { NeonEvent, preventDefault } from "../../src/render/event";
import { AreaPointerKind } from "../../src/render/voidAreaHandle";
import { Void } from "../../src/components/primitives";
import { deliverPointer } from "../../src/platform/void/windowHost";
import { openLockable } from "./lockWindow";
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

test "a press that prevents its default leaves the keys with the field, and the Views around it still hear it" {
	const log: string[] = [];
	const vh = createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), loadedFont());
	render(element(
		<View style={{ width: 300, height: 100 }} onPointerDown={(e: NeonEvent): void => { log.push(`pane ${e.defaultPrevented}`); }}>
			<TextInput style={{ width: 200, height: 24 }} onBlur={(): void => { log.push("field blur"); }} />
			<View style={{ width: 300, height: 20 }} onPointerDown={(e: NeonEvent): void => { e.preventDefault(); }}>
				<Pressable style={{ width: 50, height: 20 }} onPress={(): void => { log.push("press"); }} />
			</View>
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	press(vh, 10.0, 10.0);
	const field = vh.focused();
	assert field !== null;
	log.length = 0;
	press(vh, 10.0, 34.0);
	assert log.join("|") === "pane true|press" && vh.focused() === field, log.join("|");
	press(vh, 10.0, 80.0);
	assert log.join("|") === "pane true|press|pane false|field blur" && vh.focused() !== field, log.join("|");
}

test "a capture handler can prevent it too, for that press alone" {
	let prevents = true;
	const area = openLockable(element(<Void>
		<TextInput autoFocus={true} style={{ width: 200, height: 24 }} />
		<View style={{ width: 300, height: 60 }} onPointerDownCapture={(e: NeonEvent): void => { if (prevents) { e.preventDefault(); } }}>
			<View style={{ width: 300, height: 60 }} />
		</View>
	</Void>), null);
	const down = (): void => {
		for (const pressed of [true, false]) {
			deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: 20.0, pixelY: 50.0, button: 1 as int32, pressed, dx: 0.0, dy: 0.0 });
		}
	};
	const field = area.vh.focused();
	assert field !== null;
	down();
	assert area.vh.focused() === field;
	prevents = false;
	down();
	assert area.vh.focused() === null;
}
