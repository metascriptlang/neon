import { render, mockHost, mockNode, mockToString, fireEventWith, HostNode, MockNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { mkdir, realpath } from "std/fs";
import { GuestProgram, GuestSlot, openGuest, compileGuest, openGuestCompiler, callGuest, closeGuest, saveGuest, loadSavedGuest, reloadSavedGuest, refreshSavedGuest, shareSavedGuest, unboxInt, Diagnostic } from "../../src/platform/raiser/native";
import { saveProgram } from "msc/embed/index";
import { Host } from "../../src/render/hostTypes";
import { neonEvent, eventType } from "../../src/render/event";
import { errors, find, tap, written, messages } from "./guestRig";

// A guest project of its own, built with Neon Refresh's module pass under -d:refresh, as a phone preview's app is.
const HOT_DIR = "out/raiserHot";

function neonPath(rel: string): string { return `${realpath(".").split("\\").join("/")}/${rel}`; }

let refreshInBuild = true;

function writeHot(label: string, boxFields: string, setup: string = "", inside: string = ""): void {
	mkdir("out");
	mkdir(HOT_DIR);
	written(`${HOT_DIR}/build.ms`, refreshInBuild
		? `const config = { deps: { neon: "file:${neonPath("")}" }, globalImports: [{ from: "${neonPath("src/converters")}", modulePass: "refreshPass" }], defines: { refresh: true } };\nexport default config;\n`
		: `const config = { deps: { neon: "file:${neonPath("")}" } };\nexport default config;\n`);
	written(`${HOT_DIR}/app.ms`, `import { mountGuest } from "${neonPath("src/platform/raiser/guest")}";
import { createSignal } from "${neonPath("src/core/signal")}";
import { NeonEvent } from "${neonPath("src/render/event")}";
import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text, Pressable } from "${neonPath("src/components/primitives")}";
import { Counter, boxed } from "./view";

export { raiserDispatch, raiserDispose } from "${neonPath("src/platform/raiser/guest")}";

function Shell(): NeonNode {
	const [n, setN] = createSignal<int32>(0);
	const bump: (e: NeonEvent) => void = (e: NeonEvent): void => { setN(n() + 1); };
	return <Pressable onPress={bump}><Text>{\`shell \${n()}\`}</Text></Pressable>;
}

export function counter(root: int32): void {
	mountGuest(root, (): NeonNode => <View><Counter /><Shell /></View>);
}

export function box(): int32 { return boxed(); }
`);
	written(`${HOT_DIR}/view.ms`, `import { createSignal } from "${neonPath("src/core/signal")}";
import { NeonEvent } from "${neonPath("src/render/event")}";
import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text, Pressable } from "${neonPath("src/components/primitives")}";
import { HostPlace } from "${neonPath("src/platform/raiser/guest")}";

class Box { ${boxFields} }

export function boxed(): int32 { return new Box().a; }

export function Counter(): NeonNode {
	${setup}
	const [count, setCount] = createSignal<int32>(0);
	const inc: (e: NeonEvent) => void = (e: NeonEvent): void => { setCount(count() + 1); };
	return <View>
		<Text>${label}</Text>
		<Pressable onPress={inc}><Text>{\`count \${count()}\`}</Text></Pressable>
		${inside}
	</View>;
}
`);
}

function hotOpened(refresh: boolean = false, neonRoot: string | null = null): GuestProgram {
	const made = openGuest({ projectRoot: HOT_DIR, refresh, neonRoot });
	if (!made.ok) { throw new Error(made.error); }
	const p = made.value;
	p.onError = (message: string): void => { errors.push(message); };
	return p;
}

function hotBytes(editor: GuestProgram): Uint8Array {
	const saved = saveGuest(editor, `${HOT_DIR}/app.ms`);
	if (!saved.ok) { throw new Error(saved.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return saved.value;
}

function writeReaders(counterText: string, label: string, word: string = "word v1"): void {
	mkdir("out");
	mkdir(HOT_DIR);
	written(`${HOT_DIR}/build.ms`, `const config = { deps: { neon: "file:${neonPath("")}" }, globalImports: [{ from: "${neonPath("src/converters")}", modulePass: "refreshPass" }], defines: { refresh: true } };\nexport default config;\n`);
	written(`${HOT_DIR}/app.ms`, `import { mountGuest } from "${neonPath("src/platform/raiser/guest")}";
import { onRefreshDone, RefreshDone } from "${neonPath("src/render/refresh")}";
import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text } from "${neonPath("src/components/primitives")}";
import { Counter, LABEL } from "./view";
import { word } from "./words";
import { Profile } from "./readForItsType";

export { raiserDispatch, raiserDispose } from "${neonPath("src/platform/raiser/guest")}";

let remounted: int32 = 0;
onRefreshDone((r: RefreshDone): void => { remounted += r.summary.rebuilt + r.summary.remounted; });
export function takeRemounted(): int32 { const n = remounted; remounted = 0; return n; }

enum Tab { Cards, Profile }
function tabOf(who: Profile | null): Tab { return who === null ? Tab.Cards : Tab.Profile; }

function App(): NeonNode {
	return <View><Text>{LABEL}</Text><Text>{word()}</Text><Text>{\`tab \${tabOf(null) as int32}\`}</Text><Counter /></View>;
}

export function counter(root: int32): void {
	mountGuest(root, (): NeonNode => <App />);
}
`);
	written(`${HOT_DIR}/view.ms`, `import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { Text } from "${neonPath("src/components/primitives")}";

export const LABEL: string = "${label}";

export function Counter(): NeonNode {
	return <Text>${counterText}</Text>;
}
`);
	written(`${HOT_DIR}/readForItsType.ms`, `export struct Profile { level: int32; }
`);
	written(`${HOT_DIR}/words.ms`, `import { Node, NodeKind } from "std/meta";

export macro word(): Node { return { kind: NodeKind.StringLiteral, value: "${word}" }; }
`);
}

test "an edit inside an imported component remounts that component alone, and an edit to a value or a macro its importer reads remounts the importer, from the first save on" {
	errors.length = 0;
	writeReaders("count v1", "label v1");
	const editor = hotOpened();
	const phone = hotOpened();
	const first = loadSavedGuest(phone, hotBytes(editor));
	assert first.ok, messages(first);
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={phone} view="counter" args={[]} />), mockHost(), root as unknown as HostNode);
	const remounts = (): int32 => {
		const got = callGuest(phone, "takeRemounted", []);
		if (!got.ok) { throw new Error(got.error); }
		return unboxInt(got.value.root) as int32;
	};
	remounts();
	writeReaders("count v2", "label v1");
	const inside = refreshSavedGuest(phone, hotBytes(editor));
	assert inside.ok, messages(inside);
	assert mockToString(root).includes("count v2"), mockToString(root);
	const insideRemounts = remounts();
	assert insideRemounts === 1, `only Counter rebuilds, not App that renders it and names a type of a module that never ran: ${insideRemounts}`;
	writeReaders("count v2", "label v2");
	const value = refreshSavedGuest(phone, hotBytes(editor));
	assert value.ok, messages(value);
	assert mockToString(root).includes("label v2"), mockToString(root);
	const valueRemounts = remounts();
	assert valueRemounts === 1, `App, which reads LABEL, rebuilds: ${valueRemounts}`;
	const wordEdited = (word: string): int32 => {
		writeReaders("count v2", "label v2", word);
		done(refreshSavedGuest(phone, hotBytes(editor)));
		assert mockToString(root).includes(word), mockToString(root);
		return remounts();
	};
	const macroRemounts = wordEdited("word v2");
	assert macroRemounts === 1, `App, which a macro of words.ms writes in, rebuilds: ${macroRemounts}`;
	done(reloadSavedGuest(phone, hotBytes(editor)));
	remounts();
	const firstSaveRemounts = wordEdited("word v3");
	assert firstSaveRemounts === 1, `the same when it is the first save after the start: ${firstSaveRemounts}`;
	assert errors.length === 0, errors.join("\n");
	unmount();
	closeGuest(editor);
	closeGuest(phone);
}

test "a guest compiled by compileGuest, with no GuestProgram, loads into an opened guest and mounts" {
	errors.length = 0;
	writeHot("v1", "a: int32 = 1;");
	const compiled = compileGuest({ projectRoot: HOT_DIR }, `${HOT_DIR}/app.ms`);
	assert compiled.ok, compiled.ok ? "" : compiled.error.map((d) => d.message).join("\n");
	const phone = hotOpened();
	const loaded = loadSavedGuest(phone, compiled.value);
	assert loaded.ok, messages(loaded);
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={phone} view="counter" args={[]} />), mockHost(), root as unknown as HostNode);
	assert mockToString(root).includes("<text>v1</text>"), mockToString(root);
	assert errors.length === 0, errors.join("\n");
	unmount();
	closeGuest(phone);
}

