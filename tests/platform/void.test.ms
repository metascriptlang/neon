// Void host end-to-end: JSX counter → Scene2D rows held by VoidNode → flexbox layout →
// simulated click → reactive text update. Headless (no window) — the same
// pipeline the windowed example (examples/counterVoid.ms) runs per frame.

import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { useManualFrames, setFrameDriver } from "../../src/animation/frame";
import { element } from "../../src/macros/ui/element";
import { render, HostNode } from "../../src/render/host";
import { createVoidHost, layoutOf, layoutPassAt, parseColor, parseFlexStyle, VoidHost, VoidNode } from "../../src/platform/void/host";
import { Style } from "../../src/render/style";
import { NeonEvent } from "../../src/render/event";
import { Void, View, ViewHandle, Text, ScrollView, Pressable } from "../../src/components/primitives";
import { MeasureRect, MeasureError } from "../../src/render/hostTypes";
import { HOST_MOVE_CONTRACT, RECONCILE_CONTRACT, hostMoveContract, reconcileContract } from "../render/hostContract";
import { FlexStyle } from "../../../yoga/src/index";
import {
	DrawKind, NodeRef, kind, text, paint, order, textStyle, local, content, scroll, numChildren, getChildAt, parent, setScale, setPosition,
} from "../../../void/src/void2d/node";
import { removeAttr, setAttr } from "../../src/render/hostAttrs";
import { addEvent } from "../../src/render/hostEvents";
import { measureInWindowOf, measureLayoutOf } from "../../src/render/hostMeasure";
import { scrollToOf } from "../../src/render/hostScroll";
import { setStyle } from "../../src/render/hostStyle";

function flexOf(n: VoidNode): FlexStyle { return n.flex as FlexStyle; }

function tapAt(vh: VoidHost, x: float32, y: float32): void {
	vh.clickAt(x, y);
	flush();
}

test "counter renders into the Void scene with parsed flex styles" {
	const [count, setCount] = createSignal(0);
	const app = element(
		<div style="flexDirection:column;width:200;height:120">
			<p style="height:20">Count: {count() + ""}</p>
			<button style="width:80;height:40" onPress={() => setCount(count() + 1)}>+</button>
		</div>
	);
	const vh = createVoidHost();
	render(app, vh.host, vh.root);

	assert vh.tree.childrenOf(vh.root as VoidNode).length === 1, "root has the div";
	const div = vh.tree.childrenOf(vh.root as VoidNode)[0];
	assert div.ref.kind() === DrawKind.Group, "div is a group";
	assert vh.tree.childrenOf(div).length === 2, "div has p + button";

	const p = vh.tree.childrenOf(div)[0];
	const button = vh.tree.childrenOf(div)[1];
	assert p.ref.kind() === DrawKind.Group, "p is a group";
	assert vh.tree.childrenOf(p).length === 2, "p has a static and a dynamic text node";
	assert vh.tree.childrenOf(p)[0].ref.kind() === DrawKind.Label, "text is a label";
	assert vh.tree.childrenOf(p)[0].ref.text() === "Count: ", "static text";
	assert vh.tree.childrenOf(p)[1].ref.text() === "0", "initial dyn text bound";
	assert vh.tree.childrenOf(button)[0].ref.text() === "+", "button label";

	assert div.flex !== null, "div style parsed";
	assert button.flex !== null, "button style parsed";

	layoutPassAt(layoutOf(vh.tree, div), 200.0, 120.0);
	assert button.ref.content().w === 80.0, "button width from style";
	assert button.ref.content().h === 40.0, "button height from style";
	assert p.ref.local().y === 0.0, "p at top of column";
	assert button.ref.local().y === 20.0, "button below p";
}

