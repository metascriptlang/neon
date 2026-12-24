import { render, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View, Void } from "../../src/components/primitives";
import { GuestProgram, GuestSlot, SlotHandle, openSlot, closeSlot, openGuest, loadGuest, callGuest, hostString } from "../../src/platform/raiser/native";
import { unboxFloat } from "msc/embed/index";
import { createVoidHost, VoidHost, VoidNode } from "../../src/platform/void/host";
import { WindowArea, windowHost, windowNode, deliverResize, deliverPointer, drainInput } from "../../src/platform/void/windowHost";
import { DevRef, DevScope, ScopeNode, openDevScope, scopePress, scopeTree } from "../../src/devtools/scope";
import { publishWindow, publishColorScheme, publishKeyboard, publishSafeArea } from "../../src/render/environment";
import { publishScale } from "../../src/api/dimensions";
import { createSignal } from "../../src/core/signal";
import { Host, TextSpan } from "../../src/render/hostTypes";
import { AreaKeyMod, AreaPointerKind } from "../../src/render/voidAreaHandle";
import { flush } from "../../src/core/runtime";
import { neonEvent } from "../../src/render/event";
import { Show } from "../../src/macros/ui/flow";
import { addFont } from "../../../void/src/void2d/font";

const errors: string[] = [];

function program(): GuestProgram {
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/app.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return p;
}

test "a guest onLayout that never settles is the program's error, not thrown from the host's frame, and the window keeps laying out" {
	const p = program();
	const vh = createVoidHost();
	const unmount = render(element(<View>
		<GuestSlot program={p} view="loopingLayout" />
	</View>), vh.host, vh.root as HostNode);
	let thrown = "";
	try { vh.layout(400.0, 300.0, 1.0); } catch (e) { thrown = e.message; }
	assert thrown === "", `the refusal escaped the frame: ${thrown}`;
	assert errors.length === 1 && errors[0].includes("still change the layout after 8 passes"), errors.join(" | ");
	unmount();
	vh.layout(300.0, 300.0, 1.0);
}

test "a guest that scrolls its own ScrollView hears onScroll once its call has returned, as a browser queues it" {
	errors.length = 0;
	const p = program();
	const vh = createVoidHost();
	const unmount = render(element(<View>
		<GuestSlot program={p} view="scrollingStrip" />
	</View>), vh.host, vh.root as HostNode);
	vh.layout(400.0, 300.0, 1.0);
	const jumped = callGuest(p, "jump", []);
	assert jumped.ok, jumped.ok ? "" : jumped.error;
	assert errors.length === 0, errors.join(" | ");
	assert unboxFloat(jumped.value.root) === -1, `onScroll ran inside the call that scrolled: ${unboxFloat(jumped.value.root)}`;
	const heard = callGuest(p, "heardScroll", []);
	assert heard.ok && unboxFloat(heard.value.root) === 40, heard.ok ? `heard ${unboxFloat(heard.value.root)}` : heard.error;
	unmount();
}

function textsUnder(vh: VoidHost, n: VoidNode, out: string[]): string[] {
	const spans = n.isText ? vh.tree.spansOf(n) : null;
	if (spans !== null) { out.push((spans as TextSpan[]).map((s: TextSpan): string => s.text).join("")); }
	for (const c of vh.tree.childrenOf(n)) { textsUnder(vh, c, out); }
	return out;
}

