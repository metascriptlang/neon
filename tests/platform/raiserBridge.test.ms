import {
	render, mockHost, mockNode, mockToString, fireEventWith, fireTouch, MockNode, HostNode,
} from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View, Text, Pressable } from "../../src/components/primitives";
import { Show } from "../../src/macros/ui/flow";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { neonEvent, eventType, NeonEvent } from "../../src/render/event";
import { Host } from "../../src/render/hostTypes";
import { sleepAsync } from "std/core/promise";
import { homeDir } from "std/os";
import { writeFile, mkdir, realpath } from "std/fs";
import {
	GuestProgram, GuestSlot, SlotHandle, SlotOutcome, SlotShown, SlotRoot,
	openGuest, compileGuest, openGuestCompiler, loadGuest, callGuest, openSlot, closeSlot, closeGuest, slotStatus, saveGuest, loadSavedGuest, reloadSavedGuest, refreshSavedGuest, Diagnostic, GuestOptions,
	hostString, hostValue, boxBool, boxInt, unboxInt, RaiserHostValue,
} from "../../src/platform/raiser/native";
import { Card } from "./raiser/views";
import { declareRoutine, implementRoutine, saveProgram, HostCall, RaiserValue } from "msc/embed/index";
import { installedProjectConfig } from "msc/checker/prelude";

const errors: string[] = [];
let shared: GuestProgram | null = null;
let running = "";
let clock = 1000.0;

function load(p: GuestProgram, path: string): boolean {
	const loaded = loadGuest(p, `tests/platform/raiser/${path}`);
	if (loaded.ok) { running = path; }
	return loaded.ok;
}

