import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { NeonEvent, neonEvent, stopPropagation, DOM_DELTA_LINE } from "../../src/render/event";
import { AreaLayer, AreaPointerKind } from "../../src/render/voidAreaHandle";
import { View, Pressable, TextInput } from "../../src/components/primitives";
import { Modal } from "../../src/components/modal";
import { Portal } from "../../src/render/portal";
import { Show } from "../../src/macros/ui/flow";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { createVoidHostWith, VoidHost, VoidNode, hitVisitCount } from "../../src/platform/void/host";
import { NeonNode } from "../../src/render/hostTypes";
import { Style } from "../../src/render/style";
import { Scene2D, getChildIndex } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { rgba } from "../../../void/src/void2d/types";
import { DEFAULT_FONT } from "../../../void/src/void2d/font";

function host(): VoidHost {
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), DEFAULT_FONT);
}

function press(vh: VoidHost, x: float32, y: float32): void {
	vh.pointerDown(x, y, 1);
	vh.pointerUp(x, y, 1);
}

function drag(vh: VoidHost, fromX: float32, fromY: float32, toX: float32, toY: float32): void {
	vh.pointerDown(fromX, fromY, 1);
	vh.pointerMove(toX, toY, 1, true);
	vh.pointerUp(toX, toY, 1);
}

function note(log: string[], what: string): (e: NeonEvent) => void {
	return (e: NeonEvent): void => { log.push(what); };
}

test "a press goes to the innermost pressable under the pointer, once" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<Pressable style={{ width: 200, height: 100 }} onPress={note(log, "outer")}>
			<Pressable style={{ width: 100, height: 50 }} onPress={note(log, "inner")} />
		</Pressable>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	press(vh, 10.0, 10.0);
	assert log.join("|") === "inner", "inside the inner one: " + log.join("|");
	log.length = 0;
	press(vh, 150.0, 80.0);
	assert log.join("|") === "outer", "outside the inner one: " + log.join("|");
	log.length = 0;
	vh.clickAt(10.0, 10.0);
	assert log.join("|") === "inner", "clickAt presses the same way: " + log.join("|");
}

test "a pressable drawn over another takes the press alone" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 200, height: 100 }}>
			<Pressable style={{ width: 200, height: 100 }} onPress={note(log, "content")} />
			<Pressable style={{ position: "absolute", left: 0, top: 0, width: 60, height: 30 }} onPress={note(log, "hud")} />
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	press(vh, 10.0, 10.0);
	assert log.join("|") === "hud", "the HUD is on top: " + log.join("|");
	log.length = 0;
	press(vh, 100.0, 60.0);
	assert log.join("|") === "content", "beside the HUD: " + log.join("|");
}

test "a press dragged off its node and released elsewhere does not fire" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 300, height: 100, flexDirection: "row" }}>
			<Pressable style={{ width: 100, height: 100 }} onPress={note(log, "a")}>
				<View style={{ width: 50, height: 50 }} />
			</Pressable>
			<Pressable style={{ width: 100, height: 100 }} onPress={note(log, "b")} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	drag(vh, 10.0, 10.0, 250.0, 50.0);
	assert log.length === 0, "released on empty space: " + log.join("|");
	drag(vh, 10.0, 10.0, 150.0, 50.0);
	assert log.length === 0, "released on another pressable: " + log.join("|");
	drag(vh, 80.0, 80.0, 10.0, 10.0);
	assert log.join("|") === "a", "released on a child of the pressed node: " + log.join("|");
	log.length = 0;
	vh.pointerDown(10.0, 10.0, 3);
	vh.pointerUp(10.0, 10.0, 3);
	assert log.length === 0, "a secondary button does not press: " + log.join("|");
}

test "a gesture pressable cancels when the pointer leaves it, and only the innermost one presses" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 300, height: 100 }}>
			<Pressable style={{ width: 200, height: 100 }} onPressIn={note(log, "outer in")} onPress={note(log, "outer")}>
				<Pressable style={{ width: 100, height: 50 }} onPressIn={note(log, "inner in")} onPress={note(log, "inner")} />
			</Pressable>
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	press(vh, 10.0, 10.0);
	assert log.join("|") === "inner in|inner", "nested: " + log.join("|");
	log.length = 0;
	drag(vh, 10.0, 10.0, 250.0, 50.0);
	assert log.join("|") === "inner in", "dragged off, the press is cancelled: " + log.join("|");
}

