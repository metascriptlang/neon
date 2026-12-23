import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { render } from "../../src/render/host";
import { Pressable, View } from "../../src/components/primitives";
import { VoidHost, VoidNode, createVoidHostWith } from "../../src/platform/void/host";
import { Scene2D, local, content, text } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { rgba } from "../../../void/src/void2d/types";
import { addFont } from "../../../void/src/void2d/font";
import { xForIndex } from "../../../void/src/void2d/render";

function host(): VoidHost {
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font did not load; run from the Neon checkout root beside ../void"); }
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), font.value);
}

function only(vh: VoidHost): VoidNode { return vh.tree.childrenOf(vh.tree.childrenOf(vh.root as VoidNode)[0])[0]; }

function shown(vh: VoidHost, box: VoidNode): VoidNode[] {
	return vh.tree.childrenOf(box).filter((c: VoidNode): boolean => c.yg !== null);
}

function frame(n: VoidNode): string {
	const at = n.ref.local();
	const size = n.ref.content();
	return `${at.x},${at.y} ${size.w}x${size.h}`;
}

test "the strings of a Pressable are one item: they size it, sit inside its padding and grow with their text" {
	const vh = host();
	const [count, setCount] = createSignal(3);
	render(element(<View>
		<Pressable style={{ padding: 6, alignSelf: "flex-start" }} onPress={(): void => {}}>{count()} items</Pressable>
	</View>), vh.host, vh.root);
	vh.layout(400.0, 200.0);
	const box = only(vh);
	const items = shown(vh, box);
	assert items.length === 1 && items[0].ref.text() === "3 items", items.map((n: VoidNode): string => n.ref.text()).join("|");
	const line = items[0].ref.content();
	assert line.w > 0.0 && line.h > 0.0 && items[0].ref.local().x === 6.0 && items[0].ref.local().y === 6.0, frame(items[0]);
	assert box.ref.content().w === line.w + 12.0 && box.ref.content().h === line.h + 12.0, `${frame(box)} around ${frame(items[0])}`;
	setCount(12345);
	flush();
	vh.layout(400.0, 200.0);
	assert items[0].ref.text() === "12345 items" && items[0].ref.content().w > line.w, frame(items[0]);
	assert box.ref.content().w === items[0].ref.content().w + 12.0, frame(box);
}

test "a string that empties gives its place up, and the anchors around it take none" {
	const vh = host();
	const [word, setWord] = createSignal("");
	const [open, setOpen] = createSignal(false);
	render(element(<View>
		<View style={{ gap: 10 }}>
			<Show when={open()}><View style={{ height: 7 }} /></Show>
			{word()}
			<Show when={open()}><View style={{ height: 9 }} /></Show>
		</View>
	</View>), vh.host, vh.root);
	vh.layout(400.0, 200.0);
	const box = only(vh);
	assert box.ref.content().h === 0.0 && shown(vh, box).length === 0, frame(box);
	setWord("word");
	flush();
	vh.layout(400.0, 200.0);
	const line = shown(vh, box)[0].ref.content().h;
	assert line > 0.0 && box.ref.content().h === line, frame(box);
	setOpen(true);
	flush();
	vh.layout(400.0, 200.0);
	assert shown(vh, box).length === 3 && box.ref.content().h === line + 36.0, `${shown(vh, box).length} items in ${frame(box)}`;
	setWord("");
	flush();
	vh.layout(400.0, 200.0);
	assert shown(vh, box).length === 2 && box.ref.content().h === 26.0, `${shown(vh, box).length} items in ${frame(box)}`;
}

test "an element between two strings parts them, and each side is an item of its own" {
	const vh = host();
	const [split, setSplit] = createSignal(true);
	render(element(<View>
		<View style={{ flexDirection: "row" }}>
			{"left"}
			<Show when={split()}><View style={{ width: 10, height: 5 }} /></Show>
			{"right"}
		</View>
	</View>), vh.host, vh.root);
	vh.layout(400.0, 200.0);
	const box = only(vh);
	const items = shown(vh, box);
	assert items.length === 3 && items[0].ref.text() === "left" && items[2].ref.text() === "right", `${items.length} items`;
	assert items[2].ref.local().x === items[0].ref.content().w + 10.0, frame(items[2]);
	setSplit(false);
	flush();
	vh.layout(400.0, 200.0);
	assert shown(vh, box).length === 1 && items[0].ref.text() === "leftright" && items[2].ref.text() === "", items[0].ref.text();
	setSplit(true);
	flush();
	vh.layout(400.0, 200.0);
	assert shown(vh, box).length === 3 && items[0].ref.text() === "left" && items[2].ref.text() === "right", items[0].ref.text();
}

test "a string wraps in the width of its box, takes its alignment and follows its font size" {
	const vh = host();
	const [size, setSize] = createSignal(16);
	render(element(<View>
		<View style={{ width: 80, fontSize: size(), textAlign: "center" }}>a string of several words</View>
	</View>), vh.host, vh.root);
	vh.layout(400.0, 200.0);
	const box = only(vh);
	const item = shown(vh, box)[0];
	const small = box.ref.content().h;
	assert item.ref.content().w === 80.0 && small > 32.0, frame(item);
	setSize(20);
	flush();
	vh.layout(400.0, 400.0);
	assert box.ref.content().h > small, `${box.ref.content().h} after ${small}`;
	assert item.ref.xForIndex(0) > 0.0, `the first line starts at ${item.ref.xForIndex(0)}, centred in its box`;
}
