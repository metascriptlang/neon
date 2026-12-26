import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { flush } from "../../src/core/runtime";
import { Show } from "../../src/macros/ui/flow";
import { render, HostNode } from "../../src/render/host";
import { Void, View, Pressable } from "../../src/components/primitives";
import { VoidNode } from "../../src/platform/void/host";
import { AreaWindow, WindowArea, windowHost, windowNode, deliverResize } from "../../src/platform/void/windowHost";
import { FontId, addFont } from "../../../void/src/void2d/font";
import {
	DevScope, DevRef, DevRefusal, DevActRefusal, HeldContact, ScopeNode, ScopePoint, openDevScope, closeScope, scopeHitAt, scopePress, scopeDown, scopeMove, scopeUp, scopeTree,
} from "../../src/devtools/scope";
import { NeonEvent } from "../../src/render/event";
import { NeonNode } from "../../src/render/hostTypes";
import { AreaPointerEvent, AreaPointerKind, VoidAreaHandle } from "../../src/render/voidAreaHandle";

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

const heard: string[] = [];

// A <Void> of its own that listens to its area, as a game's table does.
function Table(props: { name: string }): NeonNode {
	const name = props.name;
	return <Void style={{ width: 200, height: 200 }} ref={(area: VoidAreaHandle): void => {
		area.onPointer((e: AreaPointerEvent): void => {
			const what = e.kind === AreaPointerKind.Button ? (e.pressed ? "down" : "up") : e.kind === AreaPointerKind.Motion ? "move" : "other";
			heard.push(`${name} ${what} ${Math.round(e.pixelX)},${Math.round(e.pixelY)}`);
		});
	}}><View style={{ width: 200, height: 200 }} /></Void>;
}

let places: string[] = [];

function tables(): [WindowArea, DevScope, DevScope, () => void] {
	const areas: WindowArea[] = [];
	const at = (e: NeonEvent): void => { places.push(`${e.type} ${Math.round(e.x)},${Math.round(e.y)}`); };
	const dispose = render(element(
		<Void>
			<View style={{ flexDirection: "row" }}>
				<View style={{ width: 200, height: 260 }}><Table name={"left"} /><View style={{ width: 200, height: 60 }} onPointerDown={at} onPointerUp={at} /></View>
				<View style={{ width: 200, height: 260 }}><Table name={"right"} /></View>
			</View>
		</Void>
	), windowHost(testWindow(areas)), windowNode("window"));
	const area = areas[0];
	deliverResize(area, 640 as int32, 360 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const row = area.vh.tree.childrenOf(area.vh.root as VoidNode)[0];
	const scopes = area.vh.tree.childrenOf(row).map((pane: VoidNode): DevScope => {
		const opened = openDevScope(area.vh.host, pane as unknown as HostNode);
		if (!opened.ok) { throw new Error("a pane's scope did not open"); }
		return opened.value;
	});
	heard.length = 0;
	places = [];
	return [area, scopes[0], scopes[1], dispose];
}

function child(scope: DevScope, nth: int32): DevRef {
	const tree = scopeTree(scope, { maxNodes: 100 as int32, maxDepth: 10 as int32 });
	if (!tree.ok) { throw new Error(tree.error.detail); }
	const nodes: ScopeNode[] = tree.value.root.children;
	return nodes[nth].ref;
}

function done<T>(r: Result<T, DevActRefusal>): T {
	if (!r.ok) { throw new Error(`${r.error.reason.toString()}: ${r.error.detail}`); }
	return r.value;
}

test "a down, a move and an up at points of a node reach what is under them, with no point at its centre" {
	const [area, left, right, dispose] = tables();
	const strip = child(left, 1);
	const contact = done<HeldContact>(scopeDown(left, strip, { at: { x: 20.0, y: 210.0 } }));
	assert contact.x === 20.0 && contact.y === 210.0, `${contact.x} ${contact.y}`;
	done<void>(scopeMove(contact, 60.0, 220.0));
	done<void>(scopeUp(contact));
	done<void>(scopePress(left, strip));
	assert places.join(" ") === "pointerdown 20,210 pointerup 60,220 pointerdown 100,230 pointerup 100,230", places.join(" ");
	dispose();
}

test "a point over another node and one outside the node are refused by name and deliver nothing" {
	const [area, left, right, dispose] = tables();
	const strip = child(left, 1);
	const points: ScopePoint[] = [{ x: 20.0, y: 20.0 }, { x: 300.0, y: 230.0 }];
	for (const at of points) {
		const pressed = scopePress(left, strip, { at });
		assert !pressed.ok && pressed.error.reason === DevRefusal.Intercepted && pressed.error.detail.includes(`(${at.x}, ${at.y})`), pressed.ok ? "delivered" : pressed.error.detail;
	}
	assert places.length === 0 && heard.length === 0, `${places.join(" ")} ${heard.join(" ")}`;
	dispose();
}

test "a <Void>'s own listener hears a scripted pointer in its scope, in its own coordinates, and the pane beside it hears nothing" {
	const [area, left, right, dispose] = tables();
	const contact = done<HeldContact>(scopeDown(right, child(right, 0), { at: { x: 230.0, y: 40.0 } }));
	done<void>(scopeMove(contact, 100.0, 40.0));
	done<void>(scopeUp(contact));
	assert heard.join(" | ") === "right down 30,40 | right move -100,40 | right up -100,40", heard.join(" | ");
	dispose();
}

test "a layer in the scope takes the scripted pointer, one outside refuses it only where it covers the point" {
	const [area, left, right, dispose] = tables();
	const hits: string[] = [];
	const layerAt = (scope: DevScope, name: string): (() => void) => area.hub.addLayer({
		anchor: { node: child(scope, 0).node as unknown, inText: false },
		layout: (w: int32, h: int32): void => {},
		prepare: (w: int32, h: int32): void => {},
		draw: (): void => {},
		hit: (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent): boolean => { hits.push(`${name} ${e.type}`); return true; },
	});
	const offLeft = layerAt(left, "left");
	const offRight = layerAt(right, "right");
	area.painted = [child(left, 0).node.ref, child(right, 0).node.ref];
	done<void>(scopePress(left, child(left, 0), { at: { x: 50.0, y: 50.0 } }));
	assert hits.join(" ") === "left pointerdown left pointerup", hits.join(" ");
	const opened = openDevScope(area.vh.host, child(left, 1).node as unknown as HostNode);
	if (!opened.ok) { throw new Error("the strip's scope did not open"); }
	const strip = opened.value;
	const whole = scopeTree(strip, { maxNodes: 10 as int32, maxDepth: 4 as int32 });
	if (!whole.ok) { throw new Error(whole.error.detail); }
	done<void>(scopePress(strip, whole.value.root.ref));
	assert places.length === 2 && hits.length === 2, `beside both layers the press goes to the node: ${places.join(" ")} ${hits.join(" ")}`;
	offLeft();
	offRight();
	dispose();
}
