// Neon Refresh in a Raiser guest: what a one-literal edit costs, split from a first mount.
// msc run --release bench/raiserRefresh/run.ms [panels] [depth] [rounds]
import { render, mockHost, mockNode, MockNode, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { createRoot } from "../../src/core/owner";
import { flush } from "../../src/core/runtime";
import { Dispose } from "../../src/core/types";
import { GuestProgram, GuestSlot, openGuest, saveGuest, loadSavedGuest, refreshSavedGuest, callGuest } from "../../src/platform/raiser/native";
import { writeFile, mkdir, realpath } from "std/fs";
import { argv } from "std/process";
import { unboxFloat, unboxInt } from "../../../recompiler/src/embed/index";

const DIR = "out/raiserRefreshBench";

function neonPath(rel: string): string { return `${realpath(".").split("\\").join("/")}/${rel}`; }

function written(path: string, text: string): void {
	const done = writeFile(path, text);
	if (!done.ok) { throw new Error(`${path}: ${done.error.message}`); }
}

function writeProject(appLabel: string, panelLabel: string, panels: int32, depth: int32): void {
	mkdir("out");
	mkdir(DIR);
	written(`${DIR}/build.ms`, `const config = { globalImports: [{ from: "${neonPath("src/converters")}", modulePass: "refreshPass" }], defines: { refresh: true } };\nexport default config;\n`);
	written(`${DIR}/app.ms`, `import { mountGuest } from "${neonPath("src/platform/raiser/guest")}";
import { onRefreshDone, RefreshDone } from "${neonPath("src/render/refresh")}";
import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text } from "${neonPath("src/components/primitives")}";
import { For } from "${neonPath("src/macros/ui/flow")}";
import { Panel } from "./panel";

export { raiserDispatch, raiserDispose } from "${neonPath("src/platform/raiser/guest")}";

let refreshMs: number = 0;
let refreshed: int32 = 0;
onRefreshDone((r: RefreshDone): void => { refreshMs += r.ms; refreshed += r.summary.rebuilt + r.summary.remounted; });

export function takeRefreshMs(): number { const t = refreshMs; refreshMs = 0; return t; }
export function takeRefreshed(): int32 { const n = refreshed; refreshed = 0; return n; }

function ids(): number[] {
	const out: number[] = [];
	for (let i = 0; i < ${panels}; i += 1) { out.push(i as number); }
	return out;
}

function App(): NeonNode {
	return <View style={{ flexDirection: "column" }}>
		<Text>${appLabel}</Text>
		<For each={ids()}>{(i: number): NeonNode => <Panel index={i} depth={${depth}} />}</For>
	</View>;
}

export function app(root: int32): void {
	mountGuest(root, (): NeonNode => <App />);
}
`);
	written(`${DIR}/panel.ms`, `import { createSignal } from "${neonPath("src/core/signal")}";
import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text, Pressable } from "${neonPath("src/components/primitives")}";
import { NeonEvent } from "${neonPath("src/render/event")}";

function Leaf(props: { index: number; level: number }): NeonNode {
	const [n, setN] = createSignal<int32>(0);
	const bump: (e: NeonEvent) => void = (e: NeonEvent): void => { setN(n() + 1); };
	return <Pressable onPress={bump} style={{ padding: 2 }}>
		<Text>{\`\${props.index} \${props.level} \${n()}\`}</Text>
	</Pressable>;
}

function Level(props: { index: number; level: number }): NeonNode {
	if (props.level <= 0) { return <Leaf index={props.index} level={0} />; }
	return <View style={{ flexDirection: "row", gap: 2 }}>
		<Leaf index={props.index} level={props.level} />
		<Level index={props.index} level={props.level - 1} />
	</View>;
}

export function Panel(props: { index: number; depth: number }): NeonNode {
	return <View style={{ borderWidth: 1 }}>
		<Text>${panelLabel}</Text>
		<Level index={props.index} level={props.depth} />
	</View>;
}
`);
}

function bytesOf(editor: GuestProgram): Uint8Array {
	const saved = saveGuest(editor, `${DIR}/app.ms`);
	if (!saved.ok) { throw new Error(saved.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return saved.value;
}

function guestMs(p: GuestProgram): number {
	const got = callGuest(p, "takeRefreshMs", []);
	if (!got.ok) { throw new Error(`takeRefreshMs: ${got.error}`); }
	return unboxFloat(got.value.root);
}

function guestRefreshed(p: GuestProgram): int32 {
	const got = callGuest(p, "takeRefreshed", []);
	if (!got.ok) { throw new Error(`takeRefreshed: ${got.error}`); }
	return unboxInt(got.value.root) as int32;
}

function opened(): GuestProgram {
	const made = openGuest({ projectRoot: DIR, refresh: true });
	if (!made.ok) { throw new Error(made.error); }
	return made.value;
}

function count(n: MockNode): int32 {
	let total = 1 as int32;
	for (const c of n.children) { total += count(c); }
	return total;
}

function edit(phone: GuestProgram, editor: GuestProgram, what: string, appLabel: string, panelLabel: string, panels: int32, depth: int32): void {
	writeProject(appLabel, panelLabel, panels, depth);
	const t0 = performance.now();
	const bytes = bytesOf(editor);
	const t1 = performance.now();
	guestMs(phone);
	const swapped = refreshSavedGuest(phone, bytes);
	if (!swapped.ok) { throw new Error(swapped.error.map((d) => d.message).join("\n")); }
	flush();
	const t2 = performance.now();
	const inGuest = guestMs(phone);
	const instances = guestRefreshed(phone);
	console.log(`edit ${what}: compile ${(t1 - t0).toFixed(0)} ms · refreshSavedGuest ${(t2 - t1).toFixed(1)} ms · Neon Refresh ${inGuest.toFixed(1)} ms · instances ${instances}`);
}

function main(): void {
	const panels = argv.length > 1 ? parseInt(argv[1]) as int32 : 20;
	const depth = argv.length > 2 ? parseInt(argv[2]) as int32 : 6;
	const rounds = argv.length > 3 ? parseInt(argv[3]) as int32 : 3;
	writeProject("app v0", "panel v0", panels, depth);
	const editor = opened();
	const phone = opened();
	const first = loadSavedGuest(phone, bytesOf(editor));
	if (!first.ok) { throw new Error(first.error.map((d) => d.message).join("\n")); }
	const node = mockNode("root");
	const root = node as unknown as HostNode;
	const t0 = performance.now();
	const dispose = createRoot((d: Dispose): Dispose => {
		render(element(<GuestSlot program={phone} view="app" args={[]} />), mockHost(), root);
		return d;
	});
	flush();
	console.log(`first mount: ${(performance.now() - t0).toFixed(1)} ms · host nodes ${count(node)} · panels ${panels} depth ${depth}`);
	for (let r = 1; r <= rounds; r += 1) {
		edit(phone, editor, `app literal #${r}`, `app v${r}`, "panel v0", panels, depth);
	}
	for (let r = 1; r <= rounds; r += 1) {
		edit(phone, editor, `panel literal #${r}`, `app v${rounds}`, `panel v${r}`, panels, depth);
	}
	dispose();
}

main();