test "a kept guest compiler saves again after an edit, checking again only the edited module" {
	writeHot("v1", "a: int32 = 1;");
	const opened = openGuestCompiler({ projectRoot: HOT_DIR });
	assert opened.ok, opened.ok ? "" : opened.error;
	const compiler = opened.value;
	const first = saveProgram(compiler, `${HOT_DIR}/app.ms`);
	assert first.ok, first.ok ? "" : first.error.map((d) => d.message).join("\n");
	const cold = compiler.session.check.rechecked.size;
	writeHot("v2", "a: int32 = 1;");
	const second = saveProgram(compiler, `${HOT_DIR}/app.ms`);
	assert second.ok, second.ok ? "" : second.error.map((d) => d.message).join("\n");
	const warm: string[] = [];
	for (const path of compiler.session.check.rechecked) { warm.push(path); }
	let edited = warm.length > 0;
	for (const path of warm) { if (!path.endsWith("/app.ms") && !path.endsWith("/view.ms")) { edited = false; } }
	assert cold > 10 && edited, `the first save checked ${cold} modules, the second ${warm.join(", ")}; writeHot rewrote only app.ms and view.ms`;
}

test "a saved guest reloaded in place shows the edited text and keeps a component's state; a layout change is refused by name" {
	errors.length = 0;
	writeHot("v1", "a: int32 = 1;");
	const editor = hotOpened();
	const phone = hotOpened();
	const first = loadSavedGuest(phone, hotBytes(editor));
	assert first.ok, messages(first);
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={phone} view="counter" args={[]} />), mockHost(), root as unknown as HostNode);
	const button = find(root, "pressable", 0);
	tap(button);
	tap(button);
	tap(button);
	assert mockToString(root).includes("<text>v1</text>") && mockToString(root).includes("count 3"), mockToString(root);

	writeHot("v2", "a: int32 = 1;");
	const swapped = refreshSavedGuest(phone, hotBytes(editor));
	assert swapped.ok, messages(swapped);
	assert mockToString(root).includes("<text>v2</text>"), `the edited text shows: ${mockToString(root)}`;
	assert mockToString(root).includes("count 3"), `the counter keeps its state: ${mockToString(root)}`;
	tap(find(root, "pressable", 0));
	assert mockToString(root).includes("count 4"), `the kept counter still counts: ${mockToString(root)}`;

	writeHot("v3", "a: int32 = 1; b: int32 = 2;");
	const refused = refreshSavedGuest(phone, hotBytes(editor));
	assert !refused.ok && messages(refused).includes("Box"), `a layout change is refused naming the type: ${messages(refused)}`;
	assert mockToString(root).includes("<text>v2</text>") && mockToString(root).includes("count 4"), `the old tree stays: ${mockToString(root)}`;

	const fresh = reloadSavedGuest(phone, hotBytes(editor));
	assert fresh.ok, messages(fresh);
	assert mockToString(root).includes("<text>v3</text>") && mockToString(root).includes("count 0"), `a fresh reload starts over: ${mockToString(root)}`;
	assert errors.length === 0, errors.join("\n");
	unmount();
	closeGuest(editor);
	closeGuest(phone);
}

