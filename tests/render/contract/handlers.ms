import { View, Text, Pressable } from "../../../src/components/primitives";
import { createSignal, Accessor, accessor } from "../../../src/core/signal";
import { onCleanup } from "../../../src/core/cleanup";
import { NeonNode } from "../../../src/render/hostTypes";
import { NeonEvent } from "../../../src/render/event";
import { MockNode, fireEvent, fireTouch } from "../../../src/render/host";
import { createContext, useContext } from "../../../src/render/context";
import { Errored } from "../../../src/macros/ui/flow";
import { Step, say, traced } from "./record";

export const handlers: string[] = [];
function check(name: string, make: () => NeonNode, steps: Step[]): void { handlers.push(name + " " + traced(make, steps, [])); }

const [n, setN] = createSignal<number>(1);
const [on, setOn] = createSignal<boolean>(true);

class Grid { columns: number = 2; offset: number = 0; }
const grid = new Grid();
function Board(): NeonNode {
	return <View style={{ width: n() * 10, height: grid.columns * 100 }} accessibilityLabel={"cols"}>
		<Text>{n()}</Text>
	</View>;
}
check("plain field beside a signal", Board, [{ name: "columns=5 then n=2", run: (r) => { grid.columns = 5; setN(2); } }]);

function pressInsideLabel(v: string): string { return "in " + v; }
check("user function names", () => <View><Text>{(pressInsideLabel("a") as string)}</Text></View>, []);

interface Config { onLayout: (e: NeonEvent) => void; label: string; }
function Late(): NeonNode {
	const cfg: Config = { onLayout: (e: NeonEvent): void => { say("first"); }, label: "one" };
	const box: NeonNode = <View onLayout={cfg.onLayout} accessibilityLabel={cfg.label} />;
	cfg.onLayout = (e: NeonEvent): void => { say("second"); };
	cfg.label = "two";
	return box;
}
check("config changed after the tag", Late, [{ name: "layout", run: (r) => { fireEvent(r.children[0], "onLayout"); } }]);

function Param(tap: (e: NeonEvent) => void): NeonNode {
	const box: NeonNode = <View onLayout={tap} />;
	tap = (e: NeonEvent): void => { say("param second"); };
	return box;
}
check("parameter reassigned after the tag", () => Param((e: NeonEvent): void => { say("param first"); }), [{ name: "layout", run: (r) => { fireEvent(r.children[0], "onLayout"); } }]);

const Box = View;
function Shadow(p: { x: string }): NeonNode {
	const Text = (q: { children: NeonNode }): NeonNode => <Pressable accessibilityLabel="mine">{q.children}</Pressable>;
	return <Box accessibilityLabel={p.x}><Text><View /></Text></Box>;
}
check("shadowed Text", () => <Shadow x="s" />, []);

interface Theme { accent: Accessor<string>; gap: number; }
const ThemeCtx = createContext<Theme>({ accent: accessor((): string => "none"), gap: 0 });
function Themed(): NeonNode {
	return <View accessibilityLabel={useContext(ThemeCtx).accent()} style={{ color: useContext(ThemeCtx).accent(), padding: useContext(ThemeCtx).gap }}>
		<Pressable accessibilityLabel={useContext(ThemeCtx).accent()} style={{ gap: useContext(ThemeCtx).gap }}><Text style={{ color: useContext(ThemeCtx).accent() }}>x</Text></Pressable>
	</View>;
}
const [accent, setAccent] = createSignal<string>("red");
check("context in props", () => ThemeCtx.provider({ value: accessor((): Theme => ({ accent, gap: 4 })), children: <Themed /> }), [{ name: "blue", run: (r) => { setAccent("blue"); } }]);

function followed(id: string, v: number): number { say("follow " + id + " " + v.toString()); onCleanup((): void => { say("unfollow " + id); }); return v; }
check("cleanups inside style fields", () => <View style={{ width: followed("w", n()), height: followed("h", n() * 2), opacity: followed("o", on() ? 1 : 0) }} accessibilityLabel={followed("label", n()).toString()}><Text>{followed("kid", n())}</Text></View>, [
	{ name: "n=7", run: (r) => { setN(7); } }, { name: "off", run: (r) => { setOn(false); } }, { name: "on", run: (r) => { setOn(true); } }]);