test "stopPropagation stops a pointer event at the node that calls it" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 200, height: 100 }} onPointerDown={note(log, "outer")}>
			<View style={{ width: 100, height: 50 }} onPointerDown={(e: NeonEvent): void => { log.push("inner"); e.stopPropagation(); }} />
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	vh.pointerDown(10.0, 10.0, 1);
	vh.pointerUp(10.0, 10.0, 1);
	assert log.join("|") === "inner", "the outer node does not hear it: " + log.join("|");
}

test "a View responder is granted, moves, releases and is terminated on the Void pointer stream" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 200, height: 100 }}
			onStartShouldSetResponder={(e: NeonEvent): boolean => true}
			onResponderGrant={(e: NeonEvent): boolean => { log.push("grant"); return false; }}
			onResponderMove={(e: NeonEvent): void => { log.push(`move ${e.x}`); }}
			onResponderRelease={(e: NeonEvent): void => { log.push("release"); }}
			onResponderTerminate={(e: NeonEvent): void => { log.push("terminate"); }}
			onTouchCancel={(e: NeonEvent): void => { log.push("touchcancel"); }} />
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	vh.pointerDown(10.0, 10.0, 1);
	vh.pointerMove(40.0, 10.0, 1, true);
	vh.pointerMove(300.0, 10.0, 1, true);
	vh.pointerUp(300.0, 10.0, 1);
	vh.pointerMove(50.0, 10.0, 0, false);
	assert log.join("|") === "grant|move 40|move 300|release", "a whole touch: " + log.join("|");
	log.length = 0;
	vh.pointerDown(10.0, 10.0, 1);
	vh.setWindowFocus(false);
	vh.pointerUp(10.0, 10.0, 1);
	assert log.join("|") === "grant|terminate|touchcancel", "losing the window cancels: " + log.join("|");
}

test "a pressable hears hover in and out once per entry, one hovered target per pointer" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 300, height: 100, flexDirection: "row" }}>
			<Pressable style={{ width: 100, height: 100 }} onHoverIn={note(log, "a in")} onHoverOut={note(log, "a out")} />
			<Pressable style={{ width: 100, height: 100 }} onHoverIn={note(log, "b in")} onHoverOut={note(log, "b out")} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	vh.pointerMove(10.0, 10.0, 0, false);
	vh.pointerMove(20.0, 10.0, 0, false);
	vh.pointerMove(150.0, 10.0, 0, false);
	vh.pointerMove(250.0, 10.0, 0, false);
	vh.pointerMove(50.0, 10.0, 0, false);
	vh.pointerLeave();
	assert log.join("|") === "a in|a out|b in|b out|a in|a out", log.join("|");
}

test "a pressable that listens only to hover out hears it" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 300, height: 100, flexDirection: "row" }}>
			<Pressable style={{ width: 100, height: 100 }} onHoverOut={note(log, "out")} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	vh.pointerMove(10.0, 10.0, 0, false);
	vh.pointerMove(250.0, 10.0, 0, false);
	assert log.join("|") === "out", log.join("|");
}

test "a drag that leaves the window ends its hover and keeps its holder until the release" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<Pressable style={{ width: 300, height: 100 }} onHoverOut={note(log, "out")}>
			<View style={{ width: 300, height: 100 }}
				onPointerDown={(e: NeonEvent): void => { log.push(`down ${e.button}`); }}
				onPointerMove={(e: NeonEvent): void => { if (e.pressed) { log.push(`drag ${e.x}`); } }}
				onTouchCancel={note(log, "cancel")}
				onPointerUp={(e: NeonEvent): void => { log.push(`up ${e.x}`); }} />
		</Pressable>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	vh.pointerDown(100.0, 50.0, 3);
	vh.pointerMove(290.0, 50.0, 3, true);
	vh.pointerLeave();
	vh.pointerMove(400.0, 50.0, 3, true);
	vh.pointerMove(150.0, 50.0, 3, true);
	vh.pointerUp(150.0, 50.0, 3);
	assert log.join("|") === "down 3|drag 290|out|drag 400|drag 150|up 150", log.join("|");
}

class Mark {}