test "an edit that rebuilds a component holding a HostPlace mounts it again, and the embedder hears gone, then placed" {
	errors.length = 0;
	const place = `<HostPlace name="preview" />`;
	writeHot("v1", "a: int32 = 1;", "", place);
	const editor = hotOpened();
	const phone = hotOpened();
	const heard: string[] = [];
	phone.onPlace = (name: string, host: Host, node: HostNode): void => { heard.push(`place ${name}`); };
	phone.onPlaceGone = (name: string): void => { heard.push(`gone ${name}`); };
	const first = loadSavedGuest(phone, hotBytes(editor));
	assert first.ok, messages(first);
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={phone} view="counter" args={[]} />), mockHost(), root as unknown as HostNode);
	tap(find(root, "pressable", 0));
	writeHot("v2", "a: int32 = 1;", "", place);
	const swapped = refreshSavedGuest(phone, hotBytes(editor));
	assert swapped.ok, messages(swapped);
	const shown = mockToString(root);
	assert shown.includes("<text>v2</text>") && shown.includes("count 1") && !shown.includes("did not mount"), shown;
	assert heard.join("; ") === "place preview; gone preview; place preview", heard.join("; ");
	assert errors.length === 0, errors.join("\n");
	unmount();
	closeGuest(editor);
	closeGuest(phone);
}