test "a guest's window is the box its slot is mounted in, at mount and as it changes, and the rest is the host's window" {
	errors.length = 0;
	const p = program();
	publishWindow(1000, 700);
	publishScale(2, 1.5);
	const vh = createVoidHost();
	const [width, setWidth] = createSignal<number>(400);
	const [shown, setShown] = createSignal<boolean>(false);
	const unmount = render(element(<View style={{ width: width(), height: 200 }}>
		<Show when={shown}><GuestSlot program={p} view="windowView" /></Show>
	</View>), vh.host, vh.root as HostNode);
	vh.layout(1000.0, 700.0, 1.0);
	const read = (): string => textsUnder(vh, vh.root as VoidNode, []).join(" | ");
	const direct = openSlot(p, "windowView", [], vh.host, vh.tree.childrenOf(vh.root as VoidNode)[0] as HostNode, null);
	assert read().includes("mounted 400x200"), `in a box already laid out: ${read()}`;
	closeSlot(direct);
	flush((): void => { setShown(true); });
	vh.layout(1000.0, 700.0, 1.0);
	assert read().includes("now 400x200"), read();
	assert read().includes("main 1000x700"), read();
	assert read().includes("2 1.5 light 0 0"), read();
	assert read().includes("side 20"), read();
	flush((): void => { setWidth(250); });
	vh.layout(1000.0, 700.0, 1.0);
	assert read().includes("now 250x200"), read();
	assert read().includes("side 10"), read();
	publishScale(3, 1);
	publishColorScheme("dark");
	publishSafeArea(44, 0, 0, 0);
	publishKeyboard(300);
	flush();
	assert read().includes("3 1 dark 44 300"), read();
	publishColorScheme("light");
	publishSafeArea(0, 0, 0, 0);
	publishKeyboard(0);
	assert errors.length === 0, errors.join(" | ");
	unmount();
	publishScale(1, 1);
	assert errors.length === 0, `after the slot left: ${errors.join(" | ")}`;
}

test "a guest's Modal fills its pane, and Escape reaches it while the focus is there, not in another pane" {
	errors.length = 0;
	const p = program();
	const vh = createVoidHost();
	const unmount = render(element(<View style={{ flexDirection: "row", width: 300, height: 100 }}>
		<View focusable={true} style={{ width: 100, height: 100 }} />
		<View focusable={true} style={{ width: 200, height: 100 }}><GuestSlot program={p} view="sheet" /></View>
	</View>), vh.host, vh.root as HostNode);
	vh.layout(300.0, 100.0, 1.0);
	const read = (): string => textsUnder(vh, vh.root as VoidNode, []).sort().join(" | ");
	const tagAt = (x: float32): string => (vh.hitAt(x, 90.0) as VoidNode).tag;
	const escape = (at: float32): void => {
		vh.pointerDown(at, 90.0, 1);
		vh.pointerUp(at, 90.0, 1);
		const e = neonEvent("keydown");
		e.key = "Escape";
		flush((): void => { vh.keyDown(e); });
	};
	assert errors.length === 0 && read() === "open | sheet", `${read()} ${errors.join(" | ")}`;
	assert tagAt(110.0) === "modal" && tagAt(290.0) === "modal" && tagAt(90.0) === "view", `${tagAt(110.0)} ${tagAt(290.0)} ${tagAt(90.0)}`;
	escape(10.0);
	assert read() === "open | sheet", `the focus is in the other pane: ${read()}`;
	escape(150.0);
	assert read() === "closed", read();
	unmount();
	vh.layout(300.0, 100.0, 1.0);
	assert errors.length === 0, errors.join(" | ");
}

function rootOf(scope: DevScope): ScopeNode {
	const t = scopeTree(scope, { maxNodes: 100 as int32, maxDepth: 20 as int32 });
	if (!t.ok) { throw new Error(t.error.detail); }
	return t.value.root;
}

function pressableIn(n: ScopeNode): DevRef | null {
	if (n.tag === "pressable") { return n.ref; }
	for (const c of n.children) {
		const found = pressableIn(c);
		if (found !== null) { return found; }
	}
	return null;
}

function says(n: ScopeNode, text: string): boolean {
	return n.text === text || n.children.some((c: ScopeNode): boolean => says(c, text));
}

