import { Accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { createStyles } from "../../src/macros/ui/style";
import { NeonNode } from "../../src/render/node";
import { HostNode, mockHost, mockNode, mockToString, render } from "../../src/render/host";

struct Spot { name: string; up: boolean; }

// The names the element macro's own output used to take from the file around it.
const place = (): string => "here";
function mountChild(): string { return "child"; }

const styles = createStyles({ box: { width: 20 } });

function Card(props: { spot: Accessor<Spot> }): NeonNode {
	const host = (): Spot => props.spot();
	const parent = (): string => host().name + "'s";
	const before: Spot = { name: "first", up: false };
	const bindAttr = "attr";
	const bindText = "read";
	return <>
		<p title={host().up ? "up" : "down"} class={place()}>{host().name}</p>
		<Show when={host().up}><b class={bindAttr}>{parent()} {before.name} {mountChild()} {bindText}</b></Show>
	</>;
}

test "a component's own place, host, parent and before are read as the author wrote them" {
	const [spot, setSpot] = createSignal<Spot>({ name: "a", up: false });
	const root = mockNode("root");
	render(element(<Card spot={spot()} />), mockHost(), root as unknown as HostNode);
	assert mockToString(root) === "<root><p title=\"down\" class=\"here\">a</p></root>", mockToString(root);
	setSpot({ name: "b", up: true });
	flush();
	assert mockToString(root) === "<root><p title=\"up\" class=\"here\">b</p><b class=\"attr\">b's first child read</b></root>", mockToString(root);
}

test "a sheet needs createStyles alone in scope" {
	assert styles.box.width === 20;
}
