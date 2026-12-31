// A style field that is no signal is read again whenever a live one beside it moves, and only the fields that changed are
// written.
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { Style, StyleValue } from "../../src/render/style";
import { render, mockHost, mockNode, HostNode, NeonNode } from "../../src/render/host";
import { styleToCss } from "../../src/render/css";
import { GridTemplate } from "../../../yoga/src/style";
import { createSignal, Accessor } from "../../src/core/signal";
import { createAsyncMemo } from "../../src/core/memo";
import { Loading } from "../../src/macros/ui/flow";
import { Gate, gated, release } from "../core/asyncClock";

class Pane { left: number = 0; ink: string = "a"; get wide(): number { return this.left * 2; } }
class Holder { read: Accessor<number>; constructor(read: Accessor<number>) { this.read = read; } }

// The left and color before and after `change` and one move of the live field, and what the host was asked to write.
function moved(make: (tick: Accessor<number>) => NeonNode, change: () => void, whole: boolean = false): string {
	const [tick, setTick] = createSignal<number>(0);
	const host = mockHost();
	const calls: string[] = [];
	const setStyle = host.features.setStyle!;
	const setProp = host.features.setStyleProp!;
	host.features.setStyle = (n: HostNode, s: Style): void => { calls.push("style"); setStyle(n, s); };
	host.features.setStyleProp = whole ? null : (n: HostNode, name: string, v: StyleValue): void => { calls.push(name); setProp(n, name, v); };
	const root = mockNode("root");
	const dispose = render(make(tick), host, root as unknown as HostNode);
	const read = (): string => { const s = root.children[0].style as Style; return `${s.left ?? ""}/${s.color ?? ""}`; };
	const before = read();
	calls.length = 0;
	change();
	setTick(1);
	flush();
	const out = `${before} ${read()} ${calls.join(",")}`;
	dispose();
	return out;
}

test "a plain field beside a live one is never left behind" {
	const [a, setA] = createSignal<number>(1);
	const [b, setB] = createSignal<number>(2);
	const pane = new Pane();
	const bump = (): void => { pane.left = 40; pane.ink = "b"; };
	const list: Accessor<number>[] = [a, b];
	let slot = 0;
	const holder = new Holder(a);
	let cur: Accessor<number> = a;
	const out = [
		moved((t) => <view style={{ zIndex: t(), left: pane.left, color: pane.ink }} />, bump),
		moved((t) => <view style={{ zIndex: t(), left: pane.wide / 2 }} />, (): void => { pane.left = 8; }),
		moved((t) => <view style={{ zIndex: t(), left: list[slot]() }} />, (): void => { slot = 1; }),
		moved((t) => <View style={{ zIndex: t(), left: list[slot] }} />, (): void => { slot = 0; }),
		moved((t) => <view style={{ zIndex: t(), left: holder.read() }} />, (): void => { holder.read = b; }),
		moved((t) => <View style={{ zIndex: t(), left: cur() }} />, (): void => { cur = b; }),
		moved((t) => <view style={{ zIndex: t(), left: cur }} />, (): void => { cur = a; }),
	];
	assert out.join("|") === "0/a 40/b zIndex,left,color|40/ 8/ zIndex,left|1/ 2/ zIndex,left|2/ 1/ zIndex,left|1/ 2/ zIndex,left|1/ 2/ zIndex,left|2/ 1/ zIndex,left", out.join("|");
}

test "a field that did not change is not written" {
	const theme = { ink: "#fff" };
	const [x, setX] = createSignal<number>(3);
	const still = (): void => {};
	const out = [
		moved((t) => <view style={{ zIndex: t(), color: theme.ink }} />, still),
		moved((t) => <View style={{ zIndex: t(), left: Math.round(x()) }} />, still),
		moved((t) => <View style={{ zIndex: t(), color: "red", left: x() }} />, still),
		moved((t) => <View style={{ zIndex: t(), color: theme.ink }} />, still, true),
	];
	assert out.join("|") === "/#fff /#fff zIndex|3/ 3/ zIndex|3/red 3/red zIndex|/#fff /#fff style", out.join("|");
}

const columns = (wide: number): GridTemplate => ({ tracks: [{ size: { kind: "fr", value: wide as float32 }, max: null }], repeat: null, repeatStart: null, repeatCount: null });

test "a live grid template follows its signal, beside a live field and on its own" {
	const [wide, setWide] = createSignal<number>(1);
	const root = mockNode("root");
	const dispose = render(<view style={{ width: wide(), gridTemplateColumns: columns(wide()) }}><View style={{ gridTemplateColumns: columns(wide()) }} /></view>, mockHost(), root as unknown as HostNode);
	setWide(3);
	flush();
	const outer = root.children[0];
	const out = styleToCss(outer.style as Style) + styleToCss(outer.children[0].style as Style);
	dispose();
	assert out === "grid-template-columns:3fr;width:3px;grid-template-columns:3fr;", out;
}

function ByProps(props: { wide: Accessor<string>; order: Accessor<number> }): NeonNode { return <View style={{ color: props.wide(), zIndex: props.order(), left: 3 }} />; }

test "a field that loads again keeps its value and the ones beside it move at once, for a signal of the module and of a prop" {
	const gate = new Gate();
	const [key, setKey] = createSignal<string>("a");
	const [order, setOrder] = createSignal<number>(1);
	const root = mockNode("root");
	const Page = (): NeonNode => {
		const wide = createAsyncMemo((p: string | null): Promise<string> => gated(gate, "ink" + key()));
		return <view><View style={{ color: wide(), zIndex: order(), left: 3 }} /><ByProps wide={wide()} order={order()} /></view>;
	};
	const dispose = render(<Loading fallback={<b />}><Page /></Loading>, mockHost(), root as unknown as HostNode);
	await release(gate);
	flush();
	const read = (): string => root.children[0].children.map((n): string => styleToCss(n.style as Style)).join(" ");
	const settled = read();
	gate.open = false;
	setKey("b");
	flush();
	setOrder(2);
	flush();
	const loading = read();
	await release(gate);
	flush();
	const done = read();
	dispose();
	const each = (ink: string, z: string): string => { const one = `left:3px;color:${ink};z-index:${z};`; return one + " " + one; };
	assert settled === each("inka", "1") && loading === each("inka", "2") && done === each("inkb", "2"), settled + "|" + loading + "|" + done;
}

test "live fields that move together reach a host without a write of one field as one write" {
	const out = moved((t) => <View style={{ zIndex: t(), left: t(), top: t(), width: t() }} />, (): void => {}, true);
	assert out === "0/ 1/ style", out;
}