function program(): GuestProgram {
	if (shared !== null && running === "app.ms") { return shared as GuestProgram; }
	if (shared === null) {
		const opened = openGuest({ projectRoot: "." });
		if (!opened.ok) { throw new Error(opened.error); }
		shared = opened.value;
		(shared as GuestProgram).onError = (message: string): void => { errors.push(message); };
	}
	const p = shared as GuestProgram;
	const loaded = loadGuest(p, "tests/platform/raiser/app.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	running = "app.ms";
	errors.length = 0;
	return p;
}

function nth(n: MockNode, tag: string, index: int32, found: MockNode[]): MockNode | null {
	if (n.tag === tag) { found.push(n); }
	if (found.length > index) { return found[index]; }
	for (const child of n.children) {
		const hit = nth(child, tag, index, found);
		if (hit !== null) { return hit; }
	}
	return null;
}

function find(n: MockNode, tag: string, index: int32): MockNode {
	const hit = nth(n, tag, index, []);
	if (hit === null) { throw new Error(`no <${tag}> number ${index} in ${mockToString(n)}`); }
	return hit as MockNode;
}

function tap(node: MockNode): void {
	clock = Math.max(clock + 10, performance.now());
	fireTouch(node, "onTouchStart", 10, 10, clock);
	flush();
	clock = Math.max(clock + 10, performance.now());
	fireTouch(node, "onTouchEnd", 10, 10, clock);
	flush();
	const click = neonEvent(eventType("onPress"));
	click.pointerOrigin = true;
	fireEventWith(node, "onPress", click);
	flush();
}

function identity(slot: SlotHandle): string {
	const root = slotStatus(slot).root;
	return root === null ? "none" : `${(root as SlotRoot).key}/${(root as SlotRoot).generation}`;
}

function shown(slot: SlotHandle): string {
	const status = slotStatus(slot);
	return `outcome ${status.outcome as int32} shown ${status.shown as int32} root ${identity(slot)}`;
}

function cleanups(p: GuestProgram): int32 {
	const got = callGuest(p, "cleanups", []);
	if (!got.ok) { throw new Error(got.error); }
	return unboxInt(got.value.root) as int32;
}

function opened(): GuestProgram {
	const made = openGuest({ projectRoot: "." });
	if (!made.ok) { throw new Error(made.error); }
	const p = made.value;
	p.onError = (message: string): void => { errors.push(message); };
	return p;
}

function loaded(p: GuestProgram, path: string): GuestProgram {
	const got = loadGuest(p, `tests/platform/raiser/${path}`);
	if (!got.ok) { throw new Error(got.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return p;
}

let editorShared: GuestProgram | null = null;

function editorProgram(): GuestProgram {
	if (editorShared === null) { editorShared = loaded(opened(), "editor.ms"); }
	return editorShared as GuestProgram;
}

class Embedder {
	log: string[] = [];
	slot: SlotHandle | null = null;
	place: MockNode | null = null;
}

function embed(editor: GuestProgram, app: GuestProgram): Embedder {
	const seen = new Embedder();
	editor.onPlace = (name: string, host: Host, node: HostNode): void => {
		seen.log.push(`place ${name}`);
		seen.place = node as unknown as MockNode;
		seen.slot = openSlot(app, "card", [hostString("app")], host, node, null);
	};
	editor.onPlaceGone = (name: string): void => {
		const place = seen.place as MockNode;
		const held = mockToString(place).includes("<text>app</text>") ? "holding the app" : "empty";
		const where = place.parent !== null && !place.freed ? "attached" : "detached";
		closeSlot(seen.slot as SlotHandle);
		seen.log.push(`gone ${name} ${where} ${held}, then ${place.children.length} children`);
	};
	return seen;
}

const GONE = "gone preview attached holding the app, then 0 children";

function inside(n: MockNode, root: MockNode): boolean {
	let at = n.parent;
	while (at !== null) {
		if (at === root) { return true; }
		at = (at as MockNode).parent;
	}
	return false;
}

function refusal(run: () => void): string {
	try { run(); } catch (e) { return (e as Error).message; }
	return "none";
}

test "a guest mounted through the bridge draws the tree a compiled mount draws" {
	const compiled = mockNode("root");
	const unmountCompiled = render(element(<View><Text>before</Text>{Card("one")}<Text>after</Text></View>), mockHost(), compiled as unknown as HostNode);
	const p = program();
	const bridged = mockNode("root");
	const unmount = render(element(<View>
		<Text>before</Text>
		<GuestSlot program={p} view="card" args={[hostString("one")]} />
		<Text>after</Text>
	</View>), mockHost(), bridged as unknown as HostNode);
	assert errors.length === 0, errors.join("\n");
	assert mockToString(bridged) === mockToString(compiled), `bridged ${mockToString(bridged)} compiled ${mockToString(compiled)}`;
	unmountCompiled();
	unmount();
}

test "a tap on a guest Pressable presses once" {
	const p = program();
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={p} view="card" args={[hostString("tap")]} />), mockHost(), root as unknown as HostNode);
	const button = find(root, "pressable", 0);
	tap(button);
	assert mockToString(button).includes("<text>pressed 1</text>"), mockToString(button);
	unmount();
}

test "a guest handler's stopPropagation reaches the native event" {
	const p = program();
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={p} view="card" args={[hostString("stop")]} />), mockHost(), root as unknown as HostNode);
	const stopper = find(root, "view", 1);
	const e = neonEvent(eventType("onPointerDown"));
	fireEventWith(stopper, "onPointerDown", e);
	flush();
	assert e.propagationStopped, "the guest stopped the event";
	unmount();
}

test "disposing a slot removes the guest's nodes and keeps the compiled sibling" {
	const p = program();
	const host = mockHost();
	const parent = mockNode("root");
	render(element(<Text>sibling</Text>), host, parent as unknown as HostNode);
	const dispose = render(element(<GuestSlot program={p} view="card" args={[hostString("gone")]} />), host, parent as unknown as HostNode);
	const before = cleanups(p);
	dispose();
	assert mockToString(parent) === "<root><text>sibling</text></root>", mockToString(parent);
	assert cleanups(p) === before + 1, "the guest root was disposed";

	const [shown, setShown] = createSignal(true);
	const outer = mockNode("root");
	const unmountOuter = render(element(<View>
		<Text>sibling</Text>
		<Show when={shown}><GuestSlot program={p} view="card" args={[hostString("shown")]} /></Show>
	</View>), host, outer as unknown as HostNode);
	setShown(false);
	flush();
	assert mockToString(outer) === "<root><view><text>sibling</text></view></root>", mockToString(outer);
	assert errors.length === 0, errors.join("\n");
	unmountOuter();
}

