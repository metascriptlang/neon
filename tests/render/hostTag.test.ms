// A tag written out where it stands reads what it is given when it is made, whatever stands around it.
import { View, Text, ViewHandle } from "../../src/components/primitives";
import * as UI from "../../src/components/primitives";
import { element } from "../../src/macros/ui/element";
import { createSignal, Accessor, accessor } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { MockNode, fireEvent, mockHost, mockNode, mockToString, render } from "../../src/render/host";
import { HostNode, NeonNode } from "../../src/render/hostTypes";
import { NeonEvent } from "../../src/render/event";
import { Style } from "../../src/render/style";
import { Image } from "../../src/components/image";
import { ActivityIndicator } from "../../src/components/activityIndicator";
import { ScrollView, ScrollViewHandle } from "../../src/components/primitives";

let log = "";
class Config { on: (e: NeonEvent) => void = (e: NeonEvent): void => { log += "first;"; }; }

function shown(node: NeonNode): MockNode {
	const root = mockNode("root");
	render(node, mockHost(), root as unknown as HostNode);
	flush();
	return root;
}

test "a handler, a nested handler and a ref replaced after the tag was made are not the ones it gets" {
	log = "";
	const config = new Config();
	let take = (h: ViewHandle): void => { log += "took;"; };
	const kept = element(<View onLayout={config.on} ref={take}><Text onPress={config.on}>x</Text></View>);
	const nested = element(<View><View onLayout={config.on} /></View>);
	config.on = (e: NeonEvent): void => { log += "second;"; };
	take = (h: ViewHandle): void => { log += "other;"; };
	fireEvent(shown(kept).children[0], "onLayout");
	fireEvent(shown(nested).children[0].children[0], "onLayout");
	assert log === "took;first;first;", log;
}

test "an accessor held by a field is the one the tag was made with, and its value stays live" {
	const [a, setA] = createSignal<string>("a");
	const [b, setB] = createSignal<string>("b");
	const props: { label: Accessor<string> } = { label: a };
	const kept = element(<View accessibilityLabel={props.label} />);
	props.label = b;
	const root = shown(kept);
	setA("a2");
	setB("b2");
	flush();
	assert mockToString(root) === `<root><view accessibilityLabel="a2"></view></root>`, mockToString(root);
}

interface CardProps { style?: Accessor<Style> | null; wide?: Accessor<boolean> | null; }
function Card(props: CardProps): NeonNode { return element(<ScrollView style={props.style} horizontal={props.wide} />); }
function Framed(props: CardProps): NeonNode { return element(<Card style={props.style} wide={props.wide} />); }

test "a style and a flag that may be absent are handed through a component to a ScrollView" {
	const [n, setN] = createSignal<number>(3);
	const root = shown(element(<View><Framed style={{ width: n() }} wide={n() > 3} /><Framed /></View>));
	const [given, bare] = root.children[0].children;
	setN(4);
	flush();
	assert given.style!.width === 4 && given.style!.flexDirection === "row" && given.style!.overflow === "scroll", mockToString(given);
	assert bare.style!.width === null && bare.style!.flexDirection === "column", mockToString(bare);
}

const Picture = Image;
const Parts = { Spinner: ActivityIndicator, Pane: ScrollView };

test "a part nobody writes is there under another name, and a written prop replaces it" {
	const root = shown(element(<View><Picture /><Picture accessibilityRole="button" /><Parts.Spinner /><Parts.Spinner size="large" animating={false} /></View>));
	assert mockToString(root.children[0]) === `<view><image accessibilityRole="image"></image><image accessibilityRole="button"></image><activityindicator animating="true" accessibilityRole="progressbar"></activityindicator><activityindicator animating="false" accessibilityRole="progressbar"></activityindicator></view>`, mockToString(root);
	assert root.children[0].children[2].style!.width === 20 && root.children[0].children[3].style!.width === 36;
}

interface NoProps {}
function Paned(props: NoProps): NeonNode {
	return element(<ScrollView ref={[(h: ScrollViewHandle): void => { log += "one;"; }, (h: ScrollViewHandle): void => { log += "two;"; }]} />);
}

test "a ScrollView keeps the ref it was made with, and a ref list reaches each of its refs" {
	log = "";
	let take: ((h: ScrollViewHandle) => void) | null = (h: ScrollViewHandle): void => { log += "took;"; };
	const kept = element(<Parts.Pane ref={take} />);
	take = null;
	shown(kept);
	shown(element(<Paned />));
	assert log === "took;one;two;", log;
}

