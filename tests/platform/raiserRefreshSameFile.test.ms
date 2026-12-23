import { writeFile, mkdir, realpath } from "std/fs";
import { element } from "../../src/macros/ui/element";
import { HostNode, MockNode, mockNode, mockHost, render, mockToString, fireEventWith, fireTouch } from "../../src/render/host";
import { neonEvent, eventType } from "../../src/render/event";
import { flush } from "../../src/core/runtime";
import {
	GuestProgram, GuestSlot, openGuest, loadSavedGuest, refreshSavedGuest, saveGuest, closeGuest, callGuest, Diagnostic, unboxInt,
} from "../../src/platform/raiser/native";

const DIR = "out/raiserRefreshSameFile";
const errors: string[] = [];

function neonPath(rel: string): string { return `${realpath(".").split("\\").join("/")}/${rel}`; }

function written(path: string, text: string): void {
	const done = writeFile(path, text);
	if (!done.ok) { throw new Error(`${path}: ${done.error.message}`); }
}

interface Beside {
	word: string;
	helper: string;
	deep: string;
	unread: string;
}

const FIRST: Beside = { word: "word 1", helper: "helper 1", deep: "deep 1", unread: "unread 1" };

function writeApp(b: Beside): void {
	mkdir("out");
	mkdir(DIR);
	written(`${DIR}/build.ms`, `const config = { deps: { neon: "file:${neonPath("")}" }, globalImports: [{ from: "${neonPath("src/converters")}", modulePass: "refreshPass" }], defines: { refresh: true } };\nexport default config;\n`);
	written(`${DIR}/app.ms`, `import { mountGuest } from "${neonPath("src/platform/raiser/guest")}";
import { onRefreshDone, RefreshDone } from "${neonPath("src/render/refresh")}";
import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View } from "${neonPath("src/components/primitives")}";
import { Words, Bystander } from "./words";

export { raiserDispatch, raiserDispose } from "${neonPath("src/platform/raiser/guest")}";

let rebuilt: int32 = 0;
let remounted: int32 = 0;
onRefreshDone((r: RefreshDone): void => { rebuilt += r.summary.rebuilt; remounted += r.summary.remounted; });
export function takeRefreshed(): int32 { const n = rebuilt * 10 + remounted; rebuilt = 0; remounted = 0; return n; }

export function stage(root: int32): void {
	mountGuest(root, (): NeonNode => <View><Words /><Bystander /></View>);
}
`);
	written(`${DIR}/words.ms`, `import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text, Pressable } from "${neonPath("src/components/primitives")}";
import { createSignal } from "${neonPath("src/core/signal")}";

const WORD: string = "${b.word}";
const UNREAD: string = "${b.unread}";
const DEEP: string = "${b.deep}";

function below(): string { return DEEP; }
function helper(): string { return "${b.helper}"; }
export function unread(): string { return UNREAD; }

export function Words(): NeonNode {
	const [count, setCount] = createSignal<int32>(0);
	const mounted = below();
	return <View>
		<Pressable onPress={(): void => { setCount(count() + 1); }}><Text>{\`count \${count()}\`}</Text></Pressable>
		<Text>{WORD}</Text>
		<Text>{helper()}</Text>
		<Text>{mounted}</Text>
	</View>;
}

export function Bystander(): NeonNode {
	return <Text>bystander</Text>;
}
`);
}

function opened(): GuestProgram {
	const made = openGuest({ projectRoot: DIR, refresh: true });
	if (!made.ok) { throw new Error(made.error); }
	const p = made.value;
	p.onError = (message: string): void => { errors.push(message); };
	return p;
}

function messages(found: Diagnostic[]): string {
	return found.map((d: Diagnostic): string => `${d.file}:${d.line}: ${d.message}`).join("\n");
}

function bytes(editor: GuestProgram): Uint8Array {
	const saved = saveGuest(editor, `${DIR}/app.ms`);
	if (!saved.ok) { throw new Error(messages(saved.error)); }
	return saved.value;
}

function firstPressable(n: MockNode): MockNode | null {
	if (n.tag === "pressable") { return n; }
	for (const child of n.children) {
		const hit = firstPressable(child);
		if (hit !== null) { return hit; }
	}
	return null;
}

function press(root: MockNode): void {
	const node = firstPressable(root) as MockNode;
	fireTouch(node, "onTouchStart", 10, 10, performance.now());
	flush();
	fireTouch(node, "onTouchEnd", 10, 10, performance.now());
	flush();
	const click = neonEvent(eventType("onPress"));
	click.pointerOrigin = true;
	fireEventWith(node, "onPress", click);
	flush();
}

// Templates rebuilt and components remounted since the last call, as two digits.
function refreshed(p: GuestProgram): int32 {
	const got = callGuest(p, "takeRefreshed", []);
	if (!got.ok) { throw new Error(got.error); }
	return unboxInt(got.value.root) as int32;
}

test "an edit to what a component reads in its own file shows, with the component's state kept and its neighbour left alone" {
	writeApp(FIRST);
	const editor = opened();
	const shown = opened();
	const first = loadSavedGuest(shown, bytes(editor));
	assert first.ok, first.ok ? "" : messages(first.error);
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={shown} view="stage" />), mockHost(), root as unknown as HostNode);
	press(root);
	press(root);
	refreshed(shown);
	const edits: Beside[] = [
		{ ...FIRST, word: "word 2" },
		{ ...FIRST, word: "word 2", helper: "helper 2" },
		{ ...FIRST, word: "word 2", helper: "helper 2", deep: "deep 2" },
		{ ...FIRST, word: "word 2", helper: "helper 2", deep: "deep 2", unread: "unread 2" },
	];
	const said: string[] = [];
	for (const edit of edits) {
		writeApp(edit);
		const swapped = refreshSavedGuest(shown, bytes(editor));
		assert swapped.ok, swapped.ok ? "" : messages(swapped.error);
		const now = mockToString(root);
		const has = [edit.word, edit.helper, edit.deep, "count 2", "bystander"].map((s: string): string => now.includes(s) ? "+" : `-${s}`).join("");
		said.push(`${has}:${refreshed(shown)}`);
	}
	unmount();
	closeGuest(editor);
	closeGuest(shown);
	assert errors.length === 0, errors.join("\n");
	assert said.join(" ") === "+++++:10 +++++:10 +++++:1 +++++:0", said.join(" ");
}
