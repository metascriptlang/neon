// The Neon-drawn overlay and flow controls. Timers are the std timer on every lane, so a
// timed cell awaits past its deadline with wide margins and records into a signal: no
// mutable local is read after an await (tests/render/press.test.ms).

import { flush } from "../../src/core/runtime";
import { createSignal } from "../../src/core/signal";
import { sleepAsync } from "std/core/promise";
import { element } from "../../src/macros/ui/element";
import { Host, HostNode, MockNode, mockNode, mockHost, render, mockToString, fireEvent, fireTouch } from "../../src/render/host";
import { Style } from "../../src/render/style";
import { Text, View } from "../../src/components/primitives";
import { Snackbar } from "../../src/components/snackbar";
import { Toast, ToastHost, currentToast } from "../../src/components/toast";
import { Tooltip } from "../../src/components/tooltip";
import { Dialog, DialogAction } from "../../src/components/dialog";
import { BottomSheet } from "../../src/components/bottomSheet";
import { StepItem, Stepper } from "../../src/components/stepper";
import { NeonNode } from "../../src/render/node";
import { overlayRootOf } from "../../src/render/portal";

function screenHost(root: MockNode): Host {
	const host = mockHost();
	host.features.overlayRoot = (node: HostNode): HostNode => root as unknown as HostNode;
	return host;
}

function firstTag(parent: MockNode, tag: string): MockNode {
	for (const c of parent.children) {
		if (c.tag === tag) { return c; }
	}
	throw "no <" + tag + "> under <" + parent.tag + ">";
}

function lastTag(parent: MockNode, tag: string): MockNode {
	for (let i = parent.children.length - 1; i >= 0; i -= 1) {
		if (parent.children[i].tag === tag) { return parent.children[i]; }
	}
	throw "no <" + tag + "> under <" + parent.tag + ">";
}

test "Snackbar shows a bottom alert with its action, and the action dismisses it" {
	const [open, setOpen] = createSignal(false);
	const [log, setLog] = createSignal("");
	const root: MockNode = mockNode("root");
	render(element(<Snackbar visible={open()} message="Saved" actionLabel="Undo"
		onActionPress={(): void => { setLog((p: string): string => p + "undo;"); }}
		onDismiss={(): void => { setLog((p: string): string => p + "dismiss;"); setOpen(false); }} />), screenHost(root), root as unknown as HostNode);
	assert mockToString(root) === "<root></root>", "hidden: " + mockToString(root);
	setOpen(true);
	flush();
	assert mockToString(root) === "<root><view class=\"neon-screen-overlay\" accessibilityLabel=\"Saved\" accessibilityRole=\"alert\"><view><text>Saved</text></view><pressable accessible=\"true\" accessibilityLabel=\"Undo\" accessibilityRole=\"button\"><text>UNDO</text></pressable></view></root>", "shown: " + mockToString(root);
	const bar = firstTag(root, "view");
	const layer = bar.style as Style;
	assert layer.position === "absolute" && layer.bottom === 8 && layer.backgroundColor === "#323232", "pinned to the bottom";
	fireEvent(bar.children[1], "onPress");
	flush();
	assert log() === "undo;dismiss;", "action: " + log();
	assert mockToString(root) === "<root></root>", "dismissed: " + mockToString(root);
}

