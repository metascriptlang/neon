import { createRoot } from "../../src/core/owner";
import { element } from "../../src/macros/ui/element";
import { NeonEvent, neonEvent } from "../../src/render/event";
import { HostNode, MockNode, mockNode, mockHost, render, mockToString, fireEvent, fireEventWith, fireTouch } from "../../src/render/host";
import { ScrollView, ScrollViewHandle, Text, Pressable, View } from "../../src/components/primitives";
import { createSignal, accessor } from "../../src/core/signal";
import { VisibleContentPosition, parseVisibleContent } from "../../src/render/visibleContent";
import { flush } from "../../src/core/runtime";

function scrollEvent(x: number, y: number, width: number, height: number, contentWidth: number, contentHeight: number): NeonEvent {
	const e = neonEvent("scroll");
	e.x = x;
	e.y = y;
	e.width = width;
	e.height = height;
	e.contentWidth = contentWidth;
	e.contentHeight = contentHeight;
	return e;
}

test "ScrollView mounts a scroll container around a content container" {
	const root: MockNode = mockNode("root");
	render(element(<ScrollView><Text>a</Text><Text>b</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	assert mockToString(root) === "<root><scrollview><view><text>a</text><text>b</text></view></scrollview></root>", mockToString(root);
}

test "style goes to the scroll container, contentContainerStyle to the content" {
	const root: MockNode = mockNode("root");
	render(element(<ScrollView style={{ flexGrow: 1 }} contentContainerStyle={{ padding: 8 }}><Text>a</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	const sv = root.children[0];
	assert sv.style !== null && sv.style!.flexGrow === 1, "flexGrow on the scroll container";
	const content = sv.children[0];
	assert content.style !== null && content.style!.padding === 8, "padding on the content container";
}

test "a ScrollView grows and shrinks in its parent unless its style says otherwise, React Native's base style" {
	const root: MockNode = mockNode("root");
	render(element(<ScrollView><Text>a</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	const sv = root.children[0];
	assert sv.style !== null, "the scroll container carries the base style";
	assert sv.style!.flexGrow === 1 && sv.style!.flexShrink === 1, "base flexGrow and flexShrink: " + `${sv.style!.flexGrow} ${sv.style!.flexShrink}`;
	assert sv.style!.flexDirection === "column" && sv.style!.overflow === "scroll", "base flexDirection column and overflow scroll";
	const root2: MockNode = mockNode("root");
	render(element(<ScrollView style={{ flexGrow: 0, height: 100 }}><Text>a</Text></ScrollView>), mockHost(), root2 as unknown as HostNode);
	const sv2 = root2.children[0];
	assert sv2.style!.flexGrow === 0 && sv2.style!.flexShrink === 1, "the author's flexGrow wins, flexShrink stays: " + `${sv2.style!.flexGrow} ${sv2.style!.flexShrink}`;
	assert (sv2.style!.height as number) === 100, "the author's height is kept";
}

test "onContentSizeChange receives the content container's size, React Native's _handleContentOnLayout" {
	const root: MockNode = mockNode("root");
	let got = "";
	render(element(<ScrollView onContentSizeChange={(width: number, height: number): void => { got = `${width} ${height}`; }}><Text>a</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	const sized = neonEvent("layout");
	sized.width = 320;
	sized.height = 2000;
	fireEventWith(root.children[0].children[0], "onLayout", sized);
	flush();
	assert got === "320 2000", "content size: " + got;
}

test "onScroll receives the content offset, the viewport and the content size" {
	const root: MockNode = mockNode("root");
	let got = "";
	render(element(<ScrollView onScroll={(e: NeonEvent): void => {
		got = `${e.type} ${e.x} ${e.y} ${e.width} ${e.height} ${e.contentWidth} ${e.contentHeight}`;
	}}><Text>a</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	fireEventWith(root.children[0], "onScroll", scrollEvent(0, 120, 320, 480, 320, 2000));
	flush();
	assert got === "scroll 0 120 320 480 320 2000", "payload: " + got;
}

test "without scrollEventThrottle every scroll event reaches onScroll" {
	const root: MockNode = mockNode("root");
	let calls = 0;
	render(element(<ScrollView onScroll={(e: NeonEvent): void => { calls = calls + 1; }}><Text>a</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	const sv = root.children[0];
	fireEventWith(sv, "onScroll", scrollEvent(0, 1, 320, 480, 320, 2000));
	flush();
	fireEventWith(sv, "onScroll", scrollEvent(0, 2, 320, 480, 320, 2000));
	flush();
	fireEventWith(sv, "onScroll", scrollEvent(0, 3, 320, 480, 320, 2000));
	flush();
	assert calls === 3, "calls " + calls.toString();
}

test "scrollEventThrottle drops events closer together than the interval" {
	const root: MockNode = mockNode("root");
	let seen = "";
	render(element(<ScrollView scrollEventThrottle={60000} onScroll={(e: NeonEvent): void => { seen = seen + `${e.y};`; }}><Text>a</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	const sv = root.children[0];
	fireEventWith(sv, "onScroll", scrollEvent(0, 1, 320, 480, 320, 2000));
	flush();
	fireEventWith(sv, "onScroll", scrollEvent(0, 2, 320, 480, 320, 2000));
	flush();
	assert seen === "1;", "only the first event inside the interval: " + seen;
}

test "the ref receives a handle whose scrollTo reaches the host" {
	const root: MockNode = mockNode("root");
	const handles: ScrollViewHandle[] = [];
	render(element(<ScrollView ref={(x: ScrollViewHandle): void => { handles.push(x); }}><Text>a</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	const sv = root.children[0];
	assert handles.length === 1, "ref called once at mount";
	assert handles[0].node === (sv as unknown as HostNode), "the handle carries the scroll container node";
	handles[0].scrollTo({ y: 40 });
	assert `${sv.scrollX} ${sv.scrollY} ${sv.scrollAnimated}` === "0 40 true", "RN defaults x to 0 and animated to true";
	handles[0].scrollTo({ x: 5, y: 6, animated: false });
	assert `${sv.scrollX} ${sv.scrollY} ${sv.scrollAnimated}` === "5 6 false", "explicit options";
}

test "scrollTo after the ScrollView unmounted fails loud" {
	const root: MockNode = mockNode("root");
	const handles: ScrollViewHandle[] = [];
	const dispose = render(element(<ScrollView ref={(x: ScrollViewHandle): void => { handles.push(x); }}><Text>a</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	dispose();
	let caught = "";
	try {
		handles[0].scrollTo({ y: 1 });
	} catch (e) { caught = e.toString(); }
	assert caught.includes("unmounted"), "names the unmount: " + caught;
}

test "scrollTo on a host without the capability fails loud" {
	const host = mockHost();
	host.features.scrollTo = null;
	const root: MockNode = mockNode("root");
	const handles: ScrollViewHandle[] = [];
	render(element(<ScrollView ref={(x: ScrollViewHandle): void => { handles.push(x); }}><Text>a</Text></ScrollView>), host, root as unknown as HostNode);
	let caught = "";
	try {
		handles[0].scrollTo({ y: 1 });
	} catch (e) { caught = e.toString(); }
	assert caught.includes("scrollTo capability"), "names the capability: " + caught;
}

test "a scroll that claims the touch terminates the press without onPress" {
	const root: MockNode = mockNode("root");
	let log = "";
	createRoot((): void => {
		render(element(<ScrollView onScroll={(e: NeonEvent): void => { log = log + "scroll;"; }}>
			<Pressable onPressIn={(e: NeonEvent): void => { log = log + "in;"; }} onPress={(e: NeonEvent): void => { log = log + "press;"; }}><Text>row</Text></Pressable>
		</ScrollView>), mockHost(), root as unknown as HostNode);
	});
	const sv = root.children[0];
	const row = sv.children[0].children[0];
	fireTouch(row, "onTouchStart", 10, 10, 2000);
	flush();
	fireEventWith(sv, "onScroll", scrollEvent(0, 30, 320, 480, 320, 2000));
	flush();
	fireTouch(row, "onTouchEnd", 10, 40, 2020);
	flush();
	assert log === "in;scroll;", "no press after the scroll claimed the touch: " + log;
}

function axisOf(node: MockNode): string | null { return node.style!.flexDirection; }

test "reactive horizontal switches both container and content direction without remounting rows" {
	const [horizontal, setHorizontal] = createSignal(false);
	const root = mockNode("root");
	const dispose = render(element(<ScrollView horizontal={horizontal()}><Text>same row</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	const scroll = root.children[0];
	const content = scroll.children[0];
	const row = content.children[0];
	setHorizontal(true);
	flush();
	assert axisOf(scroll) === "row" && axisOf(content) === "row", "horizontal outer and content use RN row direction";
	assert root.children[0] === scroll && content.children[0] === row, "axis change preserves the mounted row";
	setHorizontal(false);
	flush();
	assert axisOf(scroll) === "column" && axisOf(content) !== "row", "vertical restores the original content convention";
	dispose();
}

test "drag and momentum handlers bypass scroll throttling and carry the final offset" {
	const root = mockNode("root");
	let seen = "";
	render(element(<ScrollView scrollEventThrottle={60000}
		onScroll={(e: NeonEvent): void => { seen += "scroll;"; }}
		onScrollBeginDrag={(e: NeonEvent): void => { seen += `begin${e.y};`; }}
		onScrollEndDrag={(e: NeonEvent): void => { seen += `end${e.y};`; }}
		onMomentumScrollBegin={(e: NeonEvent): void => { seen += `momentum${e.y};`; }}
		onMomentumScrollEnd={(e: NeonEvent): void => { seen += `settled${e.y};`; }} />), mockHost(), root as unknown as HostNode);
	const scroll = root.children[0];
	fireEventWith(scroll, "onScrollBeginDrag", scrollEvent(0, 0, 300, 400, 300, 1200));
	flush();
	fireEventWith(scroll, "onScroll", scrollEvent(0, 10, 300, 400, 300, 1200));
	flush();
	fireEventWith(scroll, "onScroll", scrollEvent(0, 20, 300, 400, 300, 1200));
	flush();
	fireEventWith(scroll, "onScrollEndDrag", scrollEvent(0, 20, 300, 400, 300, 1200));
	flush();
	fireEventWith(scroll, "onMomentumScrollBegin", scrollEvent(0, 20, 300, 400, 300, 1200));
	flush();
	fireEventWith(scroll, "onMomentumScrollEnd", scrollEvent(0, 200, 300, 400, 300, 1200));
	flush();
	assert seen === "begin0;scroll;end20;momentum20;settled200;", "throttling never suppresses a boundary event: " + seen;
}

test "refresh requests require a controlled refreshing prop" {
	let error = "";
	try { render(element(<ScrollView onRefresh={(): void => {}} />), mockHost(), mockNode("root") as unknown as HostNode); }
	catch (e) { error = e.toString(); }
	assert error.includes("refreshing"), "a refresh handler cannot leave an uncontrolled native indicator";
}

function attrOf(node: MockNode, name: string): string {
	for (const a of node.attrs) {
		if (a.name === name) { return a.value ?? ""; }
	}
	return "<unset>";
}

test "maintainVisibleContentPosition reaches the host as one attribute, with the threshold when one is given" {
	const root: MockNode = mockNode("root");
	const [threshold, setThreshold] = createSignal<number | null>(10);
	render(element(<ScrollView maintainVisibleContentPosition={{ minIndexForVisible: 1, autoscrollToTopThreshold: threshold() }}><Text>a</Text></ScrollView>), mockHost(), root as unknown as HostNode);
	assert attrOf(root.children[0], "maintainVisibleContentPosition") === "1,10", attrOf(root.children[0], "maintainVisibleContentPosition");
	setThreshold(null);
	flush();
	assert attrOf(root.children[0], "maintainVisibleContentPosition") === "1", attrOf(root.children[0], "maintainVisibleContentPosition");
	const bare: MockNode = mockNode("root");
	render(element(<ScrollView><Text>a</Text></ScrollView>), mockHost(), bare as unknown as HostNode);
	assert attrOf(bare.children[0], "maintainVisibleContentPosition") === "<unset>", "no prop, no attribute";
}

test "the host reads the attribute back as the index and the optional threshold" {
	const both = parseVisibleContent("2,10") as VisibleContentPosition;
	assert both.minIndexForVisible === 2 && both.autoscrollToTopThreshold === 10, `${both.minIndexForVisible} ${both.autoscrollToTopThreshold}`;
	const bare = parseVisibleContent("0") as VisibleContentPosition;
	assert bare.minIndexForVisible === 0 && bare.autoscrollToTopThreshold === null, "no threshold";
	assert parseVisibleContent("") === null, "a removed attribute turns the position keeping off";
}

test "a direct ScrollView builder constructs outside root and mounts under render ownership" {
	const handles: ScrollViewHandle[] = [];
	const app = element(<ScrollView ref={(h: ScrollViewHandle): void => { handles.push(h); }}><Text>direct</Text></ScrollView>);
	assert handles.length === 0;
	const root = mockNode("root");
	const dispose = render(app, mockHost(), root as unknown as HostNode);
	assert handles.length === 1 && handles[0].node === (root.children[0] as unknown as HostNode);
	assert mockToString(root).includes("direct");
	dispose();
	let caught = "";
	try { handles[0].scrollTo({ y: 1 }); } catch (e) { caught = e.toString(); }
	assert caught.includes("unmounted"), caught;
}

test "a shared ScrollView builder gets independent mount context throttle and disposal" {
	let first = 0;
	let second = 0;
	let scrolls = 0;
	const app = element(<ScrollView scrollEventThrottle={60000} onScroll={(): void => { scrolls += 1; }}><Pressable /></ScrollView>);
	const a = mockNode("root");
	const b = mockNode("root");
	const disposeA = render(element(<View onStartShouldSetResponder={(): boolean => { first += 1; return true; }}>{app}</View>), mockHost(), a as unknown as HostNode);
	const disposeB = render(element(<View onStartShouldSetResponder={(): boolean => { second += 1; return true; }}>{app}</View>), mockHost(), b as unknown as HostNode);
	const scrollA = a.children[0].children[0];
	const scrollB = b.children[0].children[0];
	fireTouch(scrollA, "onTouchStart", 1, 2, 60000);
	fireTouch(scrollA, "onTouchEnd", 1, 2, 60020);
	fireEventWith(scrollA, "onScroll", scrollEvent(0, 10, 100, 100, 100, 500));
	flush();
	disposeA();
	fireTouch(scrollB, "onTouchStart", 1, 2, 61000);
	fireTouch(scrollB, "onTouchEnd", 1, 2, 61020);
	fireEventWith(scrollB, "onScroll", scrollEvent(0, 10, 100, 100, 100, 500));
	flush();
	assert first === 1 && second === 1 && scrolls === 2, `${first},${second},${scrolls}`;
	disposeB();
}

test "a class-enabled reusable ScrollView keeps one binding per live mount and remount" {
	const [name, setName] = createSignal("a");
	let reads = 0;
	let writes = 0;
	let counts = "";
	const host = mockHost();
	const write = host.features.setAttr!;
	host.features.setAttr = (node: HostNode, attr: string, value: string): void => {
		if (attr === "class") { writes += 1; }
		write(node, attr, value);
	};
	const app = element(<ScrollView class={accessor((): string => { reads += 1; return name(); })} />);
	const report = (): void => { counts += `${reads},${writes};`; };
	report();
	const disposeA = render(app, host, mockNode("root") as unknown as HostNode);
	report();
	const disposeB = render(app, host, mockNode("root") as unknown as HostNode);
	report();
	setName("b");
	flush();
	report();
	disposeA();
	setName("c");
	flush();
	report();
	disposeB();
	setName("d");
	flush();
	report();
	const disposeC = render(app, host, mockNode("root") as unknown as HostNode);
	report();
	setName("e");
	flush();
	report();
	disposeC();
	const disposeD = render(app, host, mockNode("root") as unknown as HostNode);
	report();
	setName("f");
	flush();
	report();
	disposeD();
	assert counts === "0,0;1,1;2,2;4,4;5,5;5,5;6,6;7,7;8,8;9,9;", counts;
}

test "a minIndexForVisible that is not a non-negative integer fails loud" {
	let error = "";
	try {
		render(element(<ScrollView maintainVisibleContentPosition={{ minIndexForVisible: -1 }}><Text>a</Text></ScrollView>), mockHost(), mockNode("root") as unknown as HostNode);
	} catch (e) {
		error = e.toString();
	}
	assert error.includes("minIndexForVisible must be a non-negative integer, got -1"), error;
}