test "a scoped press on a guest's Pressable reaches the guest, inside a pane that listens to presses and takes focus as neon-dock's do" {
	errors.length = 0;
	const p = program();
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font did not load"); }
	const areas: WindowArea[] = [];
	let dockHeard: int32 = 0;
	const unmount = render(element(<Void>
		<View style={{ width: 400, height: 300 }} focusable={true} onKeyDown={(): void => { dockHeard += 1; }}>
			<View style={{ width: 400, height: 300 }} onPointerDown={(): void => { dockHeard += 1; }}>
				<View style={{ width: 400, height: 300 }}><GuestSlot program={p} view="card" args={[hostString("guest")]} /></View>
			</View>
		</View>
	</Void>), windowHost({
		name: "guest in a pane",
		font: font.value,
		pixelWidth: (): int32 => 400 as int32,
		pixelHeight: (): int32 => 300 as int32,
		requestFrame: (): void => {},
		dirty: (): void => {},
		setImeRect: (x: int32, y: int32, w: int32, h: int32): void => {},
		opened: (area: WindowArea): void => { areas.push(area); },
		released: (area: WindowArea): void => {},
	}), windowNode("window"));
	const area = areas[0];
	deliverResize(area, 400 as int32, 300 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const under = (n: VoidNode): VoidNode => area.vh.tree.childrenOf(n)[0];
	const scope = openDevScope(area.vh.host, under(under(under(area.vh.root as VoidNode))) as unknown as HostNode);
	if (!scope.ok) { throw new Error("the scope did not open"); }
	assert says(rootOf(scope.value), "pressed 0"), "the guest is mounted in the scope";
	const pressed = scopePress(scope.value, pressableIn(rootOf(scope.value)) as DevRef);
	assert pressed.ok, pressed.ok ? "" : pressed.error.detail;
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	assert says(rootOf(scope.value), "pressed 1"), "the guest's onPress ran";
	assert dockHeard === 0 && errors.length === 0, `the pane heard ${dockHeard}; ${errors.join(" | ")}`;
	unmount();
}

test "a guest canvas keeps the middle and right buttons and Cmd with the wheel from the guest in its place" {
	errors.length = 0;
	const app = program();
	const made = openGuest({ projectRoot: "." });
	if (!made.ok) { throw new Error(made.error); }
	const editor = made.value;
	editor.onError = (message: string): void => { errors.push(message); };
	const read = loadGuest(editor, "tests/platform/raiser/editor.ms");
	if (!read.ok) { throw new Error(read.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	let inner: SlotHandle | null = null;
	editor.onPlace = (name: string, host: Host, node: HostNode): void => { inner = openSlot(app, "listener", [], host, node, null); };
	editor.onPlaceGone = (name: string): void => { closeSlot(inner as SlotHandle); };
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font did not load"); }
	const areas: WindowArea[] = [];
	const unmount = render(element(<Void><GuestSlot program={editor} view="canvas" /></Void>), windowHost({
		name: "guest canvas", font: font.value,
		pixelWidth: (): int32 => 400 as int32, pixelHeight: (): int32 => 300 as int32,
		requestFrame: (): void => {}, dirty: (): void => {},
		setImeRect: (x: int32, y: int32, w: int32, h: int32): void => {},
		opened: (area: WindowArea): void => { areas.push(area); }, released: (area: WindowArea): void => {},
	}), windowNode("window"));
	const area = areas[0];
	deliverResize(area, 400 as int32, 300 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const send = (kind: AreaPointerKind, button: int32, pressed: boolean, mods: BitSet<AreaKeyMod>): void => {
		deliverPointer(area, { kind, pixelX: 20.0, pixelY: 20.0, button, pressed, dx: 0.0, dy: kind === AreaPointerKind.Wheel ? -3.0 : 0.0, mods });
	};
	for (const button of [2 as int32, 1 as int32, 3 as int32]) {
		send(AreaPointerKind.Button, button, true, 0 as BitSet<AreaKeyMod>);
		send(AreaPointerKind.Button, button, false, 0 as BitSet<AreaKeyMod>);
	}
	send(AreaPointerKind.Wheel, 0 as int32, false, (0 as BitSet<AreaKeyMod>).incl(AreaKeyMod.Super));
	send(AreaPointerKind.Wheel, 0 as int32, false, 0 as BitSet<AreaKeyMod>);
	drainInput(area);
	const said = textsUnder(area.vh, area.vh.root as VoidNode, []).join(" | ");
	assert said === "heard down1 up1 wheel", said;
	assert errors.length === 0, errors.join(" | ");
	unmount();
}