test "clickAt hits the button and reactive text updates" {
	const [count, setCount] = createSignal(0);
	const app = element(
		<div style="flexDirection:column;width:200;height:120">
			<p style="height:20">Count: {count() + ""}</p>
			<button style="width:80;height:40" onPress={() => setCount(count() + 1)}>+</button>
		</div>
	);
	const vh = createVoidHost();
	render(app, vh.host, vh.root);
	const div = vh.tree.childrenOf(vh.root as VoidNode)[0];
	layoutPassAt(layoutOf(vh.tree, div), 200.0, 120.0);

	const p = vh.tree.childrenOf(div)[0];

	vh.clickAt(40.0, 40.0);
	flush();
	assert vh.tree.childrenOf(p)[1].ref.text() === "1", "click inside button increments";

	vh.clickAt(150.0, 100.0);
	flush();
	assert vh.tree.childrenOf(p)[1].ref.text() === "1", "click outside button is ignored";

	vh.clickAt(1.0, 21.0);
	flush();
	vh.clickAt(79.0, 59.0);
	flush();
	assert vh.tree.childrenOf(p)[1].ref.text() === "3", "edge clicks inside bounds count";
}

test "parseFlexStyle maps numeric + enum keys and ignores junk" {
	const st = parseFlexStyle("width:320;flexGrow:1;flexDirection:row;justifyContent:center;alignItems:stretch;position:absolute;nonsense:42;broken");
	assert (st.width ?? 0.0) === 320.0, "width parsed as points";
	assert (st.flexGrow ?? 0.0) === 1.0, "flexGrow parsed";
	assert (st.flexDirection ?? "column") === "row", "flexDirection parsed";
	assert (st.justifyContent ?? "flex-start") === "center", "justifyContent parsed";
	assert (st.alignItems ?? "auto") === "stretch", "alignItems parsed";
	assert (st.position ?? "static") === "absolute", "position parsed";
	assert st.height === null, "unset stays null";
}

// ===== S2: the paint half of the Style projection (docs/STYLE.md §5) =====

test "setStyle: a background turns a group into a drawable rect" {
	const vh = createVoidHost();
	const node = vh.host.createElement("div");
	const n = node as VoidNode;
	assert n.ref.kind() === DrawKind.Group, "elements start as groups";
	setStyle(vh.host, node, { backgroundColor: "#3344ff", width: 100 } as Style);
	assert n.ref.kind() === DrawKind.Rect, "a group with a background must draw";
	assert n.ref.paint().color.b > 0.9, "blue channel came through";
	assert n.ref.paint().color.r < 0.3, "red channel stayed low";
}

test "setStyle: layout and paint are both applied, not one or the other" {
	const vh = createVoidHost();
	const node = vh.host.createElement("div");
	const n = node as VoidNode;
	setStyle(vh.host, node, { width: 64, opacity: 0.5, backgroundColor: "#ffffff" } as Style);
	assert n.flex !== null, "layout half reached yoga";
	assert n.ref.paint().alpha < 0.6, "paint half reached the node";
}

test "setStyle: a style without opacity or zIndex draws opaque at zIndex 0, as CSS and React Native read their absence" {
	const vh = createVoidHost();
	const node = vh.host.createElement("div");
	const n = node as VoidNode;
	setStyle(vh.host, node, { width: 64, opacity: 0.25, zIndex: 3 } as Style);
	assert n.ref.paint().alpha === 0.25, "the opacity applied";
	setStyle(vh.host, node, { width: 64 } as Style);
	assert n.ref.paint().alpha === 1.0, "a style that drops opacity is opaque again, got " + n.ref.paint().alpha.toString();
	assert n.ref.order().zIndex === 0, "and back at zIndex 0";
}

test "setStyle: text colour applies to labels" {
	const vh = createVoidHost();
	const node = vh.host.createText("hi");
	const n = node as VoidNode;
	setStyle(vh.host, node, { color: "#ff0000", fontSize: 24 } as Style);
	assert n.ref.paint().color.r > 0.9, "red text";
	assert n.ref.paint().color.g < 0.1, "no green";
	assert n.ref.textStyle().size > 23.0, "font size applied";
}

