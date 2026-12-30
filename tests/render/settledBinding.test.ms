import { el, text, dynText, NeonNode } from "../../src/render/node";
import { Host, HostNode, MockNode, mockHost, mockToString, render, bindText, bindAttr } from "../../src/render/host";
import { createSignal } from "../../src/core/signal";
import { createAsyncMemo } from "../../src/core/memo";
import { createRenderEffect } from "../../src/core/effect";
import { createRoot } from "../../src/core/owner";
import { getOwner, flush } from "../../src/core/runtime";
import { Computation, Cleanup } from "../../src/core/types";
import { Loading, Show } from "../../src/macros/ui/flow";
import { element } from "../../src/macros/ui/element";
import { Gate, gated, release } from "../core/asyncClock";

test "a binding that read nothing writes once and leaves the owner tree" {
	const host = mockHost();
	const root = host.createElement("root");
	const label = host.createText("");
	host.append(root, label);
	createRoot((dispose) => {
		bindAttr(host, root, "title", (): string | null => "fixed");
		bindText(host, label, (): string => "words");
		const owner = getOwner() as Computation;
		assert owner.firstChild === null, "neither binding is kept";
		dispose();
	});
	const shown = mockToString(root as unknown as MockNode);
	assert shown.includes("fixed") && shown.includes("words"), "both were written: " + shown;
}

test "a binding that read a signal stays beside the ones that left, and follows it" {
	const [n, setN] = createSignal<int32>(1);
	let reads = 0;
	const host = mockHost();
	const root = host.createElement("root");
	const shown = (): string => mockToString(root as unknown as MockNode);
	const app: NeonNode = el("p", [], [], (h: Host, parent: HostNode, before: HostNode | null): void => {
		dynText((): string => "a")(h, parent, before);
		dynText((): string => { reads += 1; return n().toString(); })(h, parent, before);
		dynText((): string => "b")(h, parent, before);
	});
	const dispose = render(app, host, root);
	assert shown().includes("a1b"), "mounted: " + shown();
	setN(2);
	flush();
	assert shown().includes("a2b"), "followed: " + shown();
	dispose();
	setN(3);
	flush();
	assert reads === 2, "a disposed binding is quiet: " + reads.toString();
}

test "a binding made while a Loading shows its fallback is written at the reveal although it read nothing" {
	const gate = new Gate();
	const [open, setOpen] = createSignal(false);
	const host = mockHost();
	const root = host.createElement("root");
	const shown = (): string => mockToString(root as unknown as MockNode);
	const late: NeonNode = el("i", [], [], dynText((): string => "fixed"));
	const app: NeonNode = (h: Host, parent: HostNode, before: HostNode | null): void => {
		const data = createAsyncMemo((p: int32 | null): Promise<int32> => gated(gate, 7));
		const content: NeonNode = element(<div><p>{data()}</p><Show when={open()}>{late}</Show></div>);
		Loading({ children: content, fallback: el("b", [], [], text("loading")) })(h, parent, before);
	};
	const dispose = render(app, host, root);
	setOpen(true);
	flush();
	assert shown() === "<root><b>loading</b></root>", "waiting: " + shown();
	await release(gate);
	flush();
	assert shown() === "<root><div><p>7</p><i>fixed</i></div></root>", "revealed with both: " + shown();
	dispose();
}

test "an effect that read nothing but returned a cleanup is kept until its owner goes" {
	let cleaned = 0;
	createRoot((dispose) => {
		createRenderEffect<int32>((p: int32 | null): int32 => 1, (v: int32, p: int32 | null): Cleanup | null => (): void => { cleaned += 1; });
		assert cleaned === 0, "the cleanup waits";
		dispose();
	});
	assert cleaned === 1, "it ran once with its owner: " + cleaned.toString();
}