test "two roots in one interpreter keep their own handlers" {
	const p = program();
	const root = mockNode("root");
	const unmount = render(element(<View>
		<GuestSlot program={p} view="card" args={[hostString("a")]} />
		<GuestSlot program={p} view="card" args={[hostString("b")]} />
	</View>), mockHost(), root as unknown as HostNode);
	tap(find(root, "pressable", 0));
	assert mockToString(find(root, "pressable", 0)).includes("<text>pressed 1</text>"), mockToString(root);
	assert mockToString(find(root, "pressable", 1)).includes("<text>pressed 0</text>"), mockToString(root);
	unmount();
}

test "a promise job a guest handler queues lands before the native side paints, and a guest may animate" {
	const p = program();
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={p} view="promised" />), mockHost(), root as unknown as HostNode);
	assert mockToString(root).includes("<text>waiting 1</text>"), mockToString(root);
	tap(find(root, "pressable", 0));
	assert mockToString(root).includes("<text>settled 1</text>"), mockToString(root);
	assert errors.length === 0, errors.join("\n");
	unmount();
}

test "a guest component body that reads a signal untracked fails its mount with STRICT_READ_UNTRACKED, as a native debug build does" {
	const p = loaded(opened(), "untracked.ms");
	const parent = mockNode("root");
	const before = errors.length;
	const slot = openSlot(p, "untracked", [], mockHost(), parent as unknown as HostNode, null, element(<Text>fallback</Text>));
	assert slotStatus(slot).outcome === SlotOutcome.ViewThrew, shown(slot);
	const reported = errors.slice(before).join(" | ");
	assert reported.includes("[STRICT_READ_UNTRACKED]"), reported;
	closeGuest(p);
}

test "a guest setTimeout fires through the pump with no frame" {
	const p = program();
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={p} view="ticker" />), mockHost(), root as unknown as HostNode);
	assert mockToString(root) === "<root><text>waiting</text></root>", mockToString(root);
	await sleepAsync(200);
	assert mockToString(root) === "<root><text>fired</text></root>", mockToString(root);
	unmount();
}

test "a failed edit keeps the last good tree, and a new program mounts before the old tree goes" {
	const p = program();
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={p} view="card" args={[hostString("edit")]} />), mockHost(), root as unknown as HostNode);
	tap(find(root, "pressable", 0));
	const good = mockToString(root);
	assert good.includes("pressed 1"), good;

	assert !load(p, "broken.ms"), "the broken edit does not compile";
	assert mockToString(root) === good, mockToString(root);
	tap(find(root, "pressable", 0));
	assert mockToString(root).includes("pressed 2"), "the last good program still runs: " + mockToString(root);

	errors.length = 0;
	const kept = mockToString(root);
	assert load(p, "throwing.ms"), "the throwing edit compiles";
	assert errors.length === 1 && errors[0].includes("this edit fails at mount"), errors.join("\n");
	assert mockToString(root) === kept, mockToString(root);

	errors.length = 0;
	tap(find(root, "pressable", 0));
	assert errors.length > 0 && errors.every((e) => e.includes("refused onTouchStart") || e.includes("refused onTouchEnd") || e.includes("refused onPress")), "the inert tree refuses its events: " + errors.join("\n");
	assert mockToString(root) === kept, mockToString(root);

	errors.length = 0;
	assert load(p, "app.ms"), "the fixed edit compiles";
	assert mockToString(root).includes("pressed 0") && !mockToString(root).includes("pressed 2"), mockToString(root);
	assert errors.length === 0, errors.join("\n");
	unmount();
}

