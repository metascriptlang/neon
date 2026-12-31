import { Host, HostNode, mockHost, mockNode, render } from "../../src/render/host";
import { domHost, documentBody } from "../../src/platform/browser/dom";
import { element } from "../../src/macros/ui/element";
import { Pressable, Text, View } from "../../src/components/primitives";
import { Image } from "../../src/components/image";
import { NeonEvent } from "../../src/render/event";
import { Style } from "../../src/render/style";
import { addEvent } from "../../src/render/hostEvents";
import { setAttr } from "../../src/render/hostAttrs";
import { setStyle } from "../../src/render/hostStyle";
import { measureInWindowOf } from "../../src/render/hostMeasure";
import { scrollToOf } from "../../src/render/hostScroll";
import { resetCss } from "../../src/render/sheet";
import { createStyles } from "../../src/macros/ui/style";
import { Show } from "../../src/macros/ui/flow";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";

extern class PageStyle {
	width: string;
}

extern class PageNode {
	style: PageStyle;
	isConnected: boolean;
	extern getAttribute(name: string): string | null;
	extern querySelector(selector: string): PageNode;
	extern appendChild(node: PageNode): void;
	extern click(): void;
	extern remove(): void;
}

extern class document {
	static extern createElement(tag: string): PageNode;
	static body: PageNode;
	static head: PageNode;
}

extern function display(n: PageNode): string from "getComputedStyle(#).display";
extern function titles(): string from "[...document.head.querySelectorAll('title')].map((t) => t.textContent).join('|')";

const looks = createStyles({ box: { width: 40 } });

function mountPoint(): PageNode {
	const at = document.createElement("div");
	document.body.appendChild(at);
	return at;
}

function writesOver(page: Host, seen: string[]): Host {
	return {
		...page,
		features: {
			...page.features,
			setStyle: (node: HostNode, style: Style): void => { seen.push("style"); setStyle(page, node, style); },
			setAttr: (node: HostNode, name: string, value: string): void => { seen.push(name); setAttr(page, node, name, value); },
		},
	};
}

test "a program that lays its own writes over the page's host keeps every other feature of the page" {
	const at = mountPoint();
	const seen: string[] = [];
	let pressed = 0;
	const dispose = render(
		element(<view testID="box" style={{ width: 40 }} onPress={(e: NeonEvent): void => { pressed += 1; }}><text>over</text></view>),
		writesOver(domHost(), seen), at as unknown as HostNode);
	try {
		const box = at.querySelector("[data-testid=box], [testid=box], [testID=box]");
		assert seen.join(",") === "testID,style" || seen.join(",") === "style,testID", "the wrapper saw " + seen.join(",");
		assert box.style.width === "40px", "the page's own style writer did not run: " + box.style.width;
		box.click();
		assert pressed === 1, "pressed " + pressed.toString();
	} finally { dispose(); at.remove(); }
}

test "a host that is not the page's never reaches the browser's features" {
	const mock = mockHost();
	assert measureInWindowOf(mock) === null, "a mock node would be measured as a DOM element";
	assert scrollToOf(domHost()) !== null, "the page scrolls";
}

test "a special tag made by hand without its code names the function that brings it" {
	let said = "";
	try { domHost().createElement("modal"); } catch (e) { said = (e as Error).message; }
	assert said.includes("<modal>") && said.includes("imageTag()"), "said: " + said;
}

test "a pressable island of a second render inside a pressable keeps its press, as nested pressables of one render do" {
	const at = mountPoint();
	const log: string[] = [];
	const outer = render(element(<Pressable accessibilityLabel="outer" onPress={(e: NeonEvent): void => { log.push("outer"); }}><Text>out</Text></Pressable>), domHost(), at as unknown as HostNode);
	const inside = mountPoint();
	at.querySelector("button").appendChild(inside);
	const inner = render(element(<view testID="inner" onPress={(e: NeonEvent): void => { log.push("inner"); }}><text>in</text></view>), domHost(), inside as unknown as HostNode);
	try {
		inside.querySelector(".neon-view").click();
		assert log.join(",") === "inner", "pressed " + log.join(",");
	} finally { inner(); outer(); at.remove(); }
}