test "setStyle: a string that is no CSS colour leaves the node untouched" {
	const vh = createVoidHost();
	const node = vh.host.createText("hi");
	const n = node as VoidNode;
	const before = n.ref.paint().color.r;
	setStyle(vh.host, node, { color: "notacolour" } as Style);
	assert n.ref.paint().color.r === before, "unparseable colour is ignored, not zeroed";
}

test "setStyle: per-edge margin and padding reach yoga" {
	const vh = createVoidHost();
	const node = vh.host.createElement("div");
	const n = node as VoidNode;
	setStyle(vh.host, node, { marginTop: 8, marginLeft: 3, paddingLeft: 4, paddingBottom: 2 } as Style);
	assert flexOf(n).marginTop === 8, "marginTop reached yoga";
	assert flexOf(n).marginLeft === 3, "marginLeft reached yoga";
	assert flexOf(n).paddingLeft === 4, "paddingLeft reached yoga";
	assert flexOf(n).paddingBottom === 2, "paddingBottom reached yoga";
}

test "setStyle: min and max constraints reach yoga" {
	const vh = createVoidHost();
	const node = vh.host.createElement("div");
	const n = node as VoidNode;
	setStyle(vh.host, node, { minWidth: 10, maxHeight: 50, aspectRatio: 2 } as Style);
	assert flexOf(n).minWidth === 10, "minWidth reached yoga";
	assert flexOf(n).maxHeight === 50, "maxHeight reached yoga";
	assert flexOf(n).aspectRatio === 2, "aspectRatio reached yoga";
}

test "setStyle: percent and auto dimensions reach yoga" {
	const vh = createVoidHost();
	const node = vh.host.createElement("div");
	const n = node as VoidNode;
	setStyle(vh.host, node, { width: "100%", maxHeight: "50%", marginLeft: "auto" } as Style);
	assert flexOf(n).width === "100%" && flexOf(n).maxHeight === "50%", "percent reached yoga";
	assert flexOf(n).marginLeft === "auto", "auto reached yoga";
}

test "setStyle: flex shorthand, basis, wrap and self-alignment reach yoga" {
	const vh = createVoidHost();
	const node = vh.host.createElement("div");
	const n = node as VoidNode;
	setStyle(vh.host, node, { flex: 1, flexBasis: 20, flexWrap: "wrap", alignSelf: "center", display: "none" } as Style);
	assert flexOf(n).flex === 1, "flex reached yoga";
	assert flexOf(n).flexBasis === 20, "flexBasis reached yoga";
	assert flexOf(n).flexWrap === "wrap", "flexWrap reached yoga";
	assert flexOf(n).alignSelf === "center", "alignSelf reached yoga";
	assert flexOf(n).display === "none", "display reached yoga";
}

test "setStyle: web-only position and overflow values stay unset in yoga, clip is hidden, absolute applies" {
	const vh = createVoidHost();
	const fixedNode = vh.host.createElement("div");
	setStyle(vh.host, fixedNode, { position: "fixed" } as Style);
	assert flexOf(fixedNode as VoidNode).position === null, "fixed is a position yoga cannot carry, so it stays unset";
	const stickyNode = vh.host.createElement("div");
	setStyle(vh.host, stickyNode, { position: "sticky" } as Style);
	assert flexOf(stickyNode as VoidNode).position === null, "sticky is a position yoga cannot carry, so it stays unset";
	const clipNode = vh.host.createElement("div");
	setStyle(vh.host, clipNode, { overflow: "clip" } as Style);
	assert flexOf(clipNode as VoidNode).overflow === "hidden", "clip clips as hidden does in yoga";
	const autoNode = vh.host.createElement("div");
	setStyle(vh.host, autoNode, { overflow: "auto" } as Style);
	assert flexOf(autoNode as VoidNode).overflow === null, "auto is web-only, so it stays unset";
	const absoluteNode = vh.host.createElement("div");
	setStyle(vh.host, absoluteNode, { position: "absolute" } as Style);
	assert flexOf(absoluteNode as VoidNode).position === "absolute", "absolute reached yoga";
}