test "Snackbar dismisses itself after its duration and not while hidden" {
	const [open, setOpen] = createSignal(false);
	const [dismissed, setDismissed] = createSignal(0);
	const root: MockNode = mockNode("root");
	render(element(<Snackbar visible={open()} duration={120}
		onDismiss={(): void => { setDismissed((p: int32): int32 => p + 1); setOpen(false); }}><Text>Archived</Text></Snackbar>), screenHost(root), root as unknown as HostNode);
	await sleepAsync(200);
	assert dismissed() === 0, "no timer while hidden";
	setOpen(true);
	flush();
	assert mockToString(root) === "<root><view class=\"neon-screen-overlay\" accessibilityLabel=\"\" accessibilityRole=\"alert\"><view><text>Archived</text></view></view></root>", "children: " + mockToString(root);
	await sleepAsync(40);
	assert dismissed() === 0, "too early";
	await sleepAsync(160);
	assert dismissed() === 1 && mockToString(root) === "<root></root>", "auto-dismissed: " + dismissed().toString();
	setOpen(true);
	flush();
	setOpen(false);
	flush();
	await sleepAsync(200);
	assert dismissed() === 1, "hiding clears the timer: " + dismissed().toString();
}

test "Snackbar takes paper's action object and an accent colour" {
	const [log, setLog] = createSignal("");
	const root: MockNode = mockNode("root");
	render(element(<Snackbar visible={true} message="Deleted" actionColor="#ffcc80"
		action={{ label: "Retry", onPress: (): void => { setLog((p: string): string => p + "retry;"); } }}
		onDismiss={(): void => { setLog((p: string): string => p + "dismiss;"); }} />), screenHost(root), root as unknown as HostNode);
	const button = firstTag(root, "view").children[1];
	assert mockToString(button) === "<pressable accessible=\"true\" accessibilityLabel=\"Retry\" accessibilityRole=\"button\"><text>RETRY</text></pressable>", "action: " + mockToString(button);
	assert (button.children[0].style as Style).color === "#ffcc80", "accent";
	fireEvent(button, "onPress");
	flush();
	assert log() === "retry;dismiss;", "presses: " + log();
}

test "Toast.show reaches the ToastHost, Toast.hide and the timer take it away" {
	const root: MockNode = mockNode("root");
	render(element(<ToastHost />), screenHost(root), root as unknown as HostNode);
	assert mockToString(root) === "<root></root>", "idle: " + mockToString(root);
	Toast.show({ text1: "Saved", text2: "Draft stored", type: "success" });
	flush();
	assert mockToString(root) === "<root><view class=\"neon-screen-overlay\"><view accessibilityLabel=\"Saved, Draft stored\" accessibilityRole=\"alert\"><view></view><view><text>Saved</text><text>Draft stored</text></view></view></view></root>", "shown: " + mockToString(root);
	const layer = firstTag(root, "view");
	assert (layer.style as Style).bottom === 40 && (layer.style as Style).position === "absolute", "near the bottom";
	assert (layer.children[0].children[0].style as Style).backgroundColor === "#4caf50", "success dot";
	Toast.hide();
	flush();
	assert mockToString(root) === "<root></root>", "hidden: " + mockToString(root);
	Toast.show({ text1: "Offline", type: "error", position: "top", visibilityTime: 120 });
	flush();
	assert mockToString(root) === "<root><view class=\"neon-screen-overlay\"><view accessibilityLabel=\"Offline\" accessibilityRole=\"alert\"><view></view><view><text>Offline</text></view></view></view></root>", "one line: " + mockToString(root);
	assert (firstTag(root, "view").style as Style).top === 40, "top position";
	await sleepAsync(40);
	assert currentToast() !== null, "still up";
	await sleepAsync(160);
	assert currentToast() === null && mockToString(root) === "<root></root>", "timed out: " + mockToString(root);
}

test "a second Toast.show replaces the first and restarts the timer" {
	const root: MockNode = mockNode("root");
	render(element(<ToastHost />), screenHost(root), root as unknown as HostNode);
	Toast.show({ text1: "One", visibilityTime: 150 });
	flush();
	await sleepAsync(100);
	Toast.show({ text1: "Two", visibilityTime: 150 });
	flush();
	await sleepAsync(100);
	assert mockToString(root).indexOf("<text>Two</text>") > 0, "replaced and still up: " + mockToString(root);
	Toast.show({ text1: "Sticky", autoHide: false, visibilityTime: 50 });
	flush();
	await sleepAsync(120);
	assert mockToString(root).indexOf("<text>Sticky</text>") > 0, "autoHide false stays";
	Toast.hide();
	flush();
	assert currentToast() === null, "hidden";
}