test "openSlot mounts a guest outside any reactive owner, and closeSlot removes it and disposes its root" {
	const p = program();
	const host = mockHost();
	const parent = mockNode("root");
	const before = cleanups(p);
	const slot = openSlot(p, "card", [hostString("open")], host, parent as unknown as HostNode, null);
	assert mockToString(parent).includes("<text>open</text>"), mockToString(parent);
	closeSlot(slot);
	assert parent.children.length === 0, mockToString(parent);
	assert cleanups(p) === before + 1, "the guest root was disposed";
	assert errors.length === 0, errors.join("\n");
}

test "a second closeSlot is refused by name" {
	const p = program();
	const slot = openSlot(p, "card", [hostString("twice")], mockHost(), mockNode("root") as unknown as HostNode, null);
	closeSlot(slot);
	let refused = "none";
	try { closeSlot(slot); } catch (e) { refused = (e as Error).message; }
	assert refused.includes("card") && refused.includes("already closed"), refused;
}

test "openGuest compiles against the runtime root it is given" {
	const installed = openGuest({ projectRoot: ".", runtimeRoot: `${homeDir()}/.metascript` });
	if (!installed.ok) { throw new Error(installed.error); }
	assert loadGuest(installed.value, "tests/platform/raiser/app.ms").ok, "the guest compiles against the installed root";
	const missing = "/nonexistent/raiser-runtime";
	const refused = openGuest({ projectRoot: ".", runtimeRoot: missing });
	assert !refused.ok && refused.error.includes(missing), refused.ok ? "a missing runtime root was accepted" : refused.error;
}

test "a slot reports each load's outcome and binds its root's identity to one mount" {
	const p = program();
	const host = mockHost();
	const parent = mockNode("root");
	const slot = openSlot(p, "card", [hostString("status")], host, parent as unknown as HostNode, null);
	const first = slotStatus(slot);
	assert first.outcome === SlotOutcome.Mounted && first.shown === SlotShown.Guest && first.root !== null, shown(slot);
	const mounted = identity(slot);

	assert !load(p, "broken.ms"), "the broken edit does not compile";
	assert slotStatus(slot).outcome === SlotOutcome.EvalFailed && slotStatus(slot).shown === SlotShown.Guest, shown(slot);
	assert identity(slot) === mounted, `${shown(slot)} after ${mounted}`;

	errors.length = 0;
	assert load(p, "throwing.ms"), "the throwing edit compiles";
	assert slotStatus(slot).outcome === SlotOutcome.ViewThrew && slotStatus(slot).shown === SlotShown.InertGuest, shown(slot);
	assert identity(slot) === mounted, `${shown(slot)} after ${mounted}`;

	assert !load(p, "noDispatch.ms"), "a program without raiserDispatch is refused";
	assert slotStatus(slot).outcome === SlotOutcome.MissingExports && slotStatus(slot).shown === SlotShown.InertGuest, shown(slot);
	assert identity(slot) === mounted, `${shown(slot)} after ${mounted}`;

	assert load(p, "app.ms"), "the fixed edit compiles";
	const again = slotStatus(slot);
	assert again.outcome === SlotOutcome.Mounted && again.shown === SlotShown.Guest, shown(slot);
	const old = first.root as SlotRoot;
	const now = again.root as SlotRoot;
	assert now.key !== old.key && now.generation > old.generation, `${shown(slot)} after ${mounted}`;
	closeSlot(slot);
	errors.length = 0;
}