test "a call that gives an accessor runs once" {
	let calls = 0;
	const [n, setN] = createSignal<number>(1);
	const label = (): Accessor<string> => { calls += 1; return accessor((): string => `n${n()}`); };
	const root = shown(element(<View><View accessibilityLabel={label()} /><View accessibilityLabel={label()} /></View>));
	setN(2);
	flush();
	assert calls === 2, calls.toString();
	assert mockToString(root) === `<root><view><view accessibilityLabel="n2"></view><view accessibilityLabel="n2"></view></view></root>`, mockToString(root);
}

function either(first: boolean, press: (e: NeonEvent) => void): NeonNode {
	return first ? <View accessibilityLabel="one"><Text onPress={press}>1</Text></View> : <View onLayout={press}><Text>2</Text></View>;
}

test "a tag stands in a condition, in an arrow's body and in a list of nodes" {
	log = "";
	const press = (e: NeonEvent): void => { log += "press;"; };
	const rows = [1, 2].map((i: int32): NeonNode => <Text accessibilityLabel={`row${i}`}>{i}</Text>);
	const root = shown(element(<View>{either(true, press)}{either(false, press)}{rows}</View>));
	const shownTags = root.children[0].children.filter((k: MockNode): boolean => k.tag !== "");
	fireEvent(shownTags[1], "onLayout");
	assert log === "press;", log;
	assert mockToString(shownTags[2]) === `<text accessibilityLabel="row1">1</text>`, mockToString(root);
}

interface Extra { accessibilityLabel: string; nativeID: string; }

test "the last of a spread and a written prop wins" {
	const extra: Extra = { accessibilityLabel: "spread", nativeID: "id" };
	const root = shown(element(<View><View {...extra} accessibilityLabel="own" /><View accessibilityLabel="own" {...extra} /></View>));
	assert mockToString(root) === `<root><view><view accessibilityLabel="own" nativeID="id"></view><view accessibilityLabel="spread" nativeID="id"></view></view></root>`, mockToString(root);
}

test "an author's names do not meet the ones the tag is written with" {
	const _host = "h";
	const _r0 = "r";
	const _v0 = "v";
	const _field = "f";
	const [n, setN] = createSignal<number>(2);
	const on = [(e: NeonEvent): void => { log += "0;"; }];
	const root = shown(element(<View onLayout={on[0]} style={{ width: n(), color: n() > 0 ? _field : null }}><Text accessibilityLabel={_host + _r0}>{_v0 + n().toString()}</Text></View>));
	const view = root.children[0];
	assert (view.style as Style).color === "f" && (view.style as Style).width === 2;
	assert mockToString(view.children[0]) === `<text accessibilityLabel="hr">v2</text>`, mockToString(root);
}

test "tabIndex stands over focusable, and gives way when it is not there" {
	const [on, setOn] = createSignal<boolean>(true);
	const none: Accessor<number> | null = null;
	const some: Accessor<number> | null = accessor((): number => 0);
	const root = shown(element(<View><View focusable={on()} tabIndex={-1} /><View tabIndex={none} focusable={on()} /><View focusable={false} tabIndex={some} /></View>));
	const read = (): string => root.children[0].children.map((k: MockNode): string => k.attrs[0].value ?? "").join(",");
	const first = read();
	setOn(false);
	flush();
	assert first === "false,true,true" && read() === "false,false,true", first + " " + read();
}

test "one field of a style that waits leaves the others to move" {
	const [w, setW] = createSignal<number>(1);
	const [o, setO] = createSignal<number>(1);
	const root = shown(element(<View style={{ width: w(), opacity: o() }} />));
	setO(0.5);
	flush();
	const s = root.children[0].style as Style;
	assert s.width === 1 && s.opacity === 0.5;
}

const Kit = { Box: View };
const Box = View;

test "a tag reached through a field, a namespace, another name or a variable is the same tag" {
	let Late = View;
	const touch = (e: NeonEvent): void => { log += "touch;"; };
	log = "";
	const root = shown(element(<Kit.Box nativeID="a"><UI.View nativeID="b" /><Late onTouchStart={touch} /><Kit.Box onTouchStart={touch} /><Box onTouchStart={touch} /></Kit.Box>));
	const kids = root.children[0].children;
	for (const k of kids.slice(1)) { fireEvent(k, "onTouchStart"); }
	assert kids.length === 4 && log === "touch;touch;touch;", mockToString(root) + log;
}

function EachOf<T>(props: { items: T[]; one: (item: T) => NeonNode }): NeonNode { return props.one(props.items[0]); }

test "a tag with a style stands in the render function of a generic component, given through an outer element" {
	const [wide, setWide] = createSignal<number>(1);
	const root = shown(element(<EachOf items={["a"]} one={(item: string): NeonNode => element(<View style={{ height: 2, width: wide() }}><Text style={{ opacity: 1 }}>{item}</Text></View>)} />));
	setWide(5);
	flush();
	const style = root.children[0].style as Style;
	assert style.width === 5 && style.height === 2, `${style.width} ${style.height}`;
}
