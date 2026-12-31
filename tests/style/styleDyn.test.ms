// Reactive style fields (docs/STYLE.md §6, S4a): a style field whose expression
// is reactive becomes ONE effect updating exactly that property through
// HostFeatures.setStyleProp; the remaining fields are written once at mount. No
// whole-style re-apply, no re-render — the Solid model, per-property.

import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Style, StyleValue } from "../../src/render/style";
import { render, mockHost, mockNode, HostNode, NeonNode } from "../../src/render/host";
import { createSignal } from "../../src/core/signal";
import { setStylePropOf } from "../../src/render/hostStyle";

test "a dynamic style field tracks its signal" {
	const [w, setW] = createSignal(20);
	const vnode = element(<div style={{ width: w(), backgroundColor: "red" }}></div>);
	const host = mockHost();
	const root = mockNode("root");
	render(vnode, host, root as unknown as HostNode);
	const div = root.children[0];
	const st0 = div.style as Style;
	assert st0.width === 20, "initial signal value applied";
	assert st0.backgroundColor === "red", "static field applied alongside";
	setW(35);
	flush();
	const st1 = div.style as Style;
	assert st1.width === 35, "signal change lands on the property";
	assert st1.backgroundColor === "red", "static field untouched by the update";
}

test "a derived style expression is reactive too" {
	const [n, setN] = createSignal(1);
	const vnode = element(<div style={{ height: n() * 10 }}></div>);
	const host = mockHost();
	const root = mockNode("root");
	render(vnode, host, root as unknown as HostNode);
	const div = root.children[0];
	assert (div.style as Style).height === 10, "derived initial value";
	setN(4);
	flush();
	assert (div.style as Style).height === 40, "derived update";
}

test "an all-static style object still lands as one constant" {
	const vnode = element(<div style={{ width: 200, height: 120 }}></div>);
	const host = mockHost();
	const styleWrites: number[] = [0];
	const propWrites: number[] = [0];
	const setStyle = host.features.setStyle!;
	host.features.setStyle = (node: HostNode, style: Style): void => { styleWrites[0] = styleWrites[0] + 1; setStyle(node, style); };
	host.features.setStyleProp = (node: HostNode, name: string, value: StyleValue): void => { propWrites[0] = propWrites[0] + 1; };
	const root = mockNode("root");
	render(vnode, host, root as unknown as HostNode);
	assert styleWrites[0] === 1, "one whole-style write, got " + styleWrites[0].toString();
	assert propWrites[0] === 0, "no per-property binding for a static object, got " + propWrites[0].toString();
	const st = root.children[0].style as Style;
	assert st.width === 200, "static width";
	assert st.height === 120, "static height";
}

test "an identical signal value is not re-written to the host" {
	const [w, setW] = createSignal(20);
	const vnode = element(<div style={{ width: w() }}></div>);
	const host = mockHost();
	const root = mockNode("root");
	render(vnode, host, root as unknown as HostNode);
	const div = root.children[0];
	const before = div.style;
	setW(20);
	flush();
	assert div.style === before, "same value writes nothing";
	assert (div.style as Style).width === 20, "value intact";
}

class Pane {
	left: number = 0;
	open: boolean = false;
}

function shownStyle(vnode: NeonNode): () => Style {
	const root = mockNode("root");
	render(vnode, mockHost(), root as unknown as HostNode);
	return (): Style => root.children[0].style as Style;
}

test "a plain field beside a live one is read again when the live one changes" {
	const pane = new Pane();
	let zoom = 1;
	const [tick, setTick] = createSignal<int32>(0);
	const style = shownStyle(<view style={{ zIndex: tick(), left: pane.left, height: 10 * zoom, opacity: pane.open ? 1 : 0 }} />);
	assert style().left === 0 && style().height === 10 && style().opacity === 0, "mounted";
	pane.left = 40;
	pane.open = true;
	zoom = 2;
	setTick(1);
	flush();
	assert style().zIndex === 1, "the live field follows";
	assert style().left === 40 && style().height === 20 && style().opacity === 1, "the plain fields are read with it";
}

test "a plain value read inside a call, or beside another live field's own read, is read again too" {
	const pane = new Pane();
	const [tick, setTick] = createSignal<int32>(0);
	const [on, setOn] = createSignal(true);
	const place = (): number => pane.left;
	const called = shownStyle(<view style={{ zIndex: tick(), left: place() }} />);
	const mixed = shownStyle(<view style={{ zIndex: tick(), left: on() ? pane.left : 1 }} />);
	pane.left = 40;
	setTick(1);
	flush();
	assert called().left === 40, "through a call";
	assert mixed().left === 40, "beside a read of its own";
	setOn(false);
	flush();
	assert mixed().left === 1 && mixed().zIndex === 1, "its own signal still moves it";
}

test "constants and signal reads keep one binding per field, so a change writes its own field alone" {
	const pad = 8;
	const [w, setW] = createSignal(20);
	const [h, setH] = createSignal(5);
	const host = mockHost();
	const whole: number[] = [0];
	const single: string[] = [];
	const setStyle = host.features.setStyle!;
	host.features.setStyle = (node: HostNode, style: Style): void => { whole[0] = whole[0] + 1; setStyle(node, style); };
	const setProp = setStylePropOf(host)!;
	host.features.setStyleProp = (node: HostNode, name: string, value: StyleValue): void => { single.push(name); setProp(node, name, value); };
	const root = mockNode("root");
	render(<view style={{ width: w(), height: h() * 2 + pad, padding: pad, left: -4, flexDirection: "row" }} />, host, root as unknown as HostNode);
	single.length = 0;
	setH(6);
	flush();
	assert single.join(",") === "height", "wrote " + single.join(",");
	assert whole[0] === 1, "whole-style writes " + whole[0].toString();
	assert (root.children[0].style as Style).height === 20;
}
