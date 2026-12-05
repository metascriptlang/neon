import { element } from "../../src/macros/ui/element";
import { render, HostNode } from "../../src/render/host";
import { Void, View, Pressable, TextInput } from "../../src/components/primitives";
import { VoidNode } from "../../src/platform/void/host";
import { AreaWindow, WindowArea, windowHost, windowNode, deliverResize, deliverPointer, drainInput } from "../../src/platform/void/windowHost";
import { AreaPointerKind } from "../../src/render/voidAreaHandle";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { DevScope, CaptureKind, openDevScope, scopeCaptureInput } from "../../src/devtools/scope";

function loadedFont(): FontId {
	const r = addFont("../void/assets/font.ttf");
	if (!r.ok) { throw new Error("the test font did not load from ../void/assets/font.ttf"); }
	return r.value;
}

function testWindow(areas: WindowArea[]): AreaWindow {
	return {
		name: "scope capture window",
		font: loadedFont(),
		pixelWidth: (): int32 => 640 as int32,
		pixelHeight: (): int32 => 360 as int32,
		requestFrame: (): void => {},
		dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		opened: (area: WindowArea): void => { areas.push(area); },
		released: (area: WindowArea): void => {},
	};
}

function mounted(log: string[]): [WindowArea, DevScope] {
	const areas: WindowArea[] = [];
	render(element(
		<Void>
			<View style={{ width: 300, height: 200 }}>
				<TextInput style={{ width: 200, height: 24 }}
					onFocus={(): void => { log.push("field focus"); }} onBlur={(): void => { log.push("field blur"); }} />
				<Pressable style={{ position: "absolute", left: 0, top: 100, width: 100, height: 50 }}
					onPress={(): void => { log.push("app press"); }} onHoverIn={(): void => { log.push("app hover"); }} />
			</View>
			<Pressable style={{ position: "absolute", left: 250, top: 0, width: 50, height: 50 }}
				onPress={(): void => { log.push("chrome press"); }} />
		</Void>
	), windowHost(testWindow(areas)), windowNode("window"));
	const area = areas[0];
	deliverResize(area, 640 as int32, 360 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const app = area.vh.tree.childrenOf(area.vh.root as VoidNode)[0];
	const opened = openDevScope(area.vh.host, app as unknown as HostNode);
	if (!opened.ok) { throw new Error("the app scope did not open"); }
	return [area, opened.value];
}

function button(area: WindowArea, x: float64, y: float64, pressed: boolean): void {
	deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: x, pixelY: y, button: 1 as int32, pressed, dx: 0.0, dy: 0.0 });
}

function tap(area: WindowArea, x: float64, y: float64): void {
	button(area, x, y, true);
	button(area, x, y, false);
}

test "a capture over the scope takes a press before the tree: no press, blur or hover, and the editor's control above the scope still presses" {
	const log: string[] = [];
	const [area, scope] = mounted(log);
	tap(area, 10.0, 10.0);
	assert log.join("|") === "field focus", log.join("|");
	log.length = 0;
	const seen: string[] = [];
	const remove = scopeCaptureInput(scope, (kind: CaptureKind, x: float32, y: float32): void => { seen.push(`${kind as int32}@${x},${y}`); });
	deliverPointer(area, { kind: AreaPointerKind.Motion, pixelX: 20.0, pixelY: 120.0, button: 0 as int32, pressed: false, dx: 0.0, dy: 0.0 });
	drainInput(area);
	tap(area, 20.0, 120.0);
	assert log.length === 0, "the app heard nothing: " + log.join("|");
	assert seen.join(" ") === `${CaptureKind.Move as int32}@20,120 ${CaptureKind.Down as int32}@20,120 ${CaptureKind.Up as int32}@20,120`, seen.join(" ");
	tap(area, 260.0, 10.0);
	assert log.indexOf("chrome press") >= 0, "the control drawn above the scope keeps its press, which the tree handles as any press: " + log.join("|");
	assert seen.length === 3, "and the capture did not see it: " + seen.join(" ");
	remove();
	log.length = 0;
	tap(area, 20.0, 120.0);
	assert log.indexOf("app press") >= 0, "after removal the press reaches the app: " + log.join("|");
}

test "a press the capture took ends under it after removal, and a press the tree took ends in the tree" {
	const log: string[] = [];
	const [area, scope] = mounted(log);
	const seen: string[] = [];
	const remove = scopeCaptureInput(scope, (kind: CaptureKind, x: float32, y: float32): void => { seen.push(`${kind as int32}`); });
	button(area, 20.0, 120.0, true);
	remove();
	button(area, 20.0, 120.0, false);
	assert log.length === 0 && seen.length === 1, `the up is swallowed: ${log.join("|")} / ${seen.join(" ")}`;
	button(area, 20.0, 120.0, true);
	const again = scopeCaptureInput(scope, (kind: CaptureKind, x: float32, y: float32): void => { seen.push(`${kind as int32}`); });
	button(area, 20.0, 120.0, false);
	assert log.indexOf("app press") >= 0 && seen.length === 1, `the tree's press ends in the tree: ${log.join("|")} / ${seen.join(" ")}`;
	again();
}