function fakeLayer(vh: VoidHost, name: string, takes: (x: float32, y: float32) => boolean, log: string[]): AreaLayer {
	return {
		anchor: { node: vh.host.createText(""), inText: false },
		layout: (pixelWidth: int32, pixelHeight: int32): void => {},
		prepare: (pixelWidth: int32, pixelHeight: int32): void => {},
		draw: (): void => {},
		hit: (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent): boolean => {
			const taken = kind === AreaPointerKind.Leave || takes(x, y);
			if (taken || e.pressed || e.type === "pointerup") { log.push(`${name} ${kind.toString()} ${e.type} ${x},${y}`); }
			return taken;
		},
	};
}

test "a layer a touch pressed hears it leave as it lifts, and a mouse's release leaves nothing" {
	const vh = host();
	const log: string[] = [];
	render(element(<View style={{ width: 300, height: 100 }} />), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	const layer = fakeLayer(vh, "scene", (x: float32, y: float32): boolean => true, log);
	vh.setLayers((): AreaLayer[] => [layer]);
	press(vh, 10.0, 10.0);
	assert log.join("|") === "scene Button pointerdown 10,10|scene Button pointerup 10,10", "a mouse: " + log.join("|");
	log.length = 0;
	vh.pointerDown(10.0, 10.0, 1, 0, "touch");
	vh.pointerUp(10.0, 10.0, 1, 0, "touch");
	assert log.join("|") === "scene Button pointerdown 10,10|scene Button pointerup 10,10|scene Leave pointerleave 10,10", "a touch: " + log.join("|");
}

test "a layer hears what no 2D handler takes, top layer first, and keeps a press it took" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 300, height: 100 }}>
			<Pressable style={{ width: 50, height: 50 }} onPress={note(log, "hud")} onHoverIn={note(log, "hud in")} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	const everywhere = (x: float32, y: float32): boolean => true;
	const right = (x: float32, y: float32): boolean => x > 200.0;
	const bottom = fakeLayer(vh, "bottom", everywhere, log);
	const top = fakeLayer(vh, "top", right, log);
	vh.setLayers((): AreaLayer[] => [bottom, top]);
	press(vh, 10.0, 10.0);
	assert log.join("|") === "hud in|hud", "2D takes its own press: " + log.join("|");
	log.length = 0;
	vh.pointerDown(250.0, 50.0, 1);
	vh.pointerMove(10.0, 10.0, 1, true);
	vh.pointerUp(10.0, 10.0, 1);
	assert log.join("|") === "top Button pointerdown 250,50|top Motion pointermove 10,10|top Button pointerup 10,10",
		"the top layer took the press and kept it over the HUD: " + log.join("|");
	log.length = 0;
	vh.pointerMove(100.0, 50.0, 0, false);
	vh.pointerMove(250.0, 50.0, 0, false);
	vh.pointerMove(10.0, 10.0, 0, false);
	assert log.join("|") === "bottom Motion pointermove 100,50|top Motion pointermove 250,50|bottom Leave pointerleave 250,50"
		+ "|top Leave pointerleave 10,10|hud in", "hover moves between layers and back to 2D: " + log.join("|");
	log.length = 0;
	vh.wheel(100.0, 50.0, 0.0, 1.0, DOM_DELTA_LINE);
	assert log.join("|") === "bottom Wheel wheel 100,50", "a wheel no 2D node takes: " + log.join("|");
}

test "a layer anchored on something that is not a node of the host is refused, not treated as uncovered" {
	const vh = host();
	render(element(<View style={{ width: 100, height: 100 }} />), vh.host, vh.root);
	vh.layout(100.0, 100.0);
	const stray: AreaLayer = {
		anchor: { node: new Mark(), inText: false },
		layout: (pixelWidth: int32, pixelHeight: int32): void => {},
		prepare: (pixelWidth: int32, pixelHeight: int32): void => {},
		draw: (): void => {},
		hit: (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent): boolean => true,
	};
	vh.setLayers((): AreaLayer[] => [stray]);
	let message = "";
	try {
		vh.pointerMove(10.0, 10.0, 0, false);
	} catch (e) { message = e.message; }
	assert message === "void host: an area layer's anchor is not a node of this host", "message: " + message;
}