test "a view that throws on reload shows the compiled fallback, which stays interactive" {
	const p = program();
	const host = mockHost();
	const parent = mockNode("root");
	const [presses, setPresses] = createSignal<int32>(0);
	const fallback = element(<Pressable onPress={(e: NeonEvent): void => { setPresses(presses() + 1); }}>
		<Text>fallback</Text>
	</Pressable>);
	const slot = openSlot(p, "card", [hostString("guest")], host, parent as unknown as HostNode, null, fallback);
	assert mockToString(parent).includes("<text>guest</text>"), mockToString(parent);

	errors.length = 0;
	assert load(p, "throwing.ms"), "the throwing edit compiles";
	assert slotStatus(slot).outcome === SlotOutcome.ViewThrew && slotStatus(slot).shown === SlotShown.Fallback, shown(slot);
	assert mockToString(parent).includes("fallback") && !mockToString(parent).includes("guest"), mockToString(parent);
	tap(find(parent, "pressable", 0));
	assert presses() === 1, `the compiled handler ran ${presses()} times`;

	errors.length = 0;
	assert load(p, "app.ms"), "the fixed edit compiles";
	assert slotStatus(slot).shown === SlotShown.Guest, shown(slot);
	assert mockToString(parent).includes("<text>guest</text>") && !mockToString(parent).includes("fallback"), mockToString(parent);
	assert errors.length === 0, errors.join("\n");
	closeSlot(slot);
	assert parent.children.length === 0, mockToString(parent);
}

test "an editor guest's HostPlace is announced, and an app slot opened there mounts inside the editor's tree" {
	const app = program();
	const editor = editorProgram();
	const seen = embed(editor, app);
	const root = mockNode("root");
	const slot = openSlot(editor, "editor", [], mockHost(), root as unknown as HostNode, null);
	assert seen.log.join("; ") === "place preview", seen.log.join("; ");
	const place = seen.place as MockNode;
	assert inside(place, root) && mockToString(root).includes("<text>editor</text>"), mockToString(root);
	assert mockToString(place).includes("<text>app</text>"), mockToString(root);
	tap(find(place, "pressable", 0));
	assert mockToString(place).includes("<text>pressed 1</text>"), mockToString(place);
	closeSlot(slot);
	assert seen.log.join("; ") === `place preview; ${GONE}`, seen.log.join("; ");
	assert root.children.length === 0, mockToString(root);
	assert errors.length === 0, errors.join("\n");
}

test "an editor that drops its place notifies onPlaceGone before the node is released, and closeSlot there succeeds" {
	const app = program();
	const editor = loaded(opened(), "editor.ms");
	const seen = embed(editor, app);
	const root = mockNode("root");
	const slot = openSlot(editor, "listed", [], mockHost(), root as unknown as HostNode, null);
	assert seen.log.join("; ") === "place preview", seen.log.join("; ");
	const place = seen.place as MockNode;
	const dropped = callGuest(editor, "dropPlaces", []);
	assert dropped.ok, dropped.ok ? "" : dropped.error;
	assert seen.log.join("; ") === `place preview; ${GONE}`, seen.log.join("; ");
	assert (seen.slot as SlotHandle).closed && !inside(place, root), mockToString(root);
	assert mockToString(root).includes("<text>editor</text>") && !mockToString(root).includes("app"), mockToString(root);
	closeSlot(slot);
	assert errors.length === 0, errors.join("\n");
}

test "a place name declared twice in one program is refused by name" {
	const app = program();
	const editor = editorProgram();
	const seen = embed(editor, app);
	errors.length = 0;
	const slot = openSlot(editor, "twoPlaces", [], mockHost(), mockNode("root") as unknown as HostNode, null);
	assert errors.length === 1 && errors[0].includes("preview") && errors[0].includes("twice"), errors.join("\n");
	assert slotStatus(slot).outcome === SlotOutcome.ViewThrew && seen.log.length === 0, `${shown(slot)} ${seen.log.join("; ")}`;
	closeSlot(slot);
	errors.length = 0;
}