test "an Image says its size when it loads and names its fault when it cannot" {
	const at = mountPoint();
	const heard: string[] = [];
	const node = domHost();
	const dispose = render(element(<View>
		<Image source={{ uri: "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7" }} onLoad={(e: NeonEvent): void => { heard.push(`load ${e.width}x${e.height}`); }} />
	</View>), node, at as unknown as HostNode);
	try {
		const picture = at.querySelector("img");
		addEvent(node, picture as unknown as HostNode, "onError", (e: NeonEvent): void => { heard.push(e.value); });
		dispatch(picture, "load");
		dispatch(picture, "error");
		assert heard.join(";") === "load 1x1;cannot load the image" || heard.join(";") === "load 0x0;cannot load the image", heard.join(";");
	} finally { dispose(); at.remove(); }
}

extern function dispatch(node: PageNode, type: string): void from "((n, t) => { n.dispatchEvent(new Event(t)); })(#, #)";

function takenOut(inside: PageNode, inner: () => void, press: () => void, pressed: () => number): void {
	const at = mountPoint();
	const [open, setOpen] = createSignal(true);
	const outer = render(element(<view><Show when={open()}><view role="group" /></Show></view>), domHost(), at as unknown as HostNode);
	try {
		at.querySelector("[role=group]").appendChild(inside);
		press();
		if (pressed() !== 1) { throw new Error("before: pressed " + pressed().toString()); }
		setOpen(false);
		flush();
		if (inside.isConnected) { throw new Error("the slot is still in the page"); }
		setOpen(true);
		flush();
		at.querySelector("[role=group]").appendChild(inside);
		press();
		if (pressed() !== 2) { throw new Error("after the slot came back: pressed " + pressed().toString()); }
	} finally { inner(); outer(); at.remove(); }
}

test "a second render's island hears its presses after the first render takes its slot out and puts it back" {
	const inside = document.createElement("div");
	let pressed = 0;
	const inner = render(element(<Pressable onPress={(e: NeonEvent): void => { pressed += 1; }}><Text>in</Text></Pressable>), domHost(), inside as unknown as HostNode);
	takenOut(inside, inner, (): void => { inside.querySelector("button").click(); }, (): number => pressed);
}

test "an island cloned from a template hears its presses after the first render takes its slot out and puts it back" {
	const inside = document.createElement("div");
	let pressed = 0;
	const inner = render(element(<view><view role="button" onPress={(e: NeonEvent): void => { pressed += 1; }}><text>in</text></view></view>), domHost(), inside as unknown as HostNode);
	takenOut(inside, inner, (): void => { inside.querySelector("[role=button]").click(); }, (): number => pressed);
}

test "a program that takes over setStyle is given the sheet's and the live styles too" {
	const at = mountPoint();
	const page = domHost();
	const seen: string[] = [];
	const own: Host = { ...page, features: { ...page.features, setStyle: (node: HostNode, style: Style): void => { seen.push(`${style.width}`); setStyle(page, node, style); } } };
	const [w, setW] = createSignal(10);
	const dispose = render(element(<view><view style={looks.box} /><view style={{ width: w() }} /></view>), own, at as unknown as HostNode);
	setW(20);
	flush();
	dispose();
	at.remove();
	assert seen.includes("40") && seen.includes("20"), "setStyle saw " + seen.join(",");
}

test "a page host made after resetCss brings the base rules back" {
	const at = mountPoint();
	const one = render(element(<View><Text>x</Text></View>), domHost(), at as unknown as HostNode);
	const before = display(at.querySelector("div"));
	one();
	resetCss();
	const two = render(element(<View><Text>x</Text></View>), domHost(), at as unknown as HostNode);
	const after = display(at.querySelector("div"));
	two();
	at.remove();
	assert before === "flex" && after === before, "display before " + before + ", after " + after;
}

test "a title rendered into the page's head takes the earlier one's place and gives it back" {
	const head = document.head as unknown as HostNode;
	const first = render(element(<title>first</title>), domHost(), head);
	const second = render(element(<title>second</title>), domHost(), head);
	const both = titles();
	second();
	const left = titles();
	first();
	assert both.includes("second") && !both.includes("first"), "with both: " + both;
	assert left.includes("first") && !left.includes("second"), "with one left: " + left;
}

test "a host that is not the page's and lacks a needed feature says which" {
	const mock = mockHost();
	const bare: Host = { ...mock, features: { ...mock.features, setAttr: null } };
	let said = "";
	try { setAttr(bare, mockNode("view") as unknown as HostNode, "role", "group"); } catch (e) { said = (e as Error).message; }
	assert said.includes("setAttr"), "said: " + said;
}
