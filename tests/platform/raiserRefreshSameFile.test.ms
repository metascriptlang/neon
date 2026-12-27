import { writeFile, mkdir, realpath } from "std/fs";
import { element } from "../../src/macros/ui/element";
import { HostNode, MockNode, mockNode, mockHost, render, mockToString, fireEventWith, fireTouch } from "../../src/render/host";
import { neonEvent, eventType } from "../../src/render/event";
import { flush } from "../../src/core/runtime";
import {
	GuestProgram, GuestSlot, openGuest, loadSavedGuest, refreshSavedGuest, saveGuest, closeGuest, callGuest, Diagnostic, unboxInt,
} from "../../src/platform/raiser/native";

const DIR = "out/raiserRefreshSameFile";
const SHOP = "out/raiserRefreshExports";
const HOOKS = "out/raiserRefreshHooks";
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

function writeProject(dir: string, imports: string, shown: string): void {
	mkdir("out");
	mkdir(dir);
	written(`${dir}/build.ms`, `const config = { deps: { neon: "file:${neonPath("")}" }, globalImports: [{ from: "${neonPath("src/converters")}", modulePass: "refreshPass" }], defines: { refresh: true } };\nexport default config;\n`);
	written(`${dir}/app.ms`, `import { mountGuest } from "${neonPath("src/platform/raiser/guest")}";
import { onRefreshDone, RefreshDone } from "${neonPath("src/render/refresh")}";
import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View } from "${neonPath("src/components/primitives")}";
${imports}

export { raiserDispatch, raiserDispose } from "${neonPath("src/platform/raiser/guest")}";

let rebuilt: int32 = 0;
let remounted: int32 = 0;
onRefreshDone((r: RefreshDone): void => { rebuilt += r.summary.rebuilt; remounted += r.summary.remounted; });
export function takeRefreshed(): int32 { const n = rebuilt * 10 + remounted; rebuilt = 0; remounted = 0; return n; }

export function stage(root: int32): void {
	mountGuest(root, (): NeonNode => <View>${shown}</View>);
}
`);
}

function writeApp(b: Beside): void {
	writeProject(DIR, `import { Words, Bystander } from "./words";`, "<Words /><Bystander />");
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

interface Shop {
	note: string;
	mark: string;
	cost: string;
	unit: string;
	sign: string;
	artFrom: string;
	rateFrom: string;
	added: string;
}

const SHOP_FIRST: Shop = { note: "note 1", mark: "mark 1", cost: "cost 1", unit: "unit 1", sign: "sign 1", artFrom: "one", rateFrom: "one", added: "" };

function writeShop(b: Shop): void {
	writeProject(SHOP, `import { Table } from "./table";`, "<Table />");
	for (const from of ["one", "two"]) {
		written(`${SHOP}/${from}.ms`, `export function art(): string { return "art ${from}"; }\nexport function rate(): string { return "rate ${from}"; }\n`);
	}
	written(`${SHOP}/table.ms`, `import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text } from "${neonPath("src/components/primitives")}";
import { Card, price } from "./card";

export function Table(): NeonNode {
	return <View><Card /><Text>{price()}</Text></View>;
}
`);
	written(`${SHOP}/card.ms`, `import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text } from "${neonPath("src/components/primitives")}";
import { art } from "./${b.artFrom}";
import { rate } from "./${b.rateFrom}";

const NOTE: string = "${b.note}";
const COST: string = "${b.cost}";
${b.added}
function unit(): string { return "${b.unit}"; }
function marked(this s: string): string { return s + " ${b.mark}"; }
function signed(this s: string): string { return s + " ${b.sign}"; }

export function price(): string { return COST.signed() + unit() + rate(); }

export function Card(): NeonNode {
	return <View><Text>{NOTE.marked()}</Text><Text>{art()}</Text></View>;
}
`);
}

function opened(dir: string = DIR): GuestProgram {
	const made = openGuest({ projectRoot: dir, refresh: true });
	if (!made.ok) { throw new Error(made.error); }
	const p = made.value;
	p.onError = (message: string): void => { errors.push(message); };
	return p;
}

function messages(found: Diagnostic[]): string {
	return found.map((d: Diagnostic): string => `${d.file}:${d.line}: ${d.message}`).join("\n");
}

function bytes(editor: GuestProgram, dir: string = DIR): Uint8Array {
	const saved = saveGuest(editor, `${dir}/app.ms`);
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

test "an edit in a component's file rebuilds the regions of another file only when what they can see of it changed" {
	writeShop(SHOP_FIRST);
	const editor = opened(SHOP);
	const shown = opened(SHOP);
	const first = loadSavedGuest(shown, bytes(editor, SHOP));
	assert first.ok, first.ok ? "" : messages(first.error);
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={shown} view="stage" />), mockHost(), root as unknown as HostNode);
	refreshed(shown);
	let shop = SHOP_FIRST;
	const said: string[] = [];
	const edit = (name: string, to: Shop, shows: string): void => {
		shop = to;
		writeShop(shop);
		const swapped = refreshSavedGuest(shown, bytes(editor, SHOP));
		if (!swapped.ok) { throw new Error(messages(swapped.error)); }
		said.push(`${name} ${mockToString(root).includes(shows) ? "shown" : `without ${shows}`} ${refreshed(shown)}`);
	};
	edit("unread constant added", { ...shop, added: `const ADDED: string = "added";` }, "note 1 mark 1");
	edit("constant of the component", { ...shop, note: "note 2" }, "note 2 mark 1");
	edit("import of the component", { ...shop, artFrom: "two" }, "art two");
	edit("extension of the component", { ...shop, mark: "mark 2" }, "note 2 mark 2");
	edit("constant of the export", { ...shop, cost: "cost 2" }, "cost 2 sign 1unit 1rate one");
	edit("function of the export", { ...shop, unit: "unit 2" }, "cost 2 sign 1unit 2rate one");
	edit("extension of the export", { ...shop, sign: "sign 2" }, "cost 2 sign 2unit 2rate one");
	edit("import of the export", { ...shop, rateFrom: "two" }, "cost 2 sign 2unit 2rate two");
	unmount();
	closeGuest(editor);
	closeGuest(shown);
	assert errors.length === 0, errors.join("\n");
	const want = [
		"unread constant added shown 0", "constant of the component shown 10", "import of the component shown 10", "extension of the component shown 10",
		"constant of the export shown 10", "function of the export shown 10", "extension of the export shown 10", "import of the export shown 10",
	];
	assert said.join("\n") === want.join("\n"), said.join("\n");
}