test "Tooltip shows its title above the child on a long press and leaves after the release" {
	const root: MockNode = mockNode("root");
	render(element(<Tooltip title="Delete" enterTouchDelay={60} leaveTouchDelay={120}>
		<Text>trash</Text>
	</Tooltip>), screenHost(root), root as unknown as HostNode);
	const wrapper = root.children[0];
	assert mockToString(root) === "<root><pressable accessible=\"true\" accessibilityHint=\"Delete\"><text>trash</text></pressable></root>", "idle: " + mockToString(root);
	fireTouch(wrapper, "onTouchStart", 10, 10, 6000);
	flush();
	await sleepAsync(20);
	assert mockToString(wrapper).indexOf("<view>") < 0, "not before the enter delay";
	await sleepAsync(150);
	assert mockToString(wrapper) === "<pressable accessible=\"true\" accessibilityHint=\"Delete\"><text>trash</text><view><text>Delete</text></view></pressable>", "bubble: " + mockToString(wrapper);
	const bubble = firstTag(wrapper, "view").style as Style;
	assert bubble.position === "absolute" && bubble.top === -40 && bubble.backgroundColor === "#616161", "above the child";
	fireTouch(wrapper, "onTouchEnd", 10, 10, 6200);
	flush();
	await sleepAsync(40);
	assert mockToString(wrapper).indexOf("<view>") > 0, "stays for the leave delay";
	await sleepAsync(160);
	assert mockToString(wrapper) === "<pressable accessible=\"true\" accessibilityHint=\"Delete\"><text>trash</text></pressable>", "left: " + mockToString(wrapper);
}

test "Dialog lays a scrim under a titled card, and the scrim and the actions dismiss it" {
	const [open, setOpen] = createSignal(false);
	const [log, setLog] = createSignal("");
	const root: MockNode = mockNode("root");
	render(element(<Dialog visible={open()} title="Discard draft?"
		onDismiss={(): void => { setLog((p: string): string => p + "dismiss;"); setOpen(false); }}
		actions={<View>
			<DialogAction label="Cancel" onPress={(): void => { setLog(log() + "cancel;"); setOpen(false); }} />
			<DialogAction label="Discard" color="#b3261e" onPress={(): void => { setLog(log() + "discard;"); }} />
		</View>}>
		<Text>The draft will be lost.</Text>
	</Dialog>), screenHost(root), root as unknown as HostNode);
	assert mockToString(root) === "<root></root>", "hidden: " + mockToString(root);
	setOpen(true);
	flush();
	assert mockToString(root) === "<root><view class=\"neon-screen-overlay\"><pressable accessible=\"true\" accessibilityLabel=\"Dismiss\"></pressable><view accessibilityLabel=\"Discard draft?\" accessibilityRole=\"alert\"><text accessibilityRole=\"header\">Discard draft?</text><view><text>The draft will be lost.</text></view><view><view><pressable accessible=\"true\" accessibilityLabel=\"Cancel\" accessibilityRole=\"button\"><text>Cancel</text></pressable><pressable accessible=\"true\" accessibilityLabel=\"Discard\" accessibilityRole=\"button\"><text>Discard</text></pressable></view></view></view></view></root>", "shown: " + mockToString(root);
	const layer = firstTag(root, "view");
	assert (layer.style as Style).position === "absolute", "native and mock dialog layer";
	const scrim = firstTag(layer, "pressable");
	const scrimStyle = scrim.style as Style;
	assert scrimStyle.backgroundColor === "#000000" && scrimStyle.opacity === 0.5 && scrimStyle.position === "absolute", "scrim";
	const card = firstTag(layer, "view");
	assert (card.style as Style).borderRadius === 28 && (card.style as Style).backgroundColor === "#ffffff", "card";
	fireEvent(scrim, "onPress");
	flush();
	assert log() === "dismiss;" && mockToString(root) === "<root></root>", "scrim dismissed: " + log();
	setOpen(true);
	flush();
	const actions = firstTag(lastTag(firstTag(firstTag(root, "view"), "view"), "view"), "view");
	fireEvent(actions.children[1], "onPress");
	flush();
	fireEvent(actions.children[0], "onPress");
	flush();
	assert log() === "dismiss;discard;cancel;", "actions: " + log();
	assert mockToString(root) === "<root></root>", "cancel closed it";
}

