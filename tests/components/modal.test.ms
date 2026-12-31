import { flush } from "../../src/core/runtime";
import { createSignal } from "../../src/core/signal";
import { createContext, useContext } from "../../src/render/context";
import { sleepAsync } from "std/core/promise";
import { element } from "../../src/macros/ui/element";

import { Style } from "../../src/render/style";
import { Host, HostNode, MockNode, mockNode, mockHost, render, fireEvent, mockToString } from "../../src/render/host";
import { Text, View } from "../../src/components/primitives";
import { Modal } from "../../src/components/modal";
import { Portal, overlayRootOf } from "../../src/render/portal";
import { Dialog } from "../../src/components/dialog";

function firstTag(parent: MockNode, tag: string): MockNode {
	for (const c of parent.children) {
		if (c.tag === tag) { return c; }
	}
	throw "no <" + tag + "> under <" + parent.tag + ">";
}

function overlayOf(host: Host): MockNode {
	return (overlayRootOf(host) as (n: HostNode) => HostNode)(mockNode("any") as unknown as HostNode) as unknown as MockNode;
}

test "a visible Modal mounts its children into the overlay root above the app, and unmounts them when hidden" {
	const [open, setOpen] = createSignal(false);
	const host = mockHost();
	const root: MockNode = mockNode("root");
	render(element(<View><Text>app</Text><Modal visible={open()} animationType="fade"><Text>sheet</Text></Modal></View>), host, root as unknown as HostNode);
	const overlay = overlayOf(host);
	assert mockToString(overlay) === "<overlay></overlay>", "hidden: " + mockToString(overlay);
	setOpen(true);
	flush();
	assert mockToString(overlay) === "<overlay><modal animationType=\"fade\"><text>sheet</text></modal></overlay>", "shown: " + mockToString(overlay);
	assert mockToString(root).indexOf("sheet") < 0, "nothing lands in the app tree: " + mockToString(root);
	const box = overlay.children[0].style as Style;
	assert box.position === "absolute" && box.top === 0 && box.bottom === 0 && box.zIndex === 1000 && box.backgroundColor !== "transparent", "fills, stacks above, opaque";
	setOpen(false);
	flush();
	assert mockToString(overlay) === "<overlay></overlay>", "hidden again: " + mockToString(overlay);
}

test "a transparent Modal routes onRequestClose, and onShow and onDismiss follow the presentation" {
	const [open, setOpen] = createSignal(true);
	const [log, setLog] = createSignal("");
	const host = mockHost();
	const root: MockNode = mockNode("root");
	render(element(<Modal visible={open()} transparent={true}
		onShow={(): void => { setLog(log() + "show;"); }}
		onDismiss={(): void => { setLog(log() + "dismiss;"); }}
		onRequestClose={(): void => { setLog(log() + "close;"); setOpen(false); }}><Text>dialog</Text></Modal>), host, root as unknown as HostNode);
	const overlay = overlayOf(host);
	assert (overlay.children[0].style as Style).backgroundColor === "transparent", "transparent";
	await sleepAsync(20);
	fireEvent(overlay.children[0], "onRequestClose");
	flush();
	await sleepAsync(20);
	assert log() === "show;close;dismiss;", "events: " + log();
	assert overlay.children.length === 0, "closed";
}

test "a Modal closed before its onShow was due never says it is shown" {
	const [open, setOpen] = createSignal(true);
	let log = "";
	render(element(<Modal visible={open()} onShow={(): void => { log += "show;"; }} onDismiss={(): void => { log += "dismiss;"; }}><Text>dialog</Text></Modal>),
		mockHost(), mockNode("root") as unknown as HostNode);
	setOpen(false);
	flush();
	await sleepAsync(20);
	assert log === "dismiss;", "events: " + log;
}

interface Tone {
	name: string;
}

test "a Portal keeps its owner's context and mounts into a named node" {
	const T = createContext<Tone>({ name: "plain" });
	const target = mockNode("target");
	const root: MockNode = mockNode("root");
	render(element(<T value={{ name: "dark" }}><View><Portal mount={target as unknown as HostNode}><Text>{useContext(T).name}</Text></Portal></View></T>), mockHost(), root as unknown as HostNode);
	assert mockToString(target) === "<target><view><text>dark</text></view></target>", "portal: " + mockToString(target);
	assert mockToString(root) === "<root><view></view></root>", "the app tree keeps no node: " + mockToString(root);
}

test "Portal styles its physical container reactively and releases it with its owner" {
	const [width, setWidth] = createSignal<float64>(100);
	const host = mockHost();
	const root = mockNode("root");
	const dispose = render(element(<View style={{ width: 20, height: 20, overflow: "hidden" }}>
		<Portal style={{ position: "absolute", top: 0, left: 0, width: width(), height: 50 }}><Text>floating</Text></Portal>
	</View>), host, root as unknown as HostNode);
	const overlay = overlayOf(host);
	assert mockToString(root).indexOf("floating") < 0;
	const box = overlay.children[0];
	assert box.style !== null;
	assert (box.style as Style).position === "absolute" && (box.style as Style).width === 100;
	setWidth(200);
	flush();
	assert (box.style as Style).width === 200;
	dispose();
	assert overlay.children.length === 0;
	setWidth(300);
	flush();
	assert overlay.children.length === 0;
}

test "Modal hides exactly once when its physical overlay root is also the logical render parent" {
	const [open, setOpen] = createSignal(true);
	const host = mockHost();
	const root = mockNode("root");
	host.features.overlayRoot = (node: HostNode): HostNode => root as unknown as HostNode;
	const dispose = render(element(<Modal visible={open()}><Text>same root</Text></Modal>), host, root as unknown as HostNode);
	assert mockToString(root).indexOf("same root") >= 0;
	setOpen(false);
	flush();
	assert mockToString(root) === "<root></root>";
	setOpen(true);
	flush();
	assert mockToString(root).indexOf("same root") >= 0;
	dispose();
	assert mockToString(root) === "<root></root>";
}

test "a Dialog inside a Modal mounts in the modal node, so no empty modal node stacks above it" {
	const host = mockHost();
	const root: MockNode = mockNode("root");
	render(element(<Modal visible={true}><Dialog visible={true} title="Pick"><Text>body</Text></Dialog></Modal>), host, root as unknown as HostNode);
	const overlay = overlayOf(host);
	assert overlay.children.length === 1 && overlay.children[0].tag === "modal", "the overlay holds only the modal: " + mockToString(overlay);
	assert mockToString(overlay.children[0]).indexOf("body") > 0, "the dialog is inside it: " + mockToString(overlay);
}

test "a Portal with no mount inside a Modal mounts in the modal node, and one beside it still reaches the overlay root" {
	const host = mockHost();
	const root: MockNode = mockNode("root");
	render(element(<View>
		<Modal visible={true}><Text>sheet</Text><Portal><Text>inner</Text></Portal></Modal>
		<Portal><Text>outer</Text></Portal>
	</View>), host, root as unknown as HostNode);
	const overlay = overlayOf(host);
	const modal = firstTag(overlay, "modal");
	assert mockToString(modal).indexOf("inner") > 0, "inner is in the modal: " + mockToString(overlay);
	assert mockToString(modal).indexOf("outer") < 0 && mockToString(overlay).indexOf("outer") > 0, "outer stays in the overlay: " + mockToString(overlay);
}
