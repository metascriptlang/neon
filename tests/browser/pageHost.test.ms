import { Host, HostNode, mockHost, render } from "../../src/render/host";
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

extern class PageStyle {
	width: string;
}

extern class PageNode {
	style: PageStyle;
	extern getAttribute(name: string): string | null;
	extern querySelector(selector: string): PageNode;
	extern appendChild(node: PageNode): void;
	extern click(): void;
	extern remove(): void;
}

extern class document {
	static extern createElement(tag: string): PageNode;
	static body: PageNode;
}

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