test "a guest edit whose component throws shows why in its place, leaves the rest interactive, and the next edit recovers with the count" {
	errors.length = 0;
	writeHot("v1", "a: int32 = 1;");
	const editor = hotOpened();
	const phone = hotOpened();
	const first = loadSavedGuest(phone, hotBytes(editor));
	assert first.ok, messages(first);
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={phone} view="counter" args={[]} />), mockHost(), root as unknown as HostNode);
	tap(find(root, "pressable", 0));
	tap(find(root, "pressable", 0));
	tap(find(root, "pressable", 0));
	assert mockToString(root).includes("count 3") && mockToString(root).includes("shell 0"), mockToString(root);

	writeHot("v1", "a: int32 = 1;", `if (boxed() > 0) { throw new Error("bad edit"); }`);
	const broken = refreshSavedGuest(phone, hotBytes(editor));
	assert broken.ok, messages(broken);
	assert mockToString(root).includes("did not mount: bad edit"), `the failure stands where the counter was: ${mockToString(root)}`;
	assert !mockToString(root).includes("count 3"), `the broken counter is gone: ${mockToString(root)}`;
	tap(find(root, "pressable", 0));
	assert mockToString(root).includes("shell 1"), `the rest still answers: ${mockToString(root)}`;

	writeHot("v2", "a: int32 = 1;");
	const fixed = refreshSavedGuest(phone, hotBytes(editor));
	assert fixed.ok, messages(fixed);
	assert mockToString(root).includes("<text>v2</text>") && mockToString(root).includes("count 3"), `the fix mounts with the count kept: ${mockToString(root)}`;
	assert mockToString(root).includes("shell 1") && !mockToString(root).includes("did not mount"), `the rest kept, the failure gone: ${mockToString(root)}`;
	assert errors.length === 0, errors.join("\n");
	unmount();
	closeGuest(editor);
	closeGuest(phone);
}