function writeHooks(place: string, tag: string): void {
	writeProject(HOOKS, `import { Table, Quiet } from "./table";`, "<Table /><Quiet />");
	written(`${HOOKS}/tag.ms`, `export function createTag(): () => string { return (): string => "${tag}"; }\n`);
	written(`${HOOKS}/places.ms`, `import { createTag } from "./tag";

export interface Places { says: () => string; }
export const QUIET: string = "quiet";

export function createPlaces(who: string): Places {
	const tag = createTag();
	return { says: (): string => \`\${who} ${place} \${tag()}\` };
}
`);
	written(`${HOOKS}/table.ms`, `import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text } from "${neonPath("src/components/primitives")}";
import { Places, QUIET, createPlaces } from "./places";

function placesByHelper(): Places { return createPlaces("helped"); }

export function Bystander(): NeonNode {
	return <Text>bystander</Text>;
}

export function Quiet(): NeonNode {
	const said = QUIET;
	return <Text>{said}</Text>;
}

export function Helped(): NeonNode {
	const places = placesByHelper();
	return <Text>{places.says()}</Text>;
}

export function Table(): NeonNode {
	const places = createPlaces("table");
	return <View><Text>{places.says()}</Text><Helped /><Bystander /></View>;
}
`);
}

test "an edit in a hook's file, or in the file of a hook it calls, runs the outermost component that calls it again, once, and none that reads something else there" {
	writeHooks("place 1", "tag 1");
	const editor = opened(HOOKS);
	const shown = opened(HOOKS);
	const first = loadSavedGuest(shown, bytes(editor, HOOKS));
	assert first.ok, first.ok ? "" : messages(first.error);
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={shown} view="stage" />), mockHost(), root as unknown as HostNode);
	refreshed(shown);
	const said: string[] = [];
	for (const [place, tag] of [["place 2", "tag 1"], ["place 2", "tag 2"]]) {
		writeHooks(place, tag);
		const swapped = refreshSavedGuest(shown, bytes(editor, HOOKS));
		assert swapped.ok, swapped.ok ? "" : messages(swapped.error);
		const now = mockToString(root);
		said.push(`${now.includes(`table ${place} ${tag}`)} ${now.includes(`helped ${place} ${tag}`)} ${refreshed(shown)}`);
	}
	unmount();
	closeGuest(editor);
	closeGuest(shown);
	assert errors.length === 0, errors.join("\n");
	assert said.join(", ") === "true true 1, true true 1", said.join(", ");
}