test "setStyle: gap axes and border width reach yoga" {
	const vh = createVoidHost();
	const node = vh.host.createElement("div");
	const n = node as VoidNode;
	setStyle(vh.host, node, { rowGap: 6, columnGap: 9, borderWidth: 1 } as Style);
	assert flexOf(n).rowGap === 6, "rowGap reached yoga";
	assert flexOf(n).columnGap === 9, "columnGap reached yoga";
	assert flexOf(n).borderWidth === 1, "borderWidth reached yoga";
}

test "setStyle: overflow reaches yoga and zIndex reaches the node" {
	const vh = createVoidHost();
	const node = vh.host.createElement("div");
	const n = node as VoidNode;
	setStyle(vh.host, node, { overflow: "hidden", zIndex: 5 } as Style);
	assert flexOf(n).overflow === "hidden", "overflow reached yoga";
	assert n.ref.order().zIndex === 5, "zIndex reached the node";
}

test "the void host keeps the DOM move contract" {
	const got = hostMoveContract(createVoidHost().host);
	assert got === HOST_MOVE_CONTRACT, got;
}

test "reconcileArrays keeps its contract on the void host" {
	const got = reconcileContract(createVoidHost().host);
	assert got === RECONCILE_CONTRACT, got;
}

test "void removeAttr on style drops the parsed layout" {
	const h = createVoidHost().host;
	const node = h.createElement("view");
	setAttr(h, node, "style", "width:320;flexGrow:1");
	removeAttr(h, node, "style");
	const st = flexOf(node as VoidNode);
	assert st.width === null, "width gone";
	assert st.flexGrow === null, "flexGrow gone";
	removeAttr(h, node, "title");
}

test "the void host opens no nested area, so a Void inside it fails and names the capability" {
	const vh = createVoidHost();
	assert vh.host.features.voidArea === null, "voidArea is null";
	let caught = "";
	try {
		render(element(<Void><View /></Void>), vh.host, vh.root);
	} catch (e) { caught = e.toString(); }
	assert caught.includes("voidArea"), "error names the capability: " + caught;
}

test "a HostNode cast back to VoidNode still reaches its row" {
	const vh = createVoidHost();
	const node = vh.host.createText("hi");
	const n = node as VoidNode;
	assert n.ref.text() === "hi", "the row holds the text";
	vh.host.setText(node, "yo");
	assert n.ref.text() === "yo", "setText wrote the row";
	assert (node as VoidNode) === n, "a cast hands back the same object";
	assert n.ref.scene === vh.scene, "the row lives in the host's scene";
}

test "a zIndex sibling keeps the Host move contract" {
	const got = hostMoveContract(createVoidHost().host, { zIndex: 5 } as Style);
	assert got === HOST_MOVE_CONTRACT, got;
}

test "removing a node frees its rows and a later op on it names itself" {
	const vh = createVoidHost();
	const before = vh.scene.nodeCount();
	render(element(<View><Text>a</Text><View /></View>), vh.host, vh.root);
	assert vh.scene.nodeCount() > before, "mounting made rows";
	const view = vh.host.firstChild(vh.root) as HostNode;
	const label = vh.host.firstChild(view) as HostNode;
	vh.host.removeChild(vh.root, view);
	assert vh.scene.nodeCount() === before, "removing freed every row of the subtree";
	let caught = "";
	try {
		vh.host.setText(label, "x");
	} catch (e) { caught = e.toString(); }
	assert caught.includes("setText"), "the error names the op: " + caught;
}

