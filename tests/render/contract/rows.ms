import { View, Text, Pressable, ViewHandle } from "../../../src/components/primitives";
import { createSignal, Accessor, accessor } from "../../../src/core/signal";
import { onCleanup } from "../../../src/core/cleanup";
import { createEffect } from "../../../src/core/effect";
import { NeonNode } from "../../../src/render/hostTypes";
import { NeonEvent } from "../../../src/render/event";
import { fireEvent, fireTouch, MockNode } from "../../../src/render/host";
import { Style } from "../../../src/render/style";
import { createStyles } from "../../../src/macros/ui/style";
import { Show, For } from "../../../src/macros/ui/flow";
import { Step, say, traced } from "./record";

export const rows: string[] = [];
function check(name: string, make: () => NeonNode, steps: Step[]): void { rows.push(name + " " + traced(make, steps, [])); }

const [n, setN] = createSignal<number>(1);
const [on, setOn] = createSignal<boolean>(true);
const [name, setName] = createSignal<string | null>(null);
const [ids, setIds] = createSignal<string[]>(["a", "b", "c"]);

const s = createStyles({
	card: { padding: 8, margin: 2 },
	btn: { padding: 4, variants: { tone: { calm: { backgroundColor: "blue" }, loud: { backgroundColor: "red", color: "white" } } } },
});

interface Extra { nativeID: Accessor<string>; accessibilityLabel: Accessor<string>; onLayout: (e: NeonEvent) => void; }
const extra: Extra = { nativeID: accessor((): string => "id" + n().toString()), accessibilityLabel: accessor((): string => "from spread"), onLayout: (e: NeonEvent): void => { say("spread layout"); } };
check("spread then written", () => <View {...extra} accessibilityLabel="mine" style={{ width: n() }}><View nativeID="before" {...extra} /></View>, [
	{ name: "n=2", run: (r) => { setN(2); } }, { name: "layout", run: (r) => { fireEvent(r.children[0], "onLayout"); fireEvent(r.children[0].children[0], "onLayout"); } }]);

check("sheets, variants and live layers", () => <View style={s.card}><View style={[s.card, { padding: n() }]} /><View style={[s.card, on() ? s.btn({ tone: "loud" }) : s.card]} /><Pressable style={s.btn({ tone: on() ? "loud" : "calm" })}><Text style={on() ? s.card : { fontSize: n() }}>t</Text></Pressable>
	<View style={{ padding: 1, paddingLeft: n(), width: on() ? 10 : null }} /><View style={{ ...(s.card as Style), padding: n() }} /></View>, [
	{ name: "n=3", run: (r) => { setN(3); } }, { name: "off", run: (r) => { setOn(false); } }, { name: "on", run: (r) => { setOn(true); } }]);

function Item(p: { id: string; children?: NeonNode | null }): NeonNode { onCleanup((): void => { say("row gone " + p.id); }); return <View nativeID={p.id}>{p.children}</View>; }
function List(): NeonNode {
	return <View>
		<Text>head</Text>
		<For each={ids()}>{(id: string, i: Accessor<number>): NeonNode => <Pressable accessibilityLabel={id + i().toString()} onPress={() => { say("press " + id); setIds(ids().filter((x: string) => x !== id)); }} style={[s.card, { opacity: i() === 0 ? 1 : 0.5 }]}>
			<Item id={id}><Text>{id} at {i()}</Text></Item>
			{on() ? <Text accessibilityState={{ selected: i() === 0 }}>first</Text> : <View />}
		</Pressable>}</For>
		tail {n()}
	</View>;
}
check("rows", List, [{ name: "reorder", run: (r) => { setIds(["c", "a", "d", "b"]); } }, { name: "off", run: (r) => { setOn(false); } },
	{ name: "press", run: (r) => { fireEvent(r.children[0].children[1], "onPress"); } }, { name: "empty", run: (r) => { setIds([]); } }, { name: "again", run: (r) => { setIds(["z"]); setOn(true); } }]);

let kept: ViewHandle | null = null;
function count(h: ViewHandle): string { return (h.node as unknown as MockNode).children.length.toString(); }
check("refs", () => <View ref={(h: ViewHandle): void => { say("outer kids " + count(h)); }}>
	<View ref={(h: ViewHandle): void => { kept = h; say("first kids " + count(h)); onCleanup((): void => { say("ref cleanup"); }); }} nativeID="one"><Text>a</Text></View>
	<Text ref={(h: ViewHandle): void => { say("sibling set " + (kept !== null).toString()); }}>b</Text>
	{on() ? <View ref={(h: ViewHandle): void => { say("branch " + count(h)); }} /> : null}
</View>, [{ name: "off", run: (r) => { setOn(false); } }, { name: "on", run: (r) => { setOn(true); } }]);

interface Opt { press?: ((e: NeonEvent) => void) | null; label?: string | null; }
function Button(p: Opt): NeonNode {
	return <Pressable onPress={p.press} onLayout={p.press !== null ? p.press : null} accessibilityLabel={p.label ?? "none"}><Text>{name() ?? "nobody"}</Text><Text>{p.label ?? ""}</Text></Pressable>;
}
check("nullable", () => <View><Button /><Button label="L" press={(e: NeonEvent): void => { say("pressed"); }} /></View>, [
	{ name: "fire", run: (r) => { for (const b of r.children[0].children) { fireEvent(b, "onPress"); fireEvent(b, "onLayout"); } } }, { name: "name", run: (r) => { setName("Ann"); } }]);

function Panel(): NeonNode {
	createEffect((p: number | null): number => n(), (v: number, p: number | null) => { say("panel effect " + v.toString()); return null; });
	const kept: NeonNode = <View onLayout={(e: NeonEvent): void => { say("kept layout"); }} style={{ width: n() }}><Text>{n()}</Text></View>;
	return <View><Show when={on()} fallback={<After id="off" />}>{kept}</Show><After id="always" /></View>;
}
function After(p: { id: string }): NeonNode { onCleanup((): void => { say("after gone " + p.id); }); return <Text style={{ width: n(), color: "red" }}>{p.id}</Text>; }
check("kept node", Panel, [{ name: "off", run: (r) => { setOn(false); } }, { name: "n", run: (r) => { setN(9); } }, { name: "on", run: (r) => { setOn(true); } }, { name: "layout", run: (r) => { fireEvent(r.children[0].children[0], "onLayout"); } }]);

check("nested press", () => <Pressable onPress={() => { say("outer"); }} onPressIn={() => { say("outer in"); }}><View onTouchStart={() => { say("view touch"); }} onPointerDown={() => { say("view down"); }}><Pressable onPress={() => { say("inner"); }} onPressIn={() => { say("inner in"); }} onLongPress={() => { say("long"); }}><Text onAccessibilityAction={() => { say("act"); }}>x</Text></Pressable></View></Pressable>, [
	{ name: "touch inner", run: (r) => { const inner = r.children[0].children[0].children[0]; fireTouch(inner, "onTouchStart", 1, 1, 1000); fireTouch(inner, "onTouchEnd", 1, 1, 1010); fireEvent(inner, "onPress"); } },
	{ name: "press outer", run: (r) => { fireEvent(r.children[0], "onPress"); } }]);
