import { screen } from "../../style/styleBreakpointsTable";
import { View, Text, Pressable, ViewHandle } from "../../../src/components/primitives";
import { createSignal, Accessor } from "../../../src/core/signal";
import { flush } from "../../../src/core/runtime";
import { NeonNode, HostNode } from "../../../src/render/hostTypes";
import { MockNode, mockHost, mockNode, render, fireEvent } from "../../../src/render/host";
import { createComponent } from "../../../src/render/component";
import { hydrate } from "../../../src/render/hydrate";
import { Show, For } from "../../../src/macros/ui/flow";
import { onCleanup } from "../../../src/core/cleanup";
import { createStyles } from "../../../src/macros/ui/style";
import { Step, changed, factsOf, say, taken, traced } from "./record";
interface Nothing {}

export const hydrated: string[] = [];
function check(name: string, make: () => NeonNode, steps: Step[]): void { hydrated.push(name + " " + traced(make, steps, [])); }
let shown: string[] = [];
function mark(step: string, root: MockNode): void {
	const now = factsOf(root);
	hydrated.push("  " + step + ": " + taken().concat(changed(shown, now)).join(" "));
	shown = now;
}
const [n, setN] = createSignal<number>(1);
const [on, setOn] = createSignal<boolean>(true);
const [rows, setRows] = createSignal<string[]>(["a", "b"]);
function Leaf(p: { id: string }): NeonNode { onCleanup((): void => { say("gone " + p.id); }); return <Text nativeID={p.id}>{p.id}{n()}</Text>; }
function Page(): NeonNode {
	return <View nativeID="page" style={{ width: n(), height: 3 }}>
		<Text>Count: {n()} of {rows().length}</Text>
		{on() ? <Pressable onPress={() => { say("press"); setN(n() + 1); }} ref={(h: ViewHandle): void => { say("ref"); }}><Text>go</Text></Pressable> : <Text>off</Text>}
		<For each={rows()}>{(id: string): NeonNode => <View style={{ opacity: n() / 10 }}><Leaf id={id} /></View>}</For>
		<Show when={on()}><Leaf id="shown" /></Show>
		<View><View accessibilityLabel={"deep" + n().toString()} /><Leaf id="last" /></View>
		end
	</View>;
}
check("page", Page, [{ name: "n", run: (r) => { setN(4); } }, { name: "off", run: (r) => { setOn(false); } }, { name: "on", run: (r) => { setOn(true); } }, { name: "press", run: (r) => { fireEvent(r.children[0].children[1], "onPress"); } }]);
hydrated.push("a page taken over from the server");
setN(1); setOn(true); flush();
const root = mockNode("root");
const host = mockHost();
const first = render(createComponent((p: Nothing): NeonNode => <Page />, {}), host, root as unknown as HostNode, "");
const sent = root.children.slice(0, root.children.length);
first();
for (const x of sent) { host.insertBefore(root as unknown as HostNode, x as unknown as HostNode, null); }
const live = mockHost();
const el = live.createElement; const tx = live.createText;
live.createElement = (tag: string): HostNode => { say("NEW " + tag); return el(tag); };
live.createText = (t: string): HostNode => { say("NEW text " + t); return tx(t); };
mark("served", root);
const stop = hydrate(createComponent((p: Nothing): NeonNode => <Page />, {}), live, root as unknown as HostNode);
mark("hydrated", root);
setN(5);
flush();
mark("n", root);
setRows(["b", "c"]);
setOn(false);
flush();
mark("rows", root);
stop();
mark("end", root);
const sh = createStyles({ a: { padding: 1, height: 3, when: { [screen.wide]: { padding: 20 } } } });
check("platform and breakpoint blocks", () => <View style={[sh.a, { width: n() }]}><View style={sh.a} /><Text style={{ fontSize: n(), marginStart: 3, marginLeft: n() }}>x</Text></View>, [{ name: "n", run: (r) => { setN(6); } }]);
