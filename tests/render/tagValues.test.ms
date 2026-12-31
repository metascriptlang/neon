// What a tag is given: which value it takes, when it reads it, and which of two props that say the same thing stands.
import { View, Text, TextInput, ViewHandle } from "../../src/components/primitives";
import { element } from "../../src/macros/ui/element";
import { createStyles } from "../../src/macros/ui/style";
import { createSignal } from "../../src/core/signal";
import { createRoot } from "../../src/core/owner";
import { onCleanup } from "../../src/core/cleanup";
import { flush } from "../../src/core/runtime";
import { MockNode, fireEvent, mockHost, mockNode, mockToString, render } from "../../src/render/host";
import { HostNode, NeonNode } from "../../src/render/hostTypes";
import { NeonEvent } from "../../src/render/event";
import { Style, StyleValue } from "../../src/render/style";
import { styleToCss } from "../../src/render/css";
import { publishWindow } from "../../src/render/environment";
import { screen } from "../style/styleBreakpointsTable";

let log = "";
class Config { off: boolean = false; on: ((e: NeonEvent) => void) | null = null; take: ((v: ViewHandle) => void) | null = null; }

function shown(node: NeonNode): MockNode {
	const root = mockNode("root");
	render(node, mockHost(), root as unknown as HostNode);
	flush();
	return root;
}
function text(node: NeonNode): string { return mockToString(shown(node)).slice(6, -7); }
function names(node: MockNode): string { return node.events.map((e): string => e.name).join(","); }

test "a handler chosen by a condition knows its event, on a tag and on an HTML element" {
	log = "";
	const c = new Config();
	const root = shown(element(<View>
		<View onLayout={c.off ? null : (e) => { log += e.type + ";"; }} />
		<View onKeyDown={c.off ? (e) => { log += e.key; } : null} />
		<View onLayout={c.on ?? ((e) => { log += "or " + e.type + ";"; })} />
		<view onLayout={c.off ? null : (e) => { log += "html " + e.type + ";"; }} />
		<Text onPress={c.off ? null : (e) => { log += "text;"; }}>x</Text>
	</View>));
	const kids = root.children[0].children;
	fireEvent(kids[0], "onLayout");
	fireEvent(kids[2], "onLayout");
	fireEvent(kids[3], "onLayout");
	assert names(kids[1]) === "" && log === "layout;or layout;html layout;", names(kids[1]) + "|" + log;
}

test "a condition holding a function is read once, when the tag is made" {
	log = "";
	const c = new Config();
	const asked = (): boolean => { log += "asked;"; return c.off; };
	const node = element(<View onLayout={asked() ? null : (e) => { log += "ran;"; }} ref={asked() ? null : (v) => { log += "took;"; }} />);
	assert log === "asked;asked;", log;
	c.off = true;
	fireEvent(shown(node).children[0], "onLayout");
	fireEvent(shown(node).children[0], "onLayout");
	assert log === "asked;asked;took;ran;took;ran;", log;
}

function factory(name: string): (v: ViewHandle) => void {
	log += "made " + name + ";";
	onCleanup((): void => { log += "gone " + name + ";"; });
	return (v: ViewHandle): void => { log += "took " + name + ";"; };
}

test "a ref factory runs once, in its written order, in the owner of the tag's maker" {
	log = "";
	const said = (): (e: NeonEvent) => void => { log += "handler;"; return (e: NeonEvent): void => {}; };
	createRoot<number>((dispose): number => {
		const node = element(<View ref={[factory("a"), factory("b")]} onLayout={said()} />);
		assert log === "made a;made b;handler;", log;
		shown(node);
		shown(node);
		dispose();
		return 0;
	});
	assert log === "made a;made b;handler;took a;took b;took a;took b;gone b;gone a;", log;
}

function Named(props: { on: string }): NeonNode { return element(<Text>{props.on}</Text>); }

test "a component standing alone inside a tag is made with it" {
	log = "";
	const said = (): string => { log += "read;"; return "n"; };
	const node = element(<View onTouchEnd={(e) => {}}><Named on={said()} /></View>);
	const word = element(<Text><Named on={said()} /></Text>);
	assert log === "read;read;", log;
	const twice = text(node) + text(node) + text(word) + text(word);
	assert twice === "<view><text>n</text></view><view><text>n</text></view><text><text>n</text></text><text><text>n</text></text>" && log === "read;read;", twice + log;
}

const sheet = createStyles({ side: { width: "100%", padding: 2, when: { [screen.wide]: { width: 280 } } } });