test "a Dialog that is not dismissable ignores the scrim" {
	const [log, setLog] = createSignal("");
	const root: MockNode = mockNode("root");
	render(element(<Dialog visible={true} dismissable={false} onDismiss={(): void => { setLog("dismiss"); }}>
		<Text>Working</Text>
	</Dialog>), screenHost(root), root as unknown as HostNode);
	assert mockToString(root) === "<root><view class=\"neon-screen-overlay\"><pressable accessible=\"true\" accessibilityLabel=\"Dismiss\"></pressable><view accessibilityLabel=\"\" accessibilityRole=\"alert\"><view><text>Working</text></view></view></view></root>", "untitled: " + mockToString(root);
	fireEvent(firstTag(firstTag(root, "view"), "pressable"), "onPress");
	flush();
	assert log() === "", "scrim ignored: " + log();
}

test "BottomSheet docks a handled sheet at the bottom and the scrim dismisses it" {
	const [open, setOpen] = createSignal(true);
	const [dismissed, setDismissed] = createSignal(0);
	const root: MockNode = mockNode("root");
	render(element(<BottomSheet visible={open()} height={240} accessibilityLabel="Share"
		onDismiss={(): void => { setDismissed(dismissed() + 1); setOpen(false); }}>
		<Text>Copy link</Text>
	</BottomSheet>), screenHost(root), root as unknown as HostNode);
	assert mockToString(root) === "<root><view class=\"neon-screen-overlay\"><pressable accessible=\"true\" accessibilityLabel=\"Dismiss\"></pressable><view accessibilityLabel=\"Share\"><view></view><view><text>Copy link</text></view></view></view></root>", "shown: " + mockToString(root);
	const layer = firstTag(root, "view");
	assert (layer.style as Style).justifyContent === "flex-end" && (layer.style as Style).position === "absolute", "docked";
	const sheet = firstTag(layer, "view");
	assert (sheet.style as Style).height === 240 && (sheet.style as Style).borderRadius === 28, "sheet";
	const handle = sheet.children[0].style as Style;
	assert handle.width === 32 && handle.height === 4, "drag handle";
	fireEvent(firstTag(layer, "pressable"), "onPress");
	flush();
	assert dismissed() === 1 && mockToString(root) === "<root></root>", "dismissed";
}