test "a guest whose build.ms says nothing of Refresh, opened with refresh, reloads in place and keeps its state" {
	errors.length = 0;
	refreshInBuild = false;
	writeHot("v1", "a: int32 = 1;");
	const editor = hotOpened(true);
	const phone = hotOpened(true, neonPath("").substring(0, neonPath("").length - 1));
	const first = loadSavedGuest(phone, hotBytes(phone));
	assert first.ok, messages(first);
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={phone} view="counter" args={[]} />), mockHost(), root as unknown as HostNode);
	tap(find(root, "pressable", 0));
	tap(find(root, "pressable", 0));
	writeHot("v2", "a: int32 = 1;");
	const swapped = refreshSavedGuest(phone, hotBytes(editor));
	assert swapped.ok, messages(swapped);
	assert mockToString(root).includes("<text>v2</text>") && mockToString(root).includes("count 2"), `the edit shows with the count kept: ${mockToString(root)}`;
	assert errors.length === 0, errors.join("\n");
	unmount();
	closeGuest(editor);
	closeGuest(phone);
	refreshInBuild = true;
}

test "refresh with a Neon root that holds no converters fails to open, naming the path" {
	const made = openGuest({ projectRoot: ".", refresh: true, neonRoot: "/nowhere/neon" });
	assert !made.ok && made.error.includes("/nowhere/neon/src/converters"), made.ok ? "opened" : made.error;
}

interface Shown {
	root: MockNode;
	unmount: () => void;
}

function shownCounter(p: GuestProgram, host: Host = mockHost()): Shown {
	const root = mockNode("root");
	return { root, unmount: render(element(<GuestSlot program={p} view="counter" args={[]} />), host, root as unknown as HostNode) };
}

function reads(shown: Shown, label: string, count: int32): boolean {
	const tree = mockToString(shown.root);
	return tree.includes(`<text>${label}</text>`) && tree.includes(`count ${count}`) && !tree.includes("did not mount");
}

function done(r: Result<int32, Diagnostic[]>): void {
	if (!r.ok) { throw new Error(messages(r)); }
}

function takeRemounted(p: GuestProgram): int32 {
	const got = callGuest(p, "takeRemounted", []);
	if (!got.ok) { throw new Error(got.error); }
	return unboxInt(got.value.root) as int32;
}

test "guests that share a program keep state of their own, one refresh is done in all of them when it returns, and any may close first" {
	errors.length = 0;
	writeHot("v1", "a: int32 = 1;");
	const editor = hotOpened();
	const [one, two, late] = [hotOpened(), hotOpened(), hotOpened()];
	done(loadSavedGuest(one, hotBytes(editor)));
	done(shareSavedGuest(two, one));
	const [first, second] = [shownCounter(one), shownCounter(two)];
	const both = (): string => `${mockToString(first.root)}\n${mockToString(second.root)}\n${errors.join("\n")}`;
	tap(find(first.root, "pressable", 0));
	tap(find(first.root, "pressable", 0));
	tap(find(second.root, "pressable", 0));
	assert reads(first, "v1", 2) && reads(second, "v1", 1), both();

	writeHot("v2", "a: int32 = 1;", `if (boxed() > 0) { throw new Error("bad edit"); }`);
	done(refreshSavedGuest(two, hotBytes(editor)));
	for (const shown of [first, second]) { assert mockToString(shown.root).includes("did not mount: bad edit"), both(); }
	writeHot("v3", "a: int32 = 1;");
	done(refreshSavedGuest(one, hotBytes(editor)));
	assert reads(first, "v3", 2) && reads(second, "v3", 1), both();

	done(shareSavedGuest(late, two));
	const third = shownCounter(late);
	assert reads(third, "v3", 0), mockToString(third.root);

	first.unmount();
	closeGuest(one);
	tap(find(second.root, "pressable", 0));
	writeHot("v4", "a: int32 = 1;");
	done(refreshSavedGuest(late, hotBytes(editor)));
	assert reads(second, "v4", 2) && reads(third, "v4", 0), `${mockToString(third.root)} ${both()}`;
	assert errors.length === 0, errors.join("\n");
	second.unmount();
	third.unmount();
	for (const p of [editor, two, late]) { closeGuest(p); }
}

