import { View, Text, Pressable } from "../../../src/components/primitives";
import { createSignal, Accessor } from "../../../src/core/signal";
import { createAsyncMemo } from "../../../src/core/memo";
import { onCleanup } from "../../../src/core/cleanup";
import { flush } from "../../../src/core/runtime";
import { NeonNode, HostNode } from "../../../src/render/hostTypes";
import { MockNode, mockHost, mockNode, render } from "../../../src/render/host";
import { createComponent } from "../../../src/render/component";
import { Loading, Errored } from "../../../src/macros/ui/flow";
import { Gate, gated, release } from "../../core/asyncClock";
import { changed, factsOf, say, taken } from "./record";
interface Nothing {}

const lines: string[] = [];
let shown: string[] = [];
function begin(name: string): void { taken(); shown = []; lines.push(name); }
function mark(step: string, root: MockNode): void {
	const now = factsOf(root);
	lines.push("  " + step + ": " + taken().concat(changed(shown, now)).join(" "));
	shown = now;
}

function Kid(p: { id: string }): NeonNode { say("body " + p.id); onCleanup((): void => { say("gone " + p.id); }); return <Text>{p.id}</Text>; }
function seen(id: string, v: number): number { say("eval " + id + " " + v.toString()); return v; }

async function twoFields(): Promise<void> {
	begin("two pending fields in one style");
	let ga = new Gate(); let gb = new Gate();
	const [id, setId] = createSignal<int32>(10);
	const [plain, setPlain] = createSignal<number>(1);
	const root = mockNode("root");
	const dispose = render(createComponent((p: Nothing): NeonNode => {
		const a = createAsyncMemo((q: int32 | null): Promise<int32> => gated(ga, id()));
		const b = createAsyncMemo((q: int32 | null): Promise<int32> => gated(gb, id() * 2));
		return <View><Loading fallback={<Text>wait</Text>}>
			<View style={{ width: seen("w", a()), height: seen("h", b()), opacity: plain() }} accessibilityLabel={"a" + a().toString()}><Kid id="in" /><Pressable accessibilityLabel={"b" + b().toString()} onPress={() => {}}><Text>{plain()}</Text></Pressable></View>
		</Loading><Kid id="beside" /></View>;
	}, {}), mockHost(), root as unknown as HostNode);
	mark("mounted", root);
	await release(ga); flush(); mark("a landed", root);
	await release(gb); flush(); mark("b landed", root);
	ga = new Gate(); gb = new Gate();
	setId(20); flush(); mark("refetch", root);
	setPlain(2); flush(); mark("plain moved", root);
	await release(ga); flush(); mark("a landed", root);
	await release(gb); flush(); mark("b landed", root);
	dispose(); mark("end", root);
}
async function rejected(): Promise<void> {
	begin("a pending prop that rejects");
	const g = new Gate();
	const [plain, setPlain] = createSignal<number>(1);
	const root = mockNode("root");
	const dispose = render(createComponent((p: Nothing): NeonNode => {
		const a = createAsyncMemo(async (q: int32 | null): Promise<int32> => { const v = await gated(g, 3); if (v === 3) { throw new Error("no luck"); } return v; });
		return <Errored fallback={(e, reset) => <Text>{e().message}</Text>}><Loading fallback={<Text>wait</Text>}>
			<View style={{ width: a(), opacity: plain() }}><Kid id="in" /><View accessibilityLabel={"b" + a().toString()} /></View>
		</Loading></Errored>;
	}, {}), mockHost(), root as unknown as HostNode);
	mark("mounted", root);
	await release(g); flush(); mark("landed", root);
	setPlain(5); flush(); mark("plain", root);
	dispose(); mark("end", root);
}
async function noBoundary(): Promise<void> {
	begin("pending with no Loading");
	const g = new Gate();
	const [plain, setPlain] = createSignal<number>(1);
	const root = mockNode("root");
	const dispose = render(createComponent((p: Nothing): NeonNode => {
		const a = createAsyncMemo((q: int32 | null): Promise<int32> => gated(g, 3));
		return <View style={{ width: a(), opacity: plain(), height: 4 }}><Kid id="in" /><Text>{plain()}</Text></View>;
	}, {}), mockHost(), root as unknown as HostNode);
	mark("mounted", root);
	setPlain(5); flush(); mark("plain", root);
	await release(g); flush(); mark("landed", root);
	dispose(); mark("end", root);
}

export async function pendingLines(): Promise<string[]> {
	await twoFields();
	await rejected();
	await noBoundary();
	return lines;
}