test "disposing the editor's root notifies onPlaceGone while the place is still in the tree" {
	const app = program();
	const editor = editorProgram();
	const seen = embed(editor, app);
	const [editing, setEditing] = createSignal(true);
	const root = mockNode("root");
	const unmount = render(element(<View>
		<Show when={editing}><GuestSlot program={editor} view="editor" /></Show>
	</View>), mockHost(), root as unknown as HostNode);
	assert seen.log.join("; ") === "place preview", seen.log.join("; ");
	setEditing(false);
	flush();
	assert seen.log.join("; ") === `place preview; ${GONE}`, seen.log.join("; ");
	assert mockToString(root) === "<root><view></view></root>", mockToString(root);
	assert errors.length === 0, errors.join("\n");
	unmount();
}

test "an editor reload notifies onPlaceGone for the old place before announcing the new one" {
	const app = program();
	const editor = editorProgram();
	const seen = embed(editor, app);
	const root = mockNode("root");
	const slot = openSlot(editor, "editor", [], mockHost(), root as unknown as HostNode, null);
	const old = seen.place as MockNode;
	assert loadGuest(editor, "tests/platform/raiser/editor.ms").ok, "the editor reloads";
	assert seen.log.join("; ") === `place preview; ${GONE}; place preview`, seen.log.join("; ");
	const place = seen.place as MockNode;
	assert place !== old && !inside(old, root) && inside(place, root), mockToString(root);
	assert mockToString(place).includes("<text>app</text>"), mockToString(root);
	closeSlot(slot);
	assert errors.length === 0, errors.join("\n");
}

test "a timer a guest disposer arms during closeSlot still fires: one slot keeps its program's pending work" {
	const app = program();
	errors.length = 0;
	const slot = openSlot(app, "lingering", [], mockHost(), mockNode("root") as unknown as HostNode, null);
	closeSlot(slot);
	await sleepAsync(150);
	assert errors.length === 1 && errors[0].includes("a lingering timer fired"), errors.join("\n");
	errors.length = 0;
}

test "closeGuest disposes every root and place, fires no timer afterwards and refuses later calls by name" {
	const app = loaded(opened(), "app.ms");
	const editor = loaded(opened(), "editor.ms");
	const seen = embed(editor, app);
	const host = mockHost();
	const root = mockNode("root");
	const edited = openSlot(editor, "editor", [], host, root as unknown as HostNode, null);
	const lingering = openSlot(app, "lingering", [], host, root as unknown as HostNode, null);
	const before = cleanups(app);
	errors.length = 0;
	closeGuest(editor);
	assert seen.log.join("; ") === `place preview; ${GONE}`, seen.log.join("; ");
	assert edited.closed && cleanups(app) === before + 1, `editor closed ${edited.closed}, app cleanups ${cleanups(app)} after ${before}`;
	closeGuest(app);
	assert lingering.closed && root.children.length === 0, mockToString(root);
	await sleepAsync(150);
	assert errors.length === 0, errors.join("\n");
	const load = refusal((): void => { loadGuest(app, "tests/platform/raiser/app.ms"); });
	assert load.includes("loadGuest") && load.includes("closed"), load;
	const call = refusal((): void => { callGuest(app, "cleanups", []); });
	assert call.includes("callGuest") && call.includes("closed"), call;
	const open = refusal((): void => { openSlot(app, "card", [hostString("late")], host, root as unknown as HostNode, null); });
	assert open.includes("openSlot") && open.includes("closed"), open;
}

function shown(p: GuestProgram): string {
	const root = mockNode("root");
	const unmount = render(element(<View><GuestSlot program={p} view="card" args={[hostString("saved")]} /></View>), mockHost(), root as unknown as HostNode);
	const tree = mockToString(root);
	unmount();
	return tree;
}

test "a saved guest loads from its bytes into a new guest and mounts the tree its source mounts" {
	const source = loaded(opened(), "app.ms");
	const saved = saveGuest(source, "tests/platform/raiser/app.ms");
	assert saved.ok, saved.ok ? "" : saved.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n");
	const copy = opened();
	const got = loadSavedGuest(copy, saved.value);
	assert got.ok, got.ok ? "" : got.error.map((d) => d.message).join("\n");
	assert errors.length === 0, errors.join("\n");
	assert shown(copy) === shown(source), `loaded ${shown(copy)} source ${shown(source)}`;
	assert shown(copy).includes("saved"), shown(copy);
	closeGuest(source);
	closeGuest(copy);
}