function boxes(count: int32, top: number): NeonNode[] {
	const out: NeonNode[] = [];
	for (let i: int32 = 0; i < count; i += 1) {
		out.push(element(<View style={{ position: "absolute", left: 0, top, width: 4, height: 4 }} />));
	}
	return out;
}

test "a hit test skips a display none subtree and a clipping box the point is outside, and still hits a child drawn past a parent that does not clip" {
	const vh = host();
	const log: string[] = [];
	render(element(<View style={{ width: 400, height: 400 }}>
		<View style={{ display: "none" }}>{boxes(200, 0)}</View>
		<View style={{ position: "absolute", left: 0, top: 300, width: 100, height: 50, overflow: "hidden" }}>{boxes(100, 0)}</View>
		<View style={{ position: "absolute", left: 0, top: 0, width: 50, height: 50 }}>
			<Pressable style={{ position: "absolute", left: 100, top: 0, width: 40, height: 40 }} onPress={note(log, "overflowing")} />
		</View>
		<View style={{ position: "absolute", left: 200, top: 200, width: 50, height: 50, overflow: "hidden" }}>
			<Pressable style={{ position: "absolute", left: 60, top: 0, width: 40, height: 40 }} onPress={note(log, "clipped")} />
		</View>
	</View>), vh.host, vh.root);
	vh.layout(400.0, 400.0);
	const before = hitVisitCount();
	vh.hitAt(120.0, 10.0);
	const visited = hitVisitCount() - before;
	assert visited < 20, `a hit visits the path, not the 300 hidden and clipped boxes: ${visited}`;
	press(vh, 120.0, 10.0);
	press(vh, 270.0, 210.0);
	assert log.join("|") === "overflowing", `the overflowing child hits, the clipped one does not: ${log.join("|")}`;
}

function escape(vh: VoidHost, repeat: boolean = false): void {
	const e = neonEvent("keydown");
	e.key = "Escape";
	e.repeat = repeat;
	flush((): void => { vh.keyDown(e); });
}

const FILL: Style = { position: "absolute", left: 0, top: 0, width: 100, height: 100 };

test "a press reaches the sibling a zIndex draws on top, and the order goes back with the zIndex" {
	const vh = host();
	const log: string[] = [];
	const [lift, setLift] = createSignal<number>(0);
	render(element(<View style={{ width: 100, height: 100 }}>
		<Pressable style={{ ...FILL, zIndex: lift() }} onPress={note(log, "a")} />
		<Pressable style={FILL} onPress={note(log, "b")} />
		<Pressable style={FILL} onPress={note(log, "c")} />
	</View>), vh.host, vh.root);
	vh.layout(100.0, 100.0);
	const parent = vh.tree.childrenOf(vh.root as VoidNode)[0];
	const drawn = (): string => vh.tree.childrenOf(parent).map((n: VoidNode): string => parent.ref.getChildIndex(n.ref).toString()).join(",");
	press(vh, 10.0, 10.0);
	assert drawn() === "0,1,2" && log.join("|") === "c", `at rest: ${drawn()} ${log.join("|")}`;
	log.length = 0;
	flush((): void => { setLift(5); });
	press(vh, 10.0, 10.0);
	assert drawn() === "2,0,1" && log.join("|") === "a", `raised: ${drawn()} ${log.join("|")}`;
	log.length = 0;
	flush((): void => { setLift(0); });
	press(vh, 10.0, 10.0);
	assert drawn() === "0,1,2" && log.join("|") === "c", `back under its later siblings: ${drawn()} ${log.join("|")}`;
}

test "a child inserted before a raised sibling draws where the tree has it" {
	const vh = host();
	const log: string[] = [];
	const [shown, setShown] = createSignal(false);
	render(element(<View style={{ width: 100, height: 100 }}>
		<Show when={shown()}><Pressable style={FILL} onPress={note(log, "new")} /></Show>
		<Pressable style={{ position: "absolute", left: 0, top: 0, width: 5, height: 5, zIndex: 1 }} onPress={note(log, "raised")} />
		<Pressable style={FILL} onPress={note(log, "last")} />
	</View>), vh.host, vh.root);
	flush((): void => { setShown(true); });
	vh.layout(100.0, 100.0);
	const parent = vh.tree.childrenOf(vh.root as VoidNode)[0];
	const kids = vh.tree.childrenOf(parent);
	const fresh = parent.ref.getChildIndex(kids[0].ref);
	const last = parent.ref.getChildIndex(kids[kids.length - 1].ref);
	assert fresh < last, `the new child is drawn under the last one: ${fresh} ${last}`;
	press(vh, 50.0, 50.0);
	press(vh, 2.0, 2.0);
	assert log.join("|") === "last|raised", log.join("|");
}

