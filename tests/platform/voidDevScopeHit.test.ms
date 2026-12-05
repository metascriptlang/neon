import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { flush } from "../../src/core/runtime";
import { Show } from "../../src/macros/ui/flow";
import { render, HostNode } from "../../src/render/host";
import { Void, View, Pressable } from "../../src/components/primitives";
import { VoidNode } from "../../src/platform/void/host";
import { AreaWindow, WindowArea, windowHost, windowNode, deliverResize } from "../../src/platform/void/windowHost";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { DevScope, DevRef, DevRefusal, DevActRefusal, openDevScope, closeScope, scopeHitAt, scopePress } from "../../src/devtools/scope";

function loadedFont(): FontId {
	const r = addFont("../void/assets/font.ttf");
	if (!r.ok) { throw new Error("the test font did not load from ../void/assets/font.ttf"); }
	return r.value;
}

function testWindow(areas: WindowArea[]): AreaWindow {
	return {
		name: "scope hit window",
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

const [cardShown, setCardShown] = createSignal(true);
let presses = 0;
let catches = 0;

function mounted(): [WindowArea, DevScope, () => void] {
	const areas: WindowArea[] = [];
	const dispose = render(element(
		<Void>
			<View style={{ width: 300, height: 200 }}>
				<Show when={cardShown()}>
					<Pressable style={{ width: 100, height: 50 }} onPress={(): void => { presses += 1; }} />
				</Show>
				<View style={{ position: "absolute", left: 0, top: 100, width: 100, height: 50, pointerEvents: "none" }}>
					<View style={{ width: 100, height: 50 }} />
				</View>
			</View>
			<Pressable style={{ position: "absolute", left: 0, top: 0, width: 300, height: 200 }} onPress={(): void => { catches += 1; }} />
		</Void>
	), windowHost(testWindow(areas)), windowNode("window"));
	const area = areas[0];
	deliverResize(area, 640 as int32, 360 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const app = area.vh.tree.childrenOf(area.vh.root as VoidNode)[0];
	const opened = openDevScope(area.vh.host, app as unknown as HostNode);
	if (!opened.ok) { throw new Error("the app scope did not open"); }
	return [area, opened.value, dispose];
}

function refOf(r: Result<DevRef | null, DevActRefusal>): DevRef | null {
	if (!r.ok) { throw new Error(`refused: ${r.error.detail}`); }
	return r.value;
}

test "a scope hit-tests from its own root: a catch drawn above it is not hit, and nothing is delivered" {
	const [area, scope, dispose] = mounted();
	assert area.vh.hitAt(10.0, 10.0) !== null && (area.vh.hitAt(10.0, 10.0) as VoidNode).tag === "pressable", "the area's own hit is the catch above the app";
	const card = refOf(scopeHitAt(scope, 10.0, 10.0));
	assert card !== null && (card as DevRef).node.tag === "pressable" && (card as DevRef).node !== area.vh.hitAt(10.0, 10.0), "the scope's card, not the catch";
	assert presses === 0 && catches === 0, `nothing pressed: ${presses} ${catches}`;
	const root = refOf(scopeHitAt(scope, 200.0, 20.0));
	assert root !== null && (root as DevRef).node === scope.root, "a point on the scope's own box is the scope root";
	const through = refOf(scopeHitAt(scope, 10.0, 120.0));
	assert through !== null && (through as DevRef).node === scope.root, "children with pointerEvents none pass the point to the root";
	assert refOf(scopeHitAt(scope, 400.0, 300.0)) === null, "outside the scope nothing is hit";
	dispose();
}

test "a ref picked before its node was removed is refused, never confused with the node that replaced it" {
	const [area, scope, dispose] = mounted();
	const before = refOf(scopeHitAt(scope, 10.0, 10.0)) as DevRef;
	setCardShown(false);
	flush();
	setCardShown(true);
	flush();
	const stale = scopeHitAt(scope, 10.0, 10.0);
	assert !stale.ok && stale.error.reason === DevRefusal.NotLaidOut, "a tree changed since its frame is refused, not laid out by the pick";
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const after = refOf(scopeHitAt(scope, 10.0, 10.0)) as DevRef;
	assert after.node !== before.node && before.node.disposed, "the remount made a new node";
	const pressed = scopePress(scope, before);
	assert !pressed.ok && pressed.error.reason === DevRefusal.Removed, "the old ref is refused as removed";
	closeScope(scope);
	const closed = scopeHitAt(scope, 10.0, 10.0);
	assert !closed.ok && closed.error.reason === DevRefusal.ScopeClosed, "a closed scope refuses";
	dispose();
}