test "opening a guest and loading a saved program leave the process's project configuration to a compile under way" {
	const source = loaded(opened(), "app.ms");
	const saved = saveGuest(source, "tests/platform/raiser/app.ms");
	assert saved.ok, saved.ok ? "" : saved.error.map((d) => d.message).join("\n");
	const underWay = installedProjectConfig();
	const copy = opened();
	assert installedProjectConfig() === underWay, "openGuest replaced it";
	const got = loadSavedGuest(copy, saved.value);
	assert got.ok, messages(got);
	assert installedProjectConfig() === underWay, "loadSavedGuest replaced it";
	closeGuest(source);
	closeGuest(copy);
}

test "a build.ms the compiler refuses is told by the first compile, and the guest still opens and runs saved programs" {
	const dir = "out/raiserBadBuild";
	mkdir("out");
	mkdir(dir);
	written(`${dir}/build.ms`, `const config = { defines: { macos: true } };\nexport default config;\n`);
	written(`${dir}/app.ms`, `export function start(): void {}\n`);
	const made = openGuest({ projectRoot: dir });
	assert made.ok, made.ok ? "" : made.error;
	if (!made.ok) { return; }
	const got = loadGuest(made.value, `${dir}/app.ms`);
	assert !got.ok && messages(got).includes("define 'macos' is a name msc sets"), messages(got);
	const saved = saveGuest(made.value, `${dir}/app.ms`);
	assert !saved.ok && saved.error[0].message.includes("define 'macos' is a name msc sets"), saved.ok ? "saved" : saved.error[0].message;
	closeGuest(made.value);
}

test "a saved guest calling a host routine registered without a signature does not load, and names the routine" {
	implementRoutine("test.unsigned", (call, a) => boxInt(1));
	const compiler = opened();
	declareRoutine(compiler.interp, "test.unsigned");
	const saved = saveGuest(compiler, "tests/platform/raiser/unsigned.ms");
	assert saved.ok, saved.ok ? "" : saved.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n");
	const got = loadSavedGuest(opened(), saved.value);
	assert !got.ok, "an unsigned host routine loads";
	assert !got.ok && got.error[0].message.includes("test.unsigned"), got.ok ? "" : got.error[0].message;
}

function hostApp(): GuestOptions {
	return {
		projectRoot: ".",
		routines: [{ name: "test.hostAnswer", signature: "() => int32", routine: (call: HostCall, a: RaiserValue[]): RaiserValue => boxInt(41) }],
	};
}

function answerOf(p: GuestProgram): int32 {
	const got = callGuest(p, "answer", []);
	if (!got.ok) { throw new Error(got.error); }
	return unboxInt(got.value.root) as int32;
}

test "a host app's own routines reach every interpreter of its guest: opened, saved and loaded, and compiled" {
	const made = openGuest(hostApp());
	assert made.ok, made.ok ? "" : made.error;
	const p = made.value;
	const loadedHere = loadGuest(p, "tests/platform/raiser/hostRoutine.ms");
	assert loadedHere.ok, loadedHere.ok ? "" : loadedHere.error.map((d) => d.message).join("\n");
	assert answerOf(p) === 42, `the opened guest called the host routine: ${answerOf(p)}`;
	const saved = saveGuest(p, "tests/platform/raiser/hostRoutine.ms");
	assert saved.ok, saved.ok ? "" : saved.error.map((d) => d.message).join("\n");
	const copy = openGuest(hostApp());
	assert copy.ok, copy.ok ? "" : copy.error;
	const got = loadSavedGuest(copy.value, saved.value);
	assert got.ok, got.ok ? "" : got.error.map((d) => d.message).join("\n");
	assert answerOf(copy.value) === 42, "the saved program's new interpreter has the host routine";
	const compiled = compileGuest(hostApp(), "tests/platform/raiser/hostRoutine.ms");
	assert compiled.ok, compiled.ok ? "" : compiled.error.map((d) => d.message).join("\n");
	closeGuest(p);
	closeGuest(copy.value);
}

