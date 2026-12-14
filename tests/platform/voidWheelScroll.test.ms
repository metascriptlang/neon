import { createVoidHostWith, VoidHost, VoidNode } from "../../src/platform/void/host";
import { Scene2D, NodeRef, scroll } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { rgba } from "../../../void/src/void2d/types";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { NeonNode } from "../../src/render/hostTypes";
import { NeonEvent, DOM_DELTA_LINE, DOM_DELTA_PIXEL } from "../../src/render/event";
import { View, ScrollView, ScrollViewHandle, Text } from "../../src/components/primitives";
import { FlatList, ListRenderItemInfo } from "../../src/components/flatList";
import { flush } from "../../src/core/runtime";

function testFont(): FontId {
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font ../void/assets/font.ttf did not load"); }
	return font.value;
}

const FONT = testFont();

// A ScrollView grows to fill its parent (RN's base style), so each test holds it in a 100x100 box.
function mounted(app: NeonNode): VoidHost {
	const vh = createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), FONT);
	render(element(<View style={{ width: 100, height: 100 }}>{app}</View>), vh.host, vh.root);
	vh.layout(400.0, 400.0);
	return vh;
}

function scrollers(vh: VoidHost, n: VoidNode, out: VoidNode[]): VoidNode[] {
	if (n.scroller !== null) { out.push(n); }
	for (const c of vh.tree.childrenOf(n)) { scrollers(vh, c, out); }
	return out;
}

function offset(n: VoidNode): float32 { return (n.scroller as NodeRef).scroll().y; }

test "a wheel notch toward the user scrolls the ScrollView under the pointer 120 points down, and stops at its end" {
	const vh = mounted(element(
		<ScrollView style={{ width: 100, height: 100 }}><View style={{ width: 100, height: 300 }} /></ScrollView>
	));
	const s = scrollers(vh, vh.root as VoidNode, [])[0];
	vh.wheel(50.0, 50.0, 0.0, -1.0, DOM_DELTA_LINE);
	assert offset(s) === 120.0, `one notch is 120 points, got ${offset(s)}`;
	vh.wheel(50.0, 50.0, 0.0, -1.0, DOM_DELTA_LINE);
	assert offset(s) === 200.0, `clamped at content minus frame, got ${offset(s)}`;
	vh.wheel(50.0, 50.0, 0.0, 30.0, DOM_DELTA_PIXEL);
	assert offset(s) === 170.0, `a pixel delta away from the user scrolls back by itself, got ${offset(s)}`;
	vh.wheel(250.0, 250.0, 0.0, -1.0, DOM_DELTA_LINE);
	assert offset(s) === 170.0, `a wheel outside the ScrollView moves nothing, got ${offset(s)}`;
}

test "a nested ScrollView at its limit hands the wheel to the one above it" {
	const vh = mounted(element(
		<ScrollView style={{ width: 100, height: 100 }}>
			<ScrollView style={{ width: 100, height: 50 }}><View style={{ width: 100, height: 100 }} /></ScrollView>
			<View style={{ width: 100, height: 300 }} />
		</ScrollView>
	));
	const found = scrollers(vh, vh.root as VoidNode, []);
	const outer = found[0];
	const inner = found[1];
	vh.wheel(50.0, 25.0, 0.0, -1.0, DOM_DELTA_LINE);
	assert offset(inner) === 50.0 && offset(outer) === 0.0, `the inner one scrolls first, to its end: inner ${offset(inner)} outer ${offset(outer)}`;
	vh.wheel(50.0, 25.0, 0.0, -1.0, DOM_DELTA_LINE);
	assert offset(inner) === 50.0 && offset(outer) === 120.0, `at its end it passes the wheel up: inner ${offset(inner)} outer ${offset(outer)}`;
}

test "scrollEnabled false stops the wheel, which goes on to the ScrollView above, and onWheel still hears it" {
	const heard: string[] = [];
	const vh = mounted(element(
		<ScrollView style={{ width: 100, height: 100 }}>
			<ScrollView scrollEnabled={false} style={{ width: 100, height: 50 }}>
				<View style={{ width: 100, height: 100 }} onWheel={(e: NeonEvent): void => { heard.push(`${e.deltaY}`); }} />
			</ScrollView>
			<View style={{ width: 100, height: 300 }} />
		</ScrollView>
	));
	const found = scrollers(vh, vh.root as VoidNode, []);
	vh.wheel(50.0, 25.0, 0.0, -1.0, DOM_DELTA_LINE);
	assert offset(found[1]) === 0.0 && offset(found[0]) === 120.0, `inner ${offset(found[1])} outer ${offset(found[0])}`;
	assert heard.join(",") === "-1", `the handler hears the wheel: ${heard.join(",")}`;
}

test "a wheel or a scrollTo that moves a ScrollView fires its onScroll with the offset, the viewport and the content size" {
	const heard: string[] = [];
	let handle: ScrollViewHandle | null = null;
	const vh = mounted(element(
		<ScrollView ref={(h: ScrollViewHandle): void => { handle = h; }} style={{ width: 100, height: 100 }}
			onScroll={(e: NeonEvent): void => { heard.push(`${e.x},${e.y} ${e.width}x${e.height} ${e.contentWidth}x${e.contentHeight}`); }}>
			<View style={{ width: 100, height: 300 }} />
		</ScrollView>
	));
	vh.wheel(50.0, 50.0, 0.0, -1.0, DOM_DELTA_LINE);
	assert heard.join("|") === "0,120 100x100 100x300", `one notch reports its offset: ${heard.join("|")}`;
	vh.wheel(50.0, 50.0, 0.0, -1.0, DOM_DELTA_LINE);
	vh.wheel(50.0, 50.0, 0.0, -1.0, DOM_DELTA_LINE);
	assert heard.join("|") === "0,120 100x100 100x300|0,200 100x100 100x300", `a wheel clamped at the end reports once, and one that moves nothing is silent: ${heard.join("|")}`;
	(handle as ScrollViewHandle).scrollTo({ y: 50, animated: false });
	assert heard[heard.length - 1] === "0,50 100x100 100x300", `scrollTo reports where it went: ${heard.join("|")}`;
}

interface Card {
	id: string;
}

test "a FlatList of 104 cards in 5 columns mounts, lays out and scrolls on the Void host, rendering a window of rows" {
	const cards: Card[] = [];
	for (let i = 0; i < 104; i += 1) { cards.push({ id: `c${i}` }); }
	let rendered = 0;
	const vh = createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), FONT);
	render(element(<View style={{ width: 400, height: 300 }}>
		<FlatList data={cards} numColumns={5} columnWrapperStyle={{ columnGap: 4, paddingBottom: 4 }}
			showsVerticalScrollIndicator={false}
			renderItem={(info: ListRenderItemInfo<Card>): NeonNode => {
				rendered += 1;
				return element(<View style={{ width: 70, height: 100 }}><Text>{info.item.id}</Text></View>);
			}} />
	</View>), vh.host, vh.root);
	vh.layout(400.0, 300.0);
	flush();
	vh.layout(400.0, 300.0);
	const first = rendered;
	assert first > 0 && first < 104, `a window of the cards, not all of them: ${first}`;
	const s = scrollers(vh, vh.root as VoidNode, [])[0];
	vh.wheel(200.0, 150.0, 0.0, -1500.0, DOM_DELTA_PIXEL);
	flush();
	vh.layout(400.0, 300.0);
	assert offset(s) > 0.0, `the grid scrolled: ${offset(s)}`;
	assert rendered > first, `scrolling rendered rows further down: ${first} -> ${rendered}`;
}