test "a sheet entry spread into a style keeps its breakpoints" {
	publishWindow(400, 400);
	const root = shown(element(<View>
		<View style={{ ...sheet.side, color: "red" }} />
		<View style={[{ ...sheet.side }, { color: "red" }]} />
		<View style={{ height: 1, media: sheet.side.media }} />
		<view style={{ ...sheet.side, color: "red" }} />
		<view style={{ height: 1, media: sheet.side.media }} />
	</View>));
	const widths = (): string => root.children[0].children.map((k: MockNode): string => styleToCss(k.style as Style)).join(",");
	const narrow = widths();
	publishWindow(1000, 400);
	flush();
	const wide = widths();
	publishWindow(400, 400);
	assert narrow.split("width:100%").length === 4 && wide.split("width:280px").length === 6, narrow + "|" + wide;
}

test "a style that carries a claim settles it when it is applied once" {
	const st: Style = { opacity: 0.25 };
	st.claims = [{ claim: { id: 1, field: "opacity", read: (s: Style): StyleValue => s.opacity, settle: (won: boolean): void => { log += won ? "won;" : "lost;"; }, follow: null }, value: 0.25, won: true }];
	log = "";
	shown(element(<View><View style={st} /><View style={[st, { opacity: 1 }]} /></View>));
	assert log === "won;lost;", log;
}

test "role stands over accessibilityRole and a hidden element over its importance, in any order" {
	const [n, setN] = createSignal<number>(0);
	const none: { role: string | null } = { role: null };
	const last = (node: NeonNode): string => { const at = shown(node).children[0].attrs; return at[at.length - 1].name; };
	assert last(element(<View role="button" accessibilityRole="header" />)) === "role";
	assert last(element(<View role={n() > 0 ? "button" : "link"} accessibilityRole="header" />)) === "role";
	assert last(element(<View accessibilityElementsHidden={n() === 0} importantForAccessibility="yes" />)) === "accessibilityElementsHidden";
	assert last(element(<Text role="button" accessibilityRole="header">x</Text>)) === "role";
}

function Mark(): NeonNode { return element(<Text>m</Text>); }
function Frame(props: { header: NeonNode }): NeonNode { return element(<View>{props.header}</View>); }

test "a tag takes a child in every form a component does" {
	assert text(element(<View>{Mark}</View>)) === "<view><text>m</text></view>";
	assert text(element(<View>{(): NeonNode => element(<Text>f</Text>)}</View>)) === "<view><text>f</text></view>";
	assert text(element(<View children={Mark} />)) === "<view><text>m</text></view>";
	assert text(element(<View children={<Text>j</Text>} />)) === "<view><text>j</text></view>";
	assert text(element(<View children={null} />)) === "<view></view>";
	assert text(element(<Frame header={View} />)) === "<view><view></view></view>";
	assert text(element(<View onLayout={null} />)) === "<view></view>";
}

test "a handler and a child may be awaited" {
	const later = async (): Promise<(e: NeonEvent) => void> => (e: NeonEvent): void => { log += "late;"; };
	const kid = async (): Promise<NeonNode> => element(<Text>k</Text>);
	log = "";
	const root = shown(element(<View onLayout={await later()}>{await kid()}</View>));
	fireEvent(root.children[0], "onLayout");
	assert log === "late;" && mockToString(root) === "<root><view><text>k</text></view></root>", mockToString(root);
}

function titled(title: string, on: (e: NeonEvent) => void): NeonNode { return element(<View onLayout={on}><Text>{title}</Text></View>); }

test "a function that returns a tag is a child as the tag itself is, with no region kept for it" {
	const outer = shown(element(<View>{titled("a", (e: NeonEvent): void => {})}</View>)).children[0];
	assert outer.children.length === 1, outer.children.length.toString();
}

test "a prop that changes what another one gave is written after it, whichever is written first" {
	const host = mockHost();
	const setAttr = host.features.setAttr!;
	const order: string[] = [];
	host.features.setAttr = (n: HostNode, name: string, v: string): void => { order.push(name); setAttr(n, name, v); };
	const root = mockNode("root");
	render(element(<View>
		<TextInput selection={{ start: 0, end: 5 }} defaultValue="d" value="hello" placeholderTextColor="red" placeholder="name" />
		<Text ellipsizeMode="clip" numberOfLines={1}>t</Text>
		<View importantForAccessibility="no" accessible={false} />
	</View>), host, root as unknown as HostNode);
	const asked = ["value", "placeholder", "placeholderTextColor", "defaultValue", "selection", "numberOfLines", "ellipsizeMode", "accessible", "importantForAccessibility"];
	const kept = order.filter((n: string): boolean => asked.includes(n)).join(",");
	assert kept === asked.join(","), kept;
}