test "a Portal with no mount node draws above the tree, past a clipping parent, and above what the root gains later" {
	const vh = host();
	const log: string[] = [];
	const [late, setLate] = createSignal(false);
	const dispose = render(element(<>
		<View style={{ width: 100, height: 100, overflow: "hidden" }}>
			<Portal><Pressable style={{ position: "absolute", left: 150, top: 10, width: 20, height: 20 }} onPress={note(log, "over")} /></Portal>
			<Pressable style={FILL} onPress={note(log, "app")} />
		</View>
		<Show when={late()}><Pressable style={{ position: "absolute", left: 0, top: 0, width: 300, height: 100 }} onPress={note(log, "late")} /></Show>
	</>), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	press(vh, 155.0, 15.0);
	press(vh, 50.0, 50.0);
	assert log.join("|") === "over|app", `the portal hits outside its parent and lets the rest through: ${log.join("|")}`;
	log.length = 0;
	flush((): void => { setLate(true); });
	vh.layout(300.0, 100.0);
	press(vh, 155.0, 15.0);
	press(vh, 250.0, 50.0);
	assert log.join("|") === "over|late", `still above a later child of the root: ${log.join("|")}`;
	dispose();
	log.length = 0;
	press(vh, 155.0, 15.0);
	assert log.length === 0, `gone with its owner: ${log.join("|")}`;
}

test "a Modal covers the window and takes its presses, and Escape asks the topmost one to close, once a press" {
	const vh = host();
	const log: string[] = [];
	const [outer, setOuter] = createSignal(true);
	const [inner, setInner] = createSignal(true);
	render(element(<View style={{ width: 300, height: 100 }}>
		<TextInput style={{ width: 300, height: 100 }} autoFocus={true} />
		<Modal visible={outer()} animationType="fade" onRequestClose={(): void => { log.push("outer"); setOuter(false); }}>
			<Pressable style={{ width: 50, height: 50 }} onPress={note(log, "sheet")} />
			<Modal visible={inner()} transparent={true} onRequestClose={(): void => { log.push("inner"); setInner(false); }}>
				<Pressable style={{ position: "absolute", left: 100, top: 0, width: 50, height: 50 }} onPress={note(log, "dialog")} />
			</Modal>
		</Modal>
		<Pressable style={{ position: "absolute", left: 0, top: 0, width: 300, height: 100 }} onPress={note(log, "app")} />
	</View>), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	press(vh, 110.0, 10.0);
	press(vh, 10.0, 10.0);
	assert log.join("|") === "dialog", `the inner Modal takes every press: ${log.join("|")}`;
	log.length = 0;
	escape(vh);
	escape(vh, true);
	assert log.join("|") === "inner", `a held key closes one: ${log.join("|")}`;
	vh.layout(300.0, 100.0);
	press(vh, 10.0, 10.0);
	press(vh, 250.0, 90.0);
	assert log.join("|") === "inner|sheet", `the outer one is next: ${log.join("|")}`;
	escape(vh);
	escape(vh);
	assert log.join("|") === "inner|sheet|outer", `and then none is open: ${log.join("|")}`;
	vh.layout(300.0, 100.0);
	press(vh, 10.0, 10.0);
	assert log.join("|") === "inner|sheet|outer|app", `the app takes presses again: ${log.join("|")}`;
}

test "Escape that a handler inside the Modal stops does not close it" {
	const vh = host();
	const log: string[] = [];
	render(element(<Modal onRequestClose={(): void => { log.push("close"); }}>
		<View focusable={true} style={{ width: 100, height: 100 }} onKeyDown={(e: NeonEvent): void => { log.push("search"); e.stopPropagation(); }} />
	</Modal>), vh.host, vh.root);
	vh.layout(100.0, 100.0);
	press(vh, 10.0, 10.0);
	escape(vh);
	assert log.join("|") === "search", log.join("|");
}