test "a host routine named as one Neon gives every guest is refused by name" {
	const made = openGuest({ projectRoot: ".", routines: [{ name: "ui.setStyle", signature: "", routine: (call: HostCall, a: RaiserValue[]): RaiserValue => boxInt(0) }] });
	assert !made.ok && made.error === "openGuest: the host routine ui.setStyle is one Neon gives every guest", made.ok ? "opened" : made.error;
}

test "a guest saved for another OS does not load on this one, and the refusal names the OS it was saved for" {
	const saved = saveGuest(loaded(opened(), "app.ms"), "tests/platform/raiser/app.ms", "ios");
	assert saved.ok, saved.ok ? "" : saved.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n");
	const got = loadSavedGuest(opened(), saved.value);
	assert !got.ok && got.error[0].message.includes("saved for ios"), got.ok ? "loaded" : got.error[0].message;
}

// A guest project of its own, built with Neon Refresh's module pass under -d:refresh, as a phone preview's app is.
const HOT_DIR = "out/raiserHot";

function neonPath(rel: string): string { return `${realpath(".").split("\\").join("/")}/${rel}`; }

function written(path: string, text: string): void {
	const done = writeFile(path, text);
	if (!done.ok) { throw new Error(`${path}: ${done.error.message}`); }
}

let refreshInBuild = true;

function writeHot(label: string, boxFields: string, setup: string = ""): void {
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

class Box { ${boxFields} }

export function boxed(): int32 { return new Box().a; }

export function Counter(): NeonNode {
	${setup}
	const [count, setCount] = createSignal<int32>(0);
	const inc: (e: NeonEvent) => void = (e: NeonEvent): void => { setCount(count() + 1); };
	return <View>
		<Text>${label}</Text>
		<Pressable onPress={inc}><Text>{\`count \${count()}\`}</Text></Pressable>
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

function messages(r: Result<int32, Diagnostic[]>): string {
	return r.ok ? "" : r.error.map((d) => d.message).join("\n");
}

function writeReaders(counterText: string, label: string): void {
	mkdir("out");
	mkdir(HOT_DIR);
	written(`${HOT_DIR}/build.ms`, `const config = { deps: { neon: "file:${neonPath("")}" }, globalImports: [{ from: "${neonPath("src/converters")}", modulePass: "refreshPass" }], defines: { refresh: true } };\nexport default config;\n`);
	written(`${HOT_DIR}/app.ms`, `import { mountGuest } from "${neonPath("src/platform/raiser/guest")}";
import { onRefreshDone, RefreshDone } from "${neonPath("src/render/refresh")}";
import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text } from "${neonPath("src/components/primitives")}";
import { Counter, LABEL } from "./view";

export { raiserDispatch, raiserDispose } from "${neonPath("src/platform/raiser/guest")}";

let remounted: int32 = 0;
onRefreshDone((r: RefreshDone): void => { remounted += r.summary.rebuilt + r.summary.remounted; });
export function takeRemounted(): int32 { const n = remounted; remounted = 0; return n; }

function App(): NeonNode {
	return <View><Text>{LABEL}</Text><Counter /></View>;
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
}

test "an edit inside an imported component remounts that component alone, and an edit to a value its importer reads remounts the importer" {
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
	assert insideRemounts === 1, `only Counter rebuilds, not App that renders it: ${insideRemounts}`;
	writeReaders("count v2", "label v2");
	const value = refreshSavedGuest(phone, hotBytes(editor));
	assert value.ok, messages(value);
	assert mockToString(root).includes("label v2"), mockToString(root);
	const valueRemounts = remounts();
	assert valueRemounts === 1, `App, which reads LABEL, rebuilds: ${valueRemounts}`;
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