function risky(v: number): number { if (v > 8) { throw new Error("too wide " + v.toString()); } return v; }
function Kid(p: { id: string }): NeonNode { onCleanup((): void => { say("gone " + p.id); }); return <Text accessibilityLabel={p.id}>{p.id}</Text>; }
check("throwing field in Errored", () => <View><Errored fallback={(e, reset) => <Text>{"caught " + e().message}</Text>}>
	<View style={{ width: risky(n()), height: n() }}><Kid id="a" /><Pressable accessibilityLabel={risky(n()).toString()}><Kid id="b" /></Pressable></View>
</Errored><Kid id="c" /></View>, [{ name: "n=9", run: (r) => { setN(9); } }]);
check("throwing at mount without a boundary", () => <View><Kid id="a" /><View accessibilityLabel={risky(n()).toString()}><Kid id="b" /></View></View>, []);

let opened = 0;
function Guarded(p: { id: string }): NeonNode {
	opened += 1;
	say("body " + p.id);
	onCleanup((): void => { say("closed " + p.id); });
	if (p.id === "") { throw new Error("no id"); }
	return <View accessibilityLabel={p.id}><Text>{opened}</Text></View>;
}
check("a component with a body", () => <View><Guarded id="x" /></View>, []);
check("a component whose body throws", () => <View><Guarded id="" /></View>, []);

let at = 1000;
function touched(node: MockNode, name: string, x: number): void {
	at += 10;
	fireTouch(node, name, x, 1, at);
}
const [claims, setClaims] = createSignal<boolean>(false);
const [yields, setYields] = createSignal<boolean>(true);
function Responder(p: { id: string; claimsMove: boolean; children?: NeonNode | null }): NeonNode {
	const id = p.id;
	return <View nativeID={id} onStartShouldSetResponderCapture={(e: NeonEvent): boolean => { say(id + "-start-capture"); return false; }}
		onStartShouldSetResponder={(e: NeonEvent): boolean => { say(id + "-start"); return true; }}
		onMoveShouldSetResponderCapture={(e: NeonEvent): boolean => { say(id + "-move-capture"); return false; }}
		onMoveShouldSetResponder={(e: NeonEvent): boolean => { say(id + "-move"); return p.claimsMove && claims(); }}
		onResponderGrant={(e: NeonEvent): boolean => { say(id + "-grant"); return false; }}
		onResponderReject={(e: NeonEvent): void => { say(id + "-reject"); }}
		onResponderStart={(e: NeonEvent): void => { say(id + "-began"); }}
		onResponderMove={(e: NeonEvent): void => { say(id + "-moved"); }}
		onResponderEnd={(e: NeonEvent): void => { say(id + "-ended"); }}
		onResponderRelease={(e: NeonEvent): void => { say(id + "-release"); }}
		onResponderTerminate={(e: NeonEvent): void => { say(id + "-terminate"); }}
		onResponderTerminationRequest={(e: NeonEvent): boolean => { say(id + "-asked"); return yields(); }}
		onTouchStart={(e: NeonEvent): void => { say(id + "-touch"); }}>{p.children}</View>;
}
function gesture(root: MockNode): void {
	const inner = root.children[0].children[0];
	touched(inner, "onTouchStart", 1);
	touched(inner, "onTouchMove", 5);
	touched(inner, "onTouchMove", 9);
	touched(inner, "onTouchEnd", 9);
}
check("responders", () => <Responder id="outer" claimsMove={true}><Responder id="inner" claimsMove={false} /></Responder>, [
	{ name: "held by the inner", run: gesture },
	{ name: "the outer claims moves", run: (r) => { setClaims(true); } },
	{ name: "taken by the outer", run: gesture },
	{ name: "the inner keeps it", run: (r) => { setYields(false); } },
	{ name: "refused by the inner", run: gesture },
]);
