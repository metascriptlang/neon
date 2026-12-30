import { Accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Errored, Loading, Show } from "../../src/macros/ui/flow";
import { NeonNode } from "../../src/render/node";
import { HostNode, MockNode, mockHost, mockNode, mockToString, render } from "../../src/render/host";

test "a disposed render whose outermost node is an Errored or a Loading takes their content out of the container" {
	const failed = (error: Accessor<Error>, reset: () => void): NeonNode => element(<p>failed</p>);
	const roots: MockNode[] = [mockNode("root"), mockNode("root")];
	const disposes = [
		render(element(<Errored fallback={failed}><p>content</p></Errored>), mockHost(), roots[0] as unknown as HostNode),
		render(element(<Loading><p>content</p></Loading>), mockHost(), roots[1] as unknown as HostNode),
	];
	const left: string[] = [];
	for (let i = 0; i < disposes.length; i += 1) {
		assert mockToString(roots[i]).includes("<p>content</p>"), "render " + i.toString() + " mounted " + mockToString(roots[i]);
		disposes[i]();
		if (roots[i].children.length > 0) { left.push(mockToString(roots[i])); }
	}
	assert left.length === 0, "left: " + left.join(" and ");
}

test "a disposed render takes out whichever of an outermost Errored's content and fallback is shown" {
	const [bad, setBad] = createSignal(false);
	const failed = (error: Accessor<Error>, reset: () => void): NeonNode => element(<><p>failed</p><i>why</i></>);
	const reading = (): string => { if (bad()) { throw new Error("bad"); } return "fine"; };
	const mount = (root: MockNode): (() => void) =>
		render(element(<Errored fallback={failed}><b>one</b><p>{reading()}</p></Errored>), mockHost(), root as unknown as HostNode);

	const root = mockNode("root");
	const stopFallback = mount(root);
	setBad(true);
	flush();
	assert mockToString(root).includes("<p>failed</p><i>why</i>"), mockToString(root);
	assert !mockToString(root).includes("one"), mockToString(root);
	stopFallback();
	assert mockToString(root) === "<root></root>", "fallback left " + mockToString(root);

	const stopContent = mount(root);
	setBad(false);
	flush();
	assert mockToString(root).includes("<b>one</b><p>fine</p>"), mockToString(root);
	stopContent();
	assert mockToString(root) === "<root></root>", "content left " + mockToString(root);
}

function Broken(): NeonNode { throw new Error("no mount"); }

test "a mount that throws after an outermost region has placed its rows leaves nothing of them" {
	const failed = (error: Accessor<Error>, reset: () => void): NeonNode => element(<p>failed</p>);
	const views: NeonNode[] = [
		element(<><Show when={true}><p>shown</p></Show><Broken /></>),
		element(<><Errored fallback={failed}><p>content</p></Errored><Broken /></>),
		element(<><Loading><p>content</p></Loading><Broken /></>),
	];
	const left: string[] = [];
	for (const view of views) {
		const root = mockNode("root");
		let thrown = "";
		try { render(view, mockHost(), root as unknown as HostNode); } catch (e) { thrown = e.message; }
		assert thrown === "no mount", thrown;
		if (root.children.length > 0) { left.push(mockToString(root)); }
	}
	assert left.length === 0, "left: " + left.join(" and ");
}
