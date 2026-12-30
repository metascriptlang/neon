// A View in Chrome lays out the way it does on a phone: React Native Web's
// View base style (`styles.view$raw` in react-native-web exports/View) carried
// by one zero-specificity class, so an author style always wins.

import { domHost } from "../../src/platform/browser/dom";
import { HostNode, NeonNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { createStyles, styleOf } from "../../src/macros/ui/style";
import { sleepAsync } from "std/core/promise";
import { NeonEvent } from "../../src/render/event";
import { For } from "../../src/macros/ui/flow";
import { Accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { Style } from "../../src/render/style";
import { ScrollView, Text, View, Pressable } from "../../src/components/primitives";

extern class HTMLElement {
	extern appendChild(child: HTMLElement): void;
	extern setAttribute(name: cstring, value: cstring): void;
}

extern class window {
	static extern eval(code: cstring): string;
}

extern class document {
	static body: HTMLElement;
	static extern createElement(tag: cstring): HTMLElement;
}

function mountPoint(id: string): HTMLElement {
	const mount = document.createElement("div");
	mount.setAttribute("id", id);
	document.body.appendChild(mount);
	return mount;
}

function js(code: string): string {
	return window.eval(`String((() => { ${code} })())`);
}

function computed(selector: string, fields: string): string {
	return js(`const s = getComputedStyle(document.querySelector('${selector}')); return [${fields}].map((f) => s[f]).join(' ');`);
}

const sheet = createStyles({
	row: { flexDirection: "row", position: "absolute" },
	wide: { flexDirection: "row", paddingLeft: 24 },
	longhandFirst: { paddingLeft: 24, padding: 8, flexGrow: 0, flex: 1, rowGap: 4, gap: 2 },
});

test "a View in Chrome is a positioned flex column that can shrink below its content" {
	const mount = mountPoint("base-one");
	render(element(<View />), domHost(), mount as unknown as HostNode);
	const got = computed("#base-one > div", "'display', 'flexDirection', 'position', 'minHeight', 'minWidth', 'flexShrink', 'flexBasis', 'boxSizing', 'alignItems', 'zIndex', 'marginTop', 'paddingTop', 'borderTopStyle', 'borderTopWidth'");
	assert got === "flex column relative 0px 0px 0 auto border-box stretch 0 0px 0px solid 0px", "RN-web view$raw: " + got;
}

test "an author style wins over the View base, inline and from a sheet class" {
	const mount = mountPoint("base-author");
	render(element(<View>
		<View style={{ flexDirection: "row", flexShrink: 1, position: "absolute" }} />
		<View style={sheet.row} />
	</View>), domHost(), mount as unknown as HostNode);
	const inline = computed("#base-author > div > div:nth-child(1)", "'flexDirection', 'flexShrink', 'position'");
	assert inline === "row 1 absolute", "inline: " + inline;
	const sheetRule = computed("#base-author > div > div:nth-child(2)", "'flexDirection', 'position'");
	assert sheetRule === "row absolute", "sheet class: " + sheetRule;
}

test "a longhand wins over its shorthand from a sheet class as it does inline" {
	const mount = mountPoint("base-longhand");
	render(element(<View>
		<View style={sheet.longhandFirst} />
		<View style={styleOf({ paddingLeft: 24, padding: 8, flexGrow: 0, flex: 1, rowGap: 4, gap: 2 })} />
	</View>), domHost(), mount as unknown as HostNode);
	const fields = "'paddingLeft', 'paddingTop', 'flexGrow', 'flexShrink', 'rowGap', 'columnGap'";
	const sheetRule = computed("#base-longhand > div > div:nth-child(1)", fields);
	const inline = computed("#base-longhand > div > div:nth-child(2)", fields);
	assert inline === "24px 8px 0 1 4px 2px", "inline: " + inline;
	assert sheetRule === inline, "sheet class: " + sheetRule + " vs inline: " + inline;
}

test "a list under two flex 1 Views scrolls inside its screen instead of growing to its content" {
	const mount = mountPoint("base-list");
	const rows: number[] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19];
	render(element(<View style={{ height: 200 }}>
		<View style={{ flex: 1 }}>
			<View style={{ flex: 1 }}>
				<ScrollView><For each={rows}>{(n: number, i: Accessor<number>): NeonNode => <View style={{ height: 50 }} />}</For></ScrollView>
			</View>
		</View>
	</View>), domHost(), mount as unknown as HostNode);
	const got = js("const s = document.querySelector('#base-list .neon-scrollview'); return `${s.clientHeight} ${s.scrollHeight}`;");
	assert got === "200 1000", "viewport and content: " + got;
}

test "an absolute child stays inside its View instead of escaping to the page" {
	const mount = mountPoint("base-abs");
	render(element(<View style={{ marginTop: 40, height: 100 }}>
		<View style={{ position: "absolute", top: 10, left: 0, width: 20, height: 20 }} />
	</View>), domHost(), mount as unknown as HostNode);
	const got = js("const p = document.querySelector('#base-abs > div'); const c = p.firstElementChild; return `${c.getBoundingClientRect().top - p.getBoundingClientRect().top}`;");
	assert got === "10", "child offset from its parent: " + got;
}

test "a View border needs only a width, as on a phone" {
	const mount = mountPoint("base-border");
	render(element(<View style={{ width: 50, height: 50, borderWidth: 2, padding: 4 }} />), domHost(), mount as unknown as HostNode);
	const got = js("const v = document.querySelector('#base-border > div'); const s = getComputedStyle(v); return `${s.borderTopStyle} ${s.borderTopColor} ${v.offsetWidth}`;");
	assert got === "solid rgb(0, 0, 0) 50", "border-box with a solid black border: " + got;
}

test "a Pressable in Chrome is a View, and a Text keeps its newlines and the colour around it" {
	const mount = mountPoint("base-press");
	render(element(<View style={{ color: "red" }}>
		<Pressable onPress={(e: NeonEvent): void => {}}><Text>{"one\ntwo"}</Text></Pressable>
	</View>), domHost(), mount as unknown as HostNode);
	const press = computed("#base-press button", "'display', 'flexDirection', 'backgroundColor', 'paddingTop', 'borderTopWidth', 'textAlign'");
	assert press === "flex column rgba(0, 0, 0, 0) 0px 0px start", "pressable: " + press;
	const text = computed("#base-press span", "'whiteSpace', 'boxSizing', 'position', 'marginTop', 'color'");
	assert text === "pre-wrap border-box relative 0px rgb(255, 0, 0)", "text: " + text;
}

test "a class prop keeps the View base" {
	const mount = mountPoint("base-class");
	render(element(<View class="mine" />), domHost(), mount as unknown as HostNode);
	await sleepAsync(0);
	const got = js("const v = document.querySelector('#base-class > div'); return `${v.classList.contains('mine')} ${getComputedStyle(v).display}`;");
	assert got === "true flex", "class and base: " + got;
}

test "a View whose style moves between sheet entries and an inline style keeps only the current one" {
	const mount = mountPoint("base-swap");
	const [pick, setPick] = createSignal(0);
	render(element(<View style={pick() === 0 ? sheet.row : pick() === 1 ? sheet.wide : styleOf({ paddingTop: 7 })} />), domHost(), mount as unknown as HostNode);
	const shape = (): string => js(`const n = document.querySelector('#base-swap > div'); return n.className + '|' + n.getAttribute('style');`);
	const row = sheet.row.cssId as string;
	const wide = sheet.wide.cssId as string;
	assert shape() === "neon-view " + row + "|null", shape();
	setPick(1);
	flush();
	assert shape() === "neon-view " + wide + "|null", shape();
	assert computed("#base-swap > div", "'position', 'paddingLeft'") === "relative 24px", computed("#base-swap > div", "'position', 'paddingLeft'");
	setPick(2);
	flush();
	assert shape() === "neon-view|padding-top: 7px;", shape();
	setPick(0);
	flush();
	assert shape() === "neon-view " + row + "|", shape();
}

const kit = createStyles({ box: { width: 77, height: 5 } });

test "a live style field and a narrower one beside it keep the narrower, on a tag as on a View" {
	const [edge, setEdge] = createSignal<number | null>(10);
	render(element(<div id="overlap">
		<view id="lowConst" style={{ padding: edge(), paddingTop: 4 }} />
		<View nativeID="upConst" style={{ padding: edge(), paddingTop: 4 }} />
		<view id="lowLive" style={{ paddingTop: edge(), padding: 6 }} />
	</div>), domHost(), mountPoint("overlapRoot") as unknown as HostNode);
	const pads = (id: string): string => js(`const s = getComputedStyle(document.getElementById('${id}')); return s.paddingTop + ' ' + s.paddingLeft;`);
	assert pads("lowConst") === "4px 10px", pads("lowConst");
	assert pads("lowLive") === "10px 6px", pads("lowLive");
	setEdge(20);
	flush();
	assert pads("lowConst") === "4px 20px" && pads("upConst") === "4px 20px", `${pads("lowConst")} ${pads("upConst")}`;
	assert pads("lowLive") === "20px 6px", pads("lowLive");
	setEdge(null);
	flush();
	assert pads("lowLive") === "6px 6px", pads("lowLive");
}

test "a live class keeps the sheet style, and a field written after a spread sheet entry applies" {
	const [name, setName] = createSignal("a");
	const base: Style = { height: 9 };
	render(element(<div>
		<view id="lowClass" style={kit.box} class={name()} />
		<View nativeID="upClass" style={kit.box} class={name()} />
		<View nativeID="upSpread" style={{ ...kit.box, width: 30 }} />
		<view id="lowSpread" style={{ ...kit.box, width: 30 }} />
		<view id="lowPlain" style={{ ...base, width: 3 }} />
	</div>), domHost(), mountPoint("classRoot") as unknown as HostNode);
	const size = (id: string): string => js(`const s = getComputedStyle(document.getElementById('${id}')); return s.width + ' ' + s.height;`);
	assert size("lowClass") === "77px 5px" && size("upClass") === "77px 5px", `${size("lowClass")} ${size("upClass")}`;
	setName("b");
	flush();
	assert size("lowClass") === "77px 5px" && size("upClass") === "77px 5px", `${size("lowClass")} ${size("upClass")}`;
	assert js("return document.getElementById('lowClass').classList.contains('b')") === "true";
	assert size("upSpread") === "30px 5px" && size("lowSpread") === "30px 5px", `${size("upSpread")} ${size("lowSpread")}`;
	assert size("lowPlain") === "3px 9px", size("lowPlain");
}