test "Stepper numbers its steps, checks the done ones and drives the active step's controls" {
	const [current, setCurrent] = createSignal<int32>(1);
	const [log, setLog] = createSignal("");
	const root: MockNode = mockNode("root");
	const steps: StepItem[] = [
		{ title: "Cart" },
		{ title: "Shipping", subtitle: "Address and speed" },
		{ title: "Pay" },
	];
	render(element(<Stepper steps={steps} currentStep={current()}
		renderContent={(i: int32): NeonNode => <Text>{"body " + i.toString()}</Text>}
		onStepTapped={(i: int32): void => { setLog(log() + "tap" + i.toString() + ";"); setCurrent(i); }}
		onStepContinue={(): void => { setLog(log() + "continue;"); setCurrent(current() + 1); }}
		onStepCancel={(): void => { setLog((p: string): string => p + "cancel;"); }} />), screenHost(root), root as unknown as HostNode);
	const text = mockToString(root);
	assert text.indexOf("<pressable accessible=\"true\" accessibilityLabel=\"Cart, step 1 of 3, completed\" accessibilityRole=\"button\"><view><text>✓</text></view>") > 0, "done: " + text;
	assert text.indexOf("<pressable accessible=\"true\" accessibilityLabel=\"Shipping, step 2 of 3\" accessibilityRole=\"button\"><view><text>2</text></view><view><text>Shipping</text><text>Address and speed</text></view></pressable>") > 0, "active: " + text;
	assert text.indexOf("<text>body 1</text><view><pressable accessible=\"true\" accessibilityLabel=\"Continue\" accessibilityRole=\"button\"><text>Continue</text></pressable><pressable accessible=\"true\" accessibilityLabel=\"Cancel\" accessibilityRole=\"button\"><text>Cancel</text></pressable></view>") > 0, "body and controls: " + text;
	assert text.indexOf("body 0") < 0 && text.indexOf("body 2") < 0, "only the active body";
	const steps0 = firstTag(root, "view");
	const pay = lastTag(steps0, "view");
	const payHeader = firstTag(pay, "pressable");
	assert (firstTag(payHeader, "view").style as Style).backgroundColor === "#9e9e9e", "upcoming circle is grey";
	const shipping = steps0.children[1];
	assert (firstTag(firstTag(shipping, "pressable"), "view").style as Style).backgroundColor === "#2196f3", "active circle is the accent";
	const controls = firstTag(lastTag(lastTag(shipping, "view"), "view"), "view");
	fireEvent(controls.children[1], "onPress");
	flush();
	fireEvent(controls.children[0], "onPress");
	flush();
	assert log() === "cancel;continue;", "controls: " + log();
	assert mockToString(root).indexOf("<text>body 2</text>") > 0 && mockToString(root).indexOf("Shipping, step 2 of 3, completed") > 0, "advanced: " + mockToString(root);
	fireEvent(payHeader, "onPress");
	flush();
	fireEvent(firstTag(steps0.children[0], "pressable"), "onPress");
	flush();
	assert log() === "cancel;continue;tap2;tap0;", "taps: " + log();
	assert mockToString(root).indexOf("<text>body 0</text>") > 0 && mockToString(root).indexOf("✓") < 0, "back to the first: " + mockToString(root);
}

test "screen overlays escape a clipped ancestor and disappear with visibility and ownership" {
	const [open, setOpen] = createSignal(true);
	const host = mockHost();
	const root = mockNode("root");
	const dispose = render(element(<View style={{ width: 20, height: 20, overflow: "hidden" }}>
		<Dialog visible={open()} title="Floating dialog"><Text>Dialog content</Text></Dialog>
		<BottomSheet visible={open()} height={240}><Text>Sheet content</Text></BottomSheet>
		<Snackbar visible={open()} message="Floating snackbar" />
		<ToastHost />
	</View>), host, root as unknown as HostNode);
	const overlay = (overlayRootOf(host) as (node: HostNode) => HostNode)(root as unknown as HostNode) as unknown as MockNode;
	Toast.show({ text1: "Floating toast", autoHide: false });
	flush();
	assert mockToString(root) === "<root><view></view></root>", "app: " + mockToString(root);
	const floating = mockToString(overlay);
	assert floating.indexOf("Dialog content") >= 0 && floating.indexOf("Sheet content") >= 0;
	assert floating.indexOf("Floating snackbar") >= 0 && floating.indexOf("Floating toast") >= 0;
	assert overlay.children.length === 4;
	setOpen(false);
	flush();
	Toast.hide();
	flush();
	assert overlay.children.length === 0;
	setOpen(true);
	flush();
	Toast.show({ text1: "Unmounted toast", autoHide: false });
	flush();
	dispose();
	assert overlay.children.length === 0;
	Toast.hide();
	setOpen(false);
	flush();
	assert overlay.children.length === 0;
}