test "a background added after mount keeps children, order and handlers" {
	const vh = createVoidHost();
	let pressed = 0;
	const node = vh.host.createElement("view");
	const first = vh.host.createElement("view");
	const second = vh.host.createElement("view");
	vh.host.append(vh.root, node);
	vh.host.append(node, first);
	vh.host.append(node, second);
	addEvent(vh.host, node, "onPress", (e: NeonEvent): void => { pressed = pressed + 1; });
	setStyle(vh.host, node, { width: 100, height: 40 } as Style);
	vh.layout(100.0, 40.0);
	const n = node as VoidNode;
	const row = n.ref.id.index;
	assert n.ref.kind() === DrawKind.Group, "starts as a group";
	setStyle(vh.host, node, { width: 100, height: 40, backgroundColor: "#3344ff" } as Style);
	assert n.ref.kind() === DrawKind.Rect, "the background promoted the group";
	assert n.ref.id.index === row, "same row";
	assert n.ref.numChildren() === 2, "children kept";
	assert n.ref.getChildAt(0).id.index === (first as VoidNode).ref.id.index, "first child kept its place";
	assert n.ref.getChildAt(1).id.index === (second as VoidNode).ref.id.index, "second child kept its place";
	vh.clickAt(10.0, 10.0);
	flush();
	assert pressed === 1, "the handler survived";
	setStyle(vh.host, node, { width: 100, height: 40 } as Style);
	assert n.ref.kind() === DrawKind.Group, "dropping the background demoted it";
	assert n.ref.numChildren() === 2, "children kept through the demotion";
}

test "a click outside a scroll view's mask misses content it clips" {
	const vh = createVoidHost();
	let pressed = 0;
	render(element(
		<ScrollView style={{ width: 100, height: 50 }}>
			<Pressable style={{ width: 100, height: 200 }} onPress={(e: NeonEvent): void => { pressed = pressed + 1; }} />
		</ScrollView>
	), vh.host, vh.root);
	vh.layout(100.0, 50.0);
	tapAt(vh, 10.0, 120.0);
	assert pressed === 0, "content below the mask is clipped, so it is not hit";
	tapAt(vh, 10.0, 10.0);
	assert pressed === 1, "content inside the mask is hit";
}

test "a scroll view paints its background behind the content it scrolls" {
	const vh = createVoidHost();
	render(element(
		<ScrollView style={{ width: 100, height: 50, backgroundColor: "#203040" }}>
			<View style={{ width: 100, height: 200 }} />
		</ScrollView>
	), vh.host, vh.root);
	vh.layout(100.0, 50.0);
	const area = vh.host.firstChild(vh.root) as VoidNode;
	assert area.ref.kind() === DrawKind.Rect, "the scroll view's own box carries the background";
	const mask = area.scroller as NodeRef;
	assert mask.kind() === DrawKind.Mask, "the content sits in a mask inside it";
	assert mask.content().w === 100.0 && mask.content().h === 50.0, "the mask fills the scroll view";
	assert (vh.tree.childrenOf(area)[0].ref.parent() as NodeRef).id === mask.id, "the child hangs under the mask";
	const scrollTo = scrollToOf(vh.host) as (node: HostNode, x: number, y: number, animated: boolean) => void;
	scrollTo(area, 0, 40, false);
	assert mask.scroll().y === 40.0, "the mask scrolled";
	assert area.ref.local().y === 0.0 && area.ref.kind() === DrawKind.Rect, "the background stayed put";
	setStyle(vh.host, area, { width: 100, height: 50 } as Style);
	assert area.ref.kind() === DrawKind.Group, "dropping the background demotes the box, not the mask";
}

test "a host holding a ScrollView is laid out after layout(), as one without is, so a pick and the next frame take the short path" {
	const plain = createVoidHost();
	render(element(<View style={{ width: 300, height: 100 }}><View style={{ width: 10, height: 10 }} /></View>), plain.host, plain.root);
	plain.layout(300.0, 100.0);
	assert plain.laidOut() && !plain.layoutPending(), "a host with no scroller is laid out";
	const scrolling = createVoidHost();
	render(element(<View style={{ width: 300, height: 100 }}><ScrollView style={{ width: 300, height: 100 }}>
		<View style={{ width: 300, height: 400 }} />
	</ScrollView></View>), scrolling.host, scrolling.root);
	scrolling.layout(300.0, 100.0);
	assert scrolling.laidOut() && !scrolling.layoutPending(), "the pass that placed the scroller left the layout stale";
}

