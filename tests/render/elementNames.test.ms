import { Accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show, Show as When } from "../../src/macros/ui/flow";
import { createStyles } from "../../src/macros/ui/style";
import { NeonNode as Page } from "../../src/render/node";
import { HostNode as RootNode, MockNode, mockHost, mockNode, mockToString, render } from "../../src/render/host";
import { createTheme } from "../../src/macros/ui/theme";

struct Spot { name: string; up: boolean; }

// The names the element macro's own output used to take from the file around it.
const place = (): string => "here";
function mountChild(): string { return "child"; }

const styles = createStyles({ box: { width: 20 } });

function Card(props: { spot: Accessor<Spot> }): Page {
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
	render(element(<Card spot={spot()} />), mockHost(), root as unknown as RootNode);
	assert mockToString(root) === "<root><p title=\"down\" class=\"here\">a</p></root>", mockToString(root);
	setSpot({ name: "b", up: true });
	flush();
	assert mockToString(root) === "<root><p title=\"up\" class=\"here\">b</p><b class=\"attr\">b's first child read</b></root>", mockToString(root);
}

test "a sheet needs createStyles alone in scope" {
	assert styles.box.width === 20;
}

interface Host { name: string; }
struct HostNode { port: int32; }
struct NeonNode { up: boolean; }
const accessor = "a server";
const applyRef = "applied";
const setupRef = "set up";
const composeRefs = "composed";
const themeOf = "dark";
const theme = createTheme({ gap: 8 });

let seen = "";
const note = (label: string): (node: RootNode) => void => (node: RootNode): void => { seen = seen + label + mockToString(node as unknown as MockNode); };

function Label(props: { text: Accessor<string> }): Page { return <b>{props.text()}</b>; }

function Rule(): Page { return <hr />; }

function Server(props: { host: Host; node: HostNode; state: NeonNode }): Page {
	return <ul title={accessor}>
		<li class={applyRef} ref={(node: RootNode) => { seen = seen + "plain"; }}><i>static</i></li>
		<li class={setupRef} ref={note("made")} />
		<li class={composeRefs} ref={[note("first"), note("second")]} />
		<Label text={props.host.name + ":" + props.node.port.toString() + (props.state.up ? " up" : " down")} />
		<Rule />
	</ul>;
}

test "an author's own Host, HostNode and NeonNode types, and values named as the runtime's functions, stay theirs" {
	const host: Host = { name: "box" };
	const node: HostNode = { port: 22 };
	const state: NeonNode = { up: true };
	const root = mockNode("root");
	render(element(<Server host={host} node={node} state={state} />), mockHost(), root as unknown as RootNode);
	assert mockToString(root) === "<root><ul title=\"a server\"><li class=\"applied\"><i>static</i></li><li class=\"set up\"></li><li class=\"composed\"></li><b>box:22 up</b><hr></hr></ul></root>", mockToString(root);
	assert seen === "plainmade<li class=\"set up\"></li>first<li class=\"composed\"></li>second<li class=\"composed\"></li>", seen;
	assert themeOf === "dark" && theme.gap === 8;
}

interface Style { theme: string; }
interface HtmlElements { mine: string; }
function Match(props: { id: string }): Page { return <p>match {props.id}</p>; }
function Case(props: { title: string }): Page { return <p>case {props.title}</p>; }
function For(props: { who: string; children: (name: string) => Page }): Page { return <p>{props.children(props.who)}</p>; }

function Lobby(props: { look: Style; tags: HtmlElements; open: Accessor<boolean> }): Page {
	return <div style={{ padding: 4 }} title={props.look.theme}>
		<Match id="7" />
		<Case title={props.tags.mine} />
		<For who="you">{(name: string): Page => <b>{name}</b>}</For>
		<Show when={props.open()}><i>open</i></Show>
	</div>;
}

test "a component of the author's own named as a control flow tag is theirs, and so are their Style and HtmlElements types" {
	const [open, setOpen] = createSignal(false);
	const root = mockNode("root");
	render(element(<Lobby look={{ theme: "dark" }} tags={{ mine: "phone" }} open={open} />), mockHost(), root as unknown as RootNode);
	setOpen(true);
	flush();
	const shown = mockToString(root);
	for (const part of ["title=\"dark\"", "<p>match 7</p>", "<p>case phone</p>", "<p><b>you</b></p>", "<i>open</i>"]) {
		assert shown.includes(part), `${part} missing from ${shown}`;
	}
}

function Renamed(props: { on: Accessor<string | null> }): Page {
	return <p><When when={props.on()} fallback={<i>none</i>}>{(name): Page => <b>{name()}</b>}</When></p>;
}

test "a control flow tag imported under another name is still that tag" {
	const [on, setOn] = createSignal<string | null>(null);
	const root = mockNode("root");
	render(element(<Renamed on={on} />), mockHost(), root as unknown as RootNode);
	assert mockToString(root) === "<root><p><i>none</i></p></root>", mockToString(root);
	setOn("a");
	flush();
	assert mockToString(root) === "<root><p><b>a</b></p></root>", mockToString(root);
}

const Tabs = { Show: Rule };
function Wrap<T>(props: { value: T }): Page {
	return <ol><For who="generic">{(name: string): Page => <b>{name}</b>}</For><Tabs.Show /></ol>;
}
function Fallback(props: { given: Page | null }): Page { return element(<ul>{props.given ?? element(<><Match id="none" /></>)}</ul>); }

test "the author's names stay theirs in a generic component, behind a dot, and in JSX inside JSX" {
	const root = mockNode("root");
	render(element(<><Wrap value={1} /><Fallback given={null} /></>), mockHost(), root as unknown as RootNode);
	assert mockToString(root) === "<root><ol><p><b>generic</b></p><hr></hr></ol><ul><p>match none</p></ul></root>", mockToString(root);
}

function Frame(props: { children: Page }): Page { return <section>{props.children}</section>; }
function Head(props: { children?: Page | null }): Page { return <header>{props.children ?? null}</header>; }
function NotFound(): Page { return <Frame><Head><i>one</i><i>two</i></Head><h1>404</h1></Frame>; }

test "JSX that fills an optional slot inside other JSX builds in a file with a Host of its own" {
	const root = mockNode("root");
	render(element(<NotFound />), mockHost(), root as unknown as RootNode);
	assert mockToString(root) === "<root><section><header><i>one</i><i>two</i></header><h1>404</h1></section></root>", mockToString(root);
}