test "a save rebuilds a component once in each guest that shares it, the same save again rebuilds none, and a guest that comes later starts its module variables over" {
	errors.length = 0;
	writeReaders("count v1", "label v1");
	const editor = hotOpened();
	const [one, two, late] = [hotOpened(), hotOpened(), hotOpened()];
	done(loadSavedGuest(one, hotBytes(editor)));
	done(shareSavedGuest(two, one));
	const [first, second] = [shownCounter(one), shownCounter(two)];
	const remounts = (): string => `${takeRemounted(one)} ${takeRemounted(two)}`;
	remounts();
	writeReaders("count v2", "label v1");
	const saved = hotBytes(editor);
	done(refreshSavedGuest(one, saved));
	const once = remounts();
	done(refreshSavedGuest(two, saved));
	const again = remounts();
	assert once === "1 1" && again === "0 0", `${once} then ${again}`;
	writeReaders("count v3", "label v1");
	done(refreshSavedGuest(two, hotBytes(editor)));
	done(shareSavedGuest(late, one));
	assert takeRemounted(late) === 0 && remounts() === "1 1";
	assert errors.length === 0, errors.join("\n");
	first.unmount();
	second.unmount();
	for (const p of [editor, one, two, late]) { closeGuest(p); }
}

test "a save that cannot be patched in leaves every guest that shares the program as it was; one starts over and the others share it again" {
	errors.length = 0;
	writeHot("v1", "a: int32 = 1;");
	const editor = hotOpened();
	const [one, two] = [hotOpened(), hotOpened()];
	done(loadSavedGuest(one, hotBytes(editor)));
	done(shareSavedGuest(two, one));
	const [first, second] = [shownCounter(one), shownCounter(two)];
	const both = (): string => `${mockToString(first.root)}\n${mockToString(second.root)}\n${errors.join("\n")}`;
	tap(find(first.root, "pressable", 0));
	tap(find(second.root, "pressable", 0));
	writeHot("v2", "a: int32 = 1; b: int32 = 2;");
	const saved = hotBytes(editor);
	const refused = refreshSavedGuest(one, saved);
	assert !refused.ok && messages(refused).includes("Box"), messages(refused);
	assert reads(first, "v1", 1) && reads(second, "v1", 1), both();
	done(reloadSavedGuest(one, saved));
	assert reads(first, "v2", 0) && reads(second, "v1", 1), both();
	done(shareSavedGuest(two, one));
	assert reads(second, "v2", 0), both();
	writeHot("v3", "a: int32 = 1; b: int32 = 2;");
	done(refreshSavedGuest(two, hotBytes(editor)));
	assert reads(first, "v3", 0) && reads(second, "v3", 0), both();
	assert errors.length === 0, errors.join("\n");
	first.unmount();
	second.unmount();
	for (const p of [editor, one, two]) { closeGuest(p); }
}

test "a press that reaches a guest while a refresh called on another guest of its program runs waits for the refresh" {
	errors.length = 0;
	writeHot("v1", "a: int32 = 1;");
	const editor = hotOpened();
	const [one, two] = [hotOpened(), hotOpened()];
	done(loadSavedGuest(one, hotBytes(editor)));
	done(shareSavedGuest(two, one));
	const inner = mockHost();
	let pressed: MockNode | null = null;
	const pressing: Host = { ...inner, createElement: (tag: string): HostNode => {
		const target = pressed;
		pressed = null;
		if (target !== null) { fireEventWith(target, "onPress", neonEvent(eventType("onPress"))); }
		return inner.createElement(tag);
	} };
	const [first, second] = [shownCounter(one), shownCounter(two, pressing)];
	pressed = find(second.root, "pressable", 1);
	writeHot("v2", "a: int32 = 1;");
	done(refreshSavedGuest(one, hotBytes(editor)));
	assert pressed === null && reads(second, "v2", 0) && mockToString(second.root).includes("shell 1"), `${mockToString(second.root)}\n${errors.join("\n")}`;
	assert errors.length === 0, errors.join("\n");
	first.unmount();
	second.unmount();
	for (const p of [editor, one, two]) { closeGuest(p); }
}