test "scrollTo moves a scroll view and refuses a plain view by name" {
	const frames = useManualFrames();
	const vh = createVoidHost();
	let momentumEnds: int32 = 0;
	render(element(
		<ScrollView style={{ width: 100, height: 50 }} onMomentumScrollEnd={(e: NeonEvent): void => { momentumEnds += 1; }}>
			<View style={{ width: 100, height: 200 }} />
		</ScrollView>
	), vh.host, vh.root);
	vh.layout(100.0, 50.0);
	const area = vh.host.firstChild(vh.root) as HostNode;
	const scrollTo = scrollToOf(vh.host) as (node: HostNode, x: number, y: number, animated: boolean) => void;
	scrollTo(area, 0, 40, false);
	const mask = (area as VoidNode).scroller as NodeRef;
	assert mask.scroll().y === 40.0, "the mask scrolled";
	scrollTo(area, 0, 900, false);
	frames.runAll();
	assert mask.scroll().y === 150.0, `a jump past the end settles back at the end of the content, as Flutter's jumpTo then goBallistic does: ${mask.scroll().y}`;
	assert momentumEnds === 0, "a jump has no momentum";
	scrollTo(area, 0, 100, true);
	assert mask.scroll().y === 150.0, "an animated scrollTo moves over frames, not at once";
	frames.runAll();
	assert mask.scroll().y === 100.0 && momentumEnds === 1, `it arrives at the target and ends its momentum once: ${mask.scroll().y} ${momentumEnds}`;
	const plain = vh.host.createElement("view");
	let caught = "";
	try {
		scrollTo(plain, 0, 10, false);
	} catch (e) { caught = e.toString(); }
	assert caught.includes("scrollTo"), "the error names the op: " + caught;
	setFrameDriver(null);
}

test "B1: content that shrinks under a ScrollView's offset resettles it at the new end, and onScroll reports it" {
	const vh = createVoidHost();
	const [tall, setTall] = createSignal<number>(400);
	let heard: number = -1;
	render(element(
		<ScrollView style={{ width: 100, height: 100 }} onScroll={(e: NeonEvent): void => { heard = e.y; }}>
			<View style={{ width: 100, height: tall() }} />
		</ScrollView>
	), vh.host, vh.root);
	vh.layout(100.0, 100.0);
	const area = vh.host.firstChild(vh.root) as HostNode;
	const scrollTo = scrollToOf(vh.host) as (node: HostNode, x: number, y: number, animated: boolean) => void;
	scrollTo(area, 0, 300, false);
	const mask = (area as VoidNode).scroller as NodeRef;
	assert mask.scroll().y === 300.0 && heard === 300, `${mask.scroll().y} ${heard}`;
	setTall(120);
	flush();
	vh.layout(100.0, 100.0);
	assert mask.scroll().y === 20.0 && heard === 20, `the offset follows the end, not the blank past it: ${mask.scroll().y} ${heard}`;
}

function rectOf(r: Result<MeasureRect, MeasureError>): string {
	return r.ok ? `${r.value.x},${r.value.y},${r.value.width},${r.value.height}` : r.error.toString();
}

test "the Void host measures a node in the window, laying out a changed tree first" {
	const vh = createVoidHost();
	render(element(
		<View style={{ width: 200, height: 100, paddingLeft: 10, paddingTop: 20 }}>
			<ScrollView style={{ width: 100, height: 50 }}>
				<View style={{ width: 30, height: 400 }} />
			</ScrollView>
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	const outer = vh.host.firstChild(vh.root) as HostNode;
	const area = vh.host.firstChild(outer) as HostNode;
	const inner = vh.tree.childrenOf(vh.tree.childrenOf(area as VoidNode)[0])[0] as HostNode;
	const measure = measureInWindowOf(vh.host) as (node: HostNode) => Result<MeasureRect, MeasureError>;
	assert rectOf(measure(inner)) === "10,20,30,400", "laid out: " + rectOf(measure(inner));
	setStyle(vh.host, inner, { width: 50, height: 400, marginLeft: 5 } as Style);
	assert rectOf(measure(inner)) === "15,20,50,400", "a style change is laid out before the answer: " + rectOf(measure(inner));
	const scrollTo = scrollToOf(vh.host) as (node: HostNode, x: number, y: number, animated: boolean) => void;
	scrollTo(area, 0, 40, false);
	assert rectOf(measure(inner)) === "15,-20,50,400", "the scroll offset moves the content: " + rectOf(measure(inner));
}

test "a measure before the Void host's first layout is refused as not laid out, as on the native host" {
	const vh = createVoidHost();
	render(element(<View style={{ width: 200, height: 100 }} />), vh.host, vh.root);
	const node = vh.host.firstChild(vh.root) as HostNode;
	const measureIn = measureInWindowOf(vh.host) as (node: HostNode) => Result<MeasureRect, MeasureError>;
	const measureAt = measureLayoutOf(vh.host) as (node: HostNode, ancestor: HostNode) => Result<MeasureRect, MeasureError>;
	assert rectOf(measureIn(node)) === MeasureError.NotLaidOut.toString(), "before the first layout: " + rectOf(measureIn(node));
	assert rectOf(measureAt(node, vh.root)) === MeasureError.NotLaidOut.toString(), "measureLayout too: " + rectOf(measureAt(node, vh.root));
	vh.layout(400.0, 300.0);
	assert rectOf(measureIn(node)) === "0,0,200,100", "after it: " + rectOf(measureIn(node));
}

test "a View's handle measures its laid-out frame on the Void host" {
	const vh = createVoidHost();
	const handles: ViewHandle[] = [];
	render(element(
		<View ref={(h: ViewHandle): void => { handles.push(h); }} style={{ width: 200, height: 100, paddingLeft: 10, paddingTop: 20 }}>
			<View ref={(h: ViewHandle): void => { handles.push(h); }} style={{ width: 30, height: 40 }} />
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	let got = "";
	handles[0].measure((x: number, y: number, width: number, height: number, pageX: number, pageY: number): void => {
		got += `${x},${y},${width},${height},${pageX},${pageY};`;
	});
	handles[0].measureLayout(handles[1], (left: number, top: number, width: number, height: number): void => {
		got += `${left},${top},${width},${height};`;
	});
	const r = handles[1].getBoundingClientRect();
	got += `${r.right},${r.bottom}`;
	assert got === "10,20,30,40,10,20;10,20,30,40;200,100", got;
}

test "under a scaled parent, the Void host's window frame scales and its layout frame does not" {
	const vh = createVoidHost();
	const handles: ViewHandle[] = [];
	render(element(
		<View ref={(h: ViewHandle): void => { handles.push(h); }} style={{ width: 200, height: 100, paddingLeft: 10, paddingTop: 20 }}>
			<View ref={(h: ViewHandle): void => { handles.push(h); }} style={{ width: 30, height: 40 }} />
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	(handles[1].node as unknown as VoidNode).ref.setScale(2.0);
	let got = "";
	handles[0].measure((x: number, y: number, width: number, height: number, pageX: number, pageY: number): void => {
		got = `${x},${y},${width},${height},${pageX},${pageY};`;
	});
	handles[0].measureLayout(handles[1], (left: number, top: number, width: number, height: number): void => {
		got += `${left},${top},${width},${height}`;
	});
	assert got === "10,20,60,80,20,40;10,20,30,40", got;
}

test "the Void host lays out on the pixel grid of the scale it is given and follows a scale change" {
	const vh = createVoidHost();
	render(element(
		<View style={{ width: 100 }}>
			<View style={{ height: 17.5 }} />
			<View style={{ height: 17.5 }} />
			<View style={{ height: 17.5 }} />
			<View style={{ height: 17.5 }} />
		</View>
	), vh.host, vh.root);
	const column = vh.tree.childrenOf(vh.root as VoidNode)[0];
	const tops = (): string => vh.tree.childrenOf(column).map((n: VoidNode): string => `${n.ref.local().y}`).join(",");
	vh.layout(100.0, 100.0, 2.0);
	assert tops() === "0,17.5,35,52.5", "2x: " + tops();
	vh.layout(100.0, 100.0);
	assert tops() === "0,18,35,53", "no scale is whole points: " + tops();
	vh.layout(100.0, 100.0, 2.0);
	assert tops() === "0,17.5,35,52.5", "back at 2x: " + tops();
}

test "a frame whose tree has no layout change since the last layout runs no layout pass" {
	const vh = createVoidHost();
	const h = vh.host;
	const column = h.createElement("view");
	setStyle(h, column, { flexDirection: "column", width: 100 });
	const a = h.createElement("view") as VoidNode;
	setStyle(h, a, { height: 10 });
	const b = h.createElement("view") as VoidNode;
	setStyle(h, b, { height: 10 });
	h.append(column, a);
	h.append(column, b);
	h.append(vh.root, column);
	vh.layout(100.0, 100.0);
	assert b.ref.local().y === 10.0, `laid out: ${b.ref.local().y}`;
	a.flex = { height: 40 };
	vh.layout(100.0, 100.0);
	assert b.ref.local().y === 10.0, `a clean frame runs no pass: ${b.ref.local().y}`;
	setStyle(h, b, { height: 10, backgroundColor: "#ff0000" });
	vh.layout(100.0, 100.0);
	assert b.ref.local().y === 10.0, `a paint-only write runs no pass: ${b.ref.local().y}`;
	vh.layout(100.0, 101.0);
	assert b.ref.local().y === 40.0, `a new size relays out: ${b.ref.local().y}`;
	a.flex = { height: 5 };
	vh.layout(100.0, 101.0, 2.0);
	assert b.ref.local().y === 5.0, `a new scale relays out: ${b.ref.local().y}`;
	setStyle(h, a, { height: 20 });
	vh.layout(100.0, 101.0, 2.0);
	assert b.ref.local().y === 20.0, `a flex write relays out: ${b.ref.local().y}`;
	a.flex = { height: 30 };
	removeAttr(h, a, "focusable");
	vh.layout(100.0, 101.0, 2.0);
	assert b.ref.local().y === 30.0, `a removed attribute relays out: ${b.ref.local().y}`;
}

test "measuring a dirty tree relays it out at the scale it was last laid out at" {
	const vh = createVoidHost();
	render(element(
		<View style={{ width: 100 }}>
			<View style={{ height: 17.5 }} />
			<View style={{ height: 17.5 }} />
		</View>
	), vh.host, vh.root);
	const column = vh.tree.childrenOf(vh.root as VoidNode)[0];
	const second = vh.tree.childrenOf(column)[1];
	vh.layout(100.0, 100.0, 2.0);
	setStyle(vh.host, column, { width: 90 });
	const measure = measureInWindowOf(vh.host) as (node: HostNode) => Result<MeasureRect, MeasureError>;
	const got = measure(second);
	assert got.ok && got.value.y === 17.5, `2x half point kept: ${got.ok ? got.value.y : -1}`;
}

test "the Void host reads every CSS colour form RN's normalizeColor takes" {
	const cases: string[][] = [["#ff000080", "0.502"], ["#f008", "0.533"], ["rebeccapurple", "1.000"], ["hsla(0, 100%, 50%, 0.25)", "0.250"], ["rgba(0, 0, 0, 2)", "1.000"]];
	for (const pair of cases) {
		const c = parseColor(pair[0]);
		assert c !== null && c.a.toFixed(3) === pair[1], pair[0] + " alpha " + (c === null ? "none" : c.a.toString());
	}
	assert parseColor("#1g0000") === null, "a bad hex digit is no colour";
}
