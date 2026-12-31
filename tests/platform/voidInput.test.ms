import { createSignal, Accessor } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { flush, resetErrorHalt } from "../../src/core/runtime";
import { render } from "../../src/render/host";
import { NeonEvent, neonEvent, DOM_DELTA_LINE } from "../../src/render/event";
import { View, ViewHandle, Text, TextInput, Pressable } from "../../src/components/primitives";
import { ForList, Show } from "../../src/macros/ui/flow";
import { createList } from "../../src/core/list";
import { NeonNode } from "../../src/render/node";
import {
	createVoidHostWith, VoidHost, VoidNode, TextEditingValue, editingValue, CaretRect,
} from "../../src/platform/void/host";
import { Scene2D, NodeRef, DrawKind, Changed, text, paint, textStyle, local, getChildAt, clearChanges, numChildren, localToGlobal } from "../../../void/src/void2d/node";
import { create, paint as paintScene, isDirty } from "../../../void/src/void2d/scene";
import { frameEnd } from "../../../void/src/void2d/draw";
import { xForIndex, textWidth, lineBoxAt } from "../../../void/src/void2d/render";
import { TextRun } from "../../../void/src/void2d/textLayout";
import { TextSpan } from "../../src/render/hostTypes";
import { Style } from "../../src/render/style";
import { rgba, vec2, Vec2 } from "../../../void/src/void2d/types";
import { labelTexts } from "../../../void/src/void2d/labelText";
import { FontId, DEFAULT_FONT, addFont } from "../../../void/src/void2d/font";
import { setAttr } from "../../src/render/hostAttrs";

const FONT_PATH = "../void/assets/font.ttf";

function loadedFont(): FontId {
	const r = addFont(FONT_PATH);
	if (!r.ok) { throw new Error("the test font did not load from " + FONT_PATH + "; run from the Neon checkout root beside ../void"); }
	return r.value;
}

function host(): VoidHost {
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), loadedFont());
}

function settle(vh: VoidHost): void {
	vh.layout(400.0, 300.0);
	vh.scene.paintScene(400.0, 300.0, 1.0);
	frameEnd();
	vh.scene.clearChanges();
}

function key(k: string): NeonEvent {
	const e = neonEvent("keydown");
	e.key = k;
	e.code = k;
	return e;
}

// A primary-button click as windowHost.deliverPointer delivers it.
function tapAt(vh: VoidHost, x: float32, y: float32): void {
	vh.pointerDown(x, y, 1 as int32);
	vh.clickAt(x, y);
	vh.pointerUp(x, y, 1 as int32);
	flush();
}

function top(vh: VoidHost): VoidNode {
	return vh.tree.childrenOf(vh.root as VoidNode)[0];
}

function field(vh: VoidHost): VoidNode {
	return vh.tree.childrenOf(top(vh))[0];
}

function labelOf(n: VoidNode): NodeRef {
	const first = n.ref.getChildAt(0);
	return n.tag === "textinput" ? first.getChildAt(0) : first;
}

function paragraph(text: VoidNode): NodeRef {
	if (text.para === null) { throw new Error("this Text has no paragraph label"); }
	return text.para as NodeRef;
}

function runsOf(vh: VoidHost, label: NodeRef): Vec<TextRun> {
	return labelTexts[vh.scene.payloads[label.id.index]].runs;
}

test "a click focuses the text field and typed text reaches onChangeText" {
	const vh = host();
	const seen: string[] = [];
	render(element(
		<View style={{ width: 300, height: 100 }}>
			<TextInput style={{ width: 200, height: 24 }} onChangeText={(t: string): void => { seen.push(t); }} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	vh.clickAt(10.0, 10.0);
	assert vh.focused() === field(vh), "the click focused the field";
	vh.commitText("h");
	vh.commitText("i");
	assert seen.join(",") === "h,hi", "each commit reported: " + seen.join(",");
	assert labelOf(field(vh)).text() === "hi", "the label shows the value";
}

test "a Telex word shows its preedit and reports once, on commit" {
	const vh = host();
	const seen: string[] = [];
	render(element(<TextInput style={{ width: 200, height: 24 }} onChangeText={(t: string): void => { seen.push(t); }} />), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	vh.focus(top(vh));
	for (const step of ["v", "vi", "vie", "viê", "viêt", "việt"]) {
		vh.composeText(step, step.length);
	}
	assert seen.length === 0, "no change while composing: " + seen.join(",");
	assert labelOf(top(vh)).text() === "việt", "the preedit is drawn inline";
	vh.composeText("", 0);
	vh.commitText("việt");
	assert seen.join(",") === "việt", "one change on commit: " + seen.join(",");
}

test "Backspace, arrows and Enter edit the focused field" {
	const vh = host();
	const seen: string[] = [];
	let submitted = "";
	let pressed = "";
	render(element(<TextInput
		onChangeText={(t: string): void => { seen.push(t); }}
		onKeyPress={(e: NeonEvent): void => { pressed = pressed + e.key + " "; }}
		onSubmitEditing={(e: NeonEvent): void => { submitted = e.value; }} />), vh.host, vh.root);
	vh.focus(top(vh));
	vh.commitText("abc");
	vh.keyDown(key("ArrowLeft"));
	vh.keyDown(key("Backspace"));
	assert seen[seen.length - 1] === "ac", "backspace before the caret: " + seen.join(",");
	vh.keyDown(key("Enter"));
	assert submitted === "ac", "submit carries the text: " + submitted;
	assert pressed === "ArrowLeft Backspace Enter ", "onKeyPress saw each key: " + pressed;
}

test "a controlled value replaces the text without reporting a change" {
	const vh = host();
	const [value, setValue] = createSignal("one");
	let changes = 0;
	render(element(<TextInput value={value()} onChangeText={(t: string): void => { changes = changes + 1; }} />), vh.host, vh.root);
	assert labelOf(top(vh)).text() === "one", "initial value drawn";
	setValue("two");
	flush();
	assert labelOf(top(vh)).text() === "two", "new value drawn";
	assert changes === 0, "a value set by the app is not a change: " + changes.toString();
}

test "keys go to the focused node and bubble to its parents" {
	const vh = host();
	let order = "";
	let inner: VoidNode | null = null;
	render(element(
		<View onKeyDown={(e: NeonEvent): void => { order = order + "outer:" + e.key + " "; }}>
			<View ref={(h: ViewHandle): void => { inner = h.node as VoidNode; }} onKeyDown={(e: NeonEvent): void => { order = order + "inner:" + e.key + " "; }} />
		</View>
	), vh.host, vh.root);
	vh.keyDown(key("a"));
	assert order === "", "nothing is focused, nothing receives keys: " + order;
	vh.focus(inner);
	vh.keyDown(key("a"));
	assert order === "inner:a outer:a ", "focused first, then its parent: " + order;
}

test "focus moves on click, fires onFocus and onBlur, and a click on empty space blurs" {
	const vh = host();
	let log = "";
	render(element(
		<View style={{ width: 300, height: 100, flexDirection: "row" }}>
			<TextInput style={{ width: 100, height: 24 }} onFocus={(): void => { log = log + "+a "; }} onBlur={(): void => { log = log + "-a "; }} />
			<TextInput style={{ width: 100, height: 24 }} onFocus={(): void => { log = log + "+b "; }} onBlur={(): void => { log = log + "-b "; }} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	vh.clickAt(10.0, 10.0);
	vh.clickAt(110.0, 10.0);
	vh.clickAt(250.0, 90.0);
	assert log === "+a -a +b -b ", "focus sequence: " + log;
	assert vh.focused() === null, "empty space leaves nothing focused";
}

test "window focus blurs and refocuses the focused node" {
	const vh = host();
	let log = "";
	render(element(<TextInput onFocus={(): void => { log = log + "+ "; }} onBlur={(): void => { log = log + "- "; }} />), vh.host, vh.root);
	vh.focus(top(vh));
	vh.setWindowFocus(false);
	vh.setWindowFocus(true);
	assert log === "+ - + ", "window focus reached the node: " + log;
	assert vh.focused() === top(vh), "the node keeps focus across the window";
}

test "onLayout reports the frame once per change" {
	const vh = host();
	const frames: string[] = [];
	render(element(
		<View style={{ flexGrow: 1, padding: 10 }} onLayout={(e: NeonEvent): void => { frames.push(e.x.toString() + "," + e.y.toString() + "," + e.width.toString() + "x" + e.height.toString()); }} />
	), vh.host, vh.root);
	vh.layout(400.0, 300.0);
	vh.layout(400.0, 300.0);
	vh.layout(500.0, 200.0);
	assert frames.join(" ") === "0,0,400x300 0,0,500x200", "frames: " + frames.join(" ");
}

test "a layout change an onLayout handler makes is laid out in the frame that ran it" {
	const vh = host();
	const [h, setH] = createSignal<number>(20);
	const [w, setW] = createSignal<number>(10);
	render(element(
		<View style={{ width: 400 }}>
			<View style={{ height: h() }} onLayout={(e: NeonEvent): void => { setW(e.height * 10); }} />
			<View style={{ width: w(), height: 10 }} />
		</View>
	), vh.host, vh.root);
	const second = (): number => vh.tree.childrenOf(top(vh))[1].ref.content().w as number;
	vh.layout(400.0, 300.0);
	assert second() === 200.0, "the first frame lays out the handler's width: w=" + second().toString();
	settle(vh);
	setH(30);
	vh.layout(400.0, 300.0);
	assert second() === 300.0, "a later frame lays out its handler's change too: w=" + second().toString();
}

test "a node an onLayout handler mounts is laid out before the frame is drawn" {
	const vh = host();
	const [shown, setShown] = createSignal<boolean>(false);
	render(element(
		<View style={{ flexGrow: 1 }} onLayout={(e: NeonEvent): void => { setShown(e.width > 450); }}>
			<Show when={shown()}><View style={{ marginLeft: 50, width: 100, height: 40 }} /></Show>
		</View>
	), vh.host, vh.root);
	vh.layout(400.0, 300.0);
	settle(vh);
	vh.layout(500.0, 300.0);
	const kids = vh.tree.childrenOf(top(vh)).length;
	assert kids === 2, "the handler mounted the box before Show's marker: " + kids.toString();
	const box = vh.tree.childrenOf(top(vh))[0].ref;
	assert box.local().x === 50.0 && box.content().w === 100.0, `the box is laid out: x=${box.local().x} w=${box.content().w}`;
}

test "an onLayout handler that never settles is refused" {
	const vh = host();
	const [w, setW] = createSignal<number>(100);
	render(element(
		<View style={{ width: w(), height: 10 }} onLayout={(e: NeonEvent): void => { setW(e.width === 100 ? 200 : 100); }} />
	), vh.host, vh.root);
	let refused = "";
	try {
		vh.layout(400.0, 300.0);
	} catch (e) {
		refused = e.message;
	}
	assert refused.indexOf("still change the layout after 8 passes") >= 0, "refused: " + refused;
}

test "the IME rect follows the caret of the focused field in window coordinates" {
	const vh = host();
	render(element(
		<View style={{ width: 300, height: 100, paddingLeft: 20, paddingTop: 30 }}>
			<TextInput style={{ width: 200, height: 24 }} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	assert vh.imeRect() === null, "no focus, no rect";
	vh.clickAt(25.0, 35.0);
	vh.commitText("abc");
	const r = vh.imeRect() as CaretRect;
	assert r.x === 20.0 + labelOf(field(vh)).xForIndex(3) && r.x > 20.0 && Math.abs(r.y - (30.0 + (24.0 - r.h) * 0.5)) < 0.001, `rect at ${r.x},${r.y}`;
	assert r.h > 0.0, "rect has the line height";
}

test "a hand-drawn node receives text as a Flutter-style text input client" {
	const vh = host();
	const node = vh.host.createElement("view") as VoidNode;
	vh.host.append(vh.root, node);
	const values: string[] = [];
	vh.attachTextInput(node, {
		updateEditingValue: (v: TextEditingValue): void => {
			values.push(`${v.text}[${v.composing.start},${v.composing.end}]`);
		},
		caretRect: (): CaretRect => { return { x: 5.0, y: 6.0, w: 1.0, h: 16.0 }; },
	}, editingValue(""));
	vh.focus(node);
	vh.composeText("a", 1);
	vh.commitText("á");
	vh.setEditingState(node, editingValue(""));
	vh.commitText("x");
	assert values.join(" ") === "a[0,1] á[-1,-1] [-1,-1] x[-1,-1]", "values: " + values.join(" ");
	const r = vh.imeRect() as CaretRect;
	assert r.x === 5.0 && r.y === 6.0, "the client's caret rect, offset by the node";
}

test "a tree change wakes the host once the scene is clean" {
	const vh = host();
	let woke = 0;
	vh.onDirty((): void => { woke = woke + 1; });
	const [n, setN] = createSignal(0);
	settle(vh);
	assert !vh.scene.isDirty(), "a painted scene with no writes is clean";
	render(element(<View><TextInput value={n().toString()} /></View>), vh.host, vh.root);
	assert woke === 1, "mounting woke the host once: " + woke.toString();
	settle(vh);
	setN(1);
	flush();
	assert woke === 2, "a signal write woke it again: " + woke.toString();
}

test "every label the host makes draws in the host's font" {
	const second = loadedFont();
	assert second !== DEFAULT_FONT, "the test font is a second face";
	const vh = createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), second);
	render(element(<View><Text>hi</Text><TextInput /></View>), vh.host, vh.root);
	const view = top(vh);
	assert paragraph(vh.tree.childrenOf(view)[0]).textStyle().font === second, "text label font";
	assert labelOf(vh.tree.childrenOf(view)[1]).textStyle().font === second, "text field label font";
}

test "a Text's strings draw in order as one paragraph label, and a string change rewrites it" {
	const vh = host();
	const [n, setN] = createSignal(7);
	render(element(<View style={{ width: 200, height: 20 }}><Text>Count: {n().toString()}</Text></View>), vh.host, vh.root);
	vh.layout(200.0, 20.0);
	const text = vh.tree.childrenOf(top(vh))[0];
	assert paragraph(text).text() === "Count: 7", "one label holds both strings: \"" + paragraph(text).text() + "\"";
	assert text.ref.numChildren() === 1, "the paragraph label is the Text's only scene child, got " + text.ref.numChildren().toString();
	assert vh.tree.childrenOf(text).length === 0, "the strings are spans, not host nodes";
	setN(8);
	flush();
	assert paragraph(text).text() === "Count: 8", "the changed string reaches the paragraph: \"" + paragraph(text).text() + "\"";
	assert runsOf(vh, paragraph(text)).length === 0, "an unstyled paragraph draws without runs";
}

test "a text field keeps its text color when it has a background" {
	const vh = host();
	render(element(<TextInput style={{ backgroundColor: "#313244", color: "#ffffff" }} />), vh.host, vh.root);
	const f = top(vh);
	assert Math.abs(f.ref.paint().color.r - 0x31 / 255.0) < 0.001 && Math.abs(f.ref.paint().color.b - 0x44 / 255.0) < 0.001, "the field paints the background";
	assert labelOf(f).paint().color.r === 1.0, "the label keeps the text color, got r=" + labelOf(f).paint().color.r.toString();
}

test "a text field draws its text inside its padding and border, centred, and the caret follows it" {
	const vh = host();
	const [value, setValue] = createSignal("");
	const [height, setHeight] = createSignal(44);
	render(element(
		<TextInput value={value()} placeholder="Find" style={{ height: height(), width: 200, paddingLeft: 12, paddingTop: 6, borderWidth: 1 }} />
	), vh.host, vh.root);
	vh.layout(400.0, 300.0);
	const f = top(vh);
	const label = labelOf(f);
	const line = label.lineBoxAt(0).height;
	const inset = f.ref.getChildAt(0).local().x;
	assert inset === 13.0 && label.local().x === 0.0, "the placeholder starts after the border and the padding, got " + inset.toString();
	assert Math.abs(label.local().y - (7.0 + (36.0 - line) * 0.5)) < 0.001, "and is centred in what they leave, got " + label.local().y.toString();
	vh.focus(f);
	setValue("ab");
	flush();
	vh.layout(400.0, 300.0);
	const caret = vh.imeRect();
	assert caret !== null, "a focused field answers its caret";
	const at = caret as CaretRect;
	assert Math.abs(at.x - (13.0 + label.xForIndex(2))) < 0.001 && Math.abs(at.y - label.local().y) < 0.001, `the caret is at ${at.x}, ${at.y}`;
	setHeight(100);
	flush();
	vh.layout(400.0, 300.0);
	assert Math.abs(label.local().y - (7.0 + (92.0 - line) * 0.5)) < 0.001, "a taller field centres it again, got " + label.local().y.toString();
}

test "an empty text field draws its placeholder in the placeholder colour, and its value once typed" {
	const vh = host();
	const [value, setValue] = createSignal("");
	render(element(
		<TextInput value={value()} placeholder="Find" placeholderTextColor="#ff0000" style={{ color: "#00ff00" }} />
	), vh.host, vh.root);
	const label = labelOf(top(vh));
	assert label.text() === "Find", "the empty field shows its placeholder, got " + label.text();
	assert label.paint().color.r === 1.0 && label.paint().color.g === 0.0, "in placeholderTextColor";
	setValue("ab");
	flush();
	assert label.text() === "ab" && label.paint().color.g === 1.0 && label.paint().color.r === 0.0, "a value replaces it, in the text colour";
	setValue("");
	flush();
	assert label.text() === "Find", "and clearing the value brings it back";
}

test "a placeholder with no placeholderTextColor draws grey, and placeholder on a View is refused" {
	const vh = host();
	render(element(<TextInput placeholder="Name" />), vh.host, vh.root);
	const grey = labelOf(top(vh)).paint().color;
	assert Math.abs(grey.r - 0x88 / 255.0) < 0.001 && grey.r === grey.g && grey.g === grey.b, "the default is #888888, got r=" + grey.r.toString();
	let thrown = "";
	try { setAttr(vh.host, vh.root, "placeholder", "x"); } catch (e) { thrown = String(e); }
	assert thrown.indexOf("placeholder belongs on a TextInput") >= 0, thrown;
}

test "a Text's color and fontSize reach its paragraph, and follow a style change" {
	const vh = host();
	const [red, setRed] = createSignal(true);
	const [n, setN] = createSignal(7);
	render(element(<View><Text style={{ color: red() ? "#ff0000" : "#00ff00", fontSize: 20 }}>Count: {n().toString()}</Text></View>), vh.host, vh.root);
	const label = paragraph(vh.tree.childrenOf(top(vh))[0]);
	assert label.paint().color.r === 1.0 && label.paint().color.g === 0.0, "the paragraph is red";
	assert label.textStyle().size === 20.0, "the paragraph is 20, got " + label.textStyle().size.toString();
	setRed(false);
	flush();
	assert label.paint().color.g === 1.0 && label.paint().color.r === 0.0, "the paragraph turned green";
}

test "a nested Text is a run of the outer Text's paragraph, which wraps at the Text's laid width" {
	const vh = host();
	render(element(<View style={{ width: 120 }}><Text>Hello there <Text style={{ color: "#ff0000" }}>big red words</Text> and a long tail that wraps</Text></View>), vh.host, vh.root);
	vh.layout(120.0, 300.0);
	const text = vh.tree.childrenOf(top(vh))[0];
	const label = paragraph(text);
	assert label.text() === "Hello there big red words and a long tail that wraps", "one paragraph: \"" + label.text() + "\"";
	assert text.ref.numChildren() === 1, "no scene node for the nested Text, got " + text.ref.numChildren().toString();
	const runs = runsOf(vh, label);
	assert runs.length === 3 && runs[0].len === 12 && runs[1].len === 13 && runs[2].len === 27, "three runs over the pieces, got " + runs.length.toString();
	assert runs[0].color.g === 1.0 && runs[1].color.r === 1.0 && runs[1].color.g === 0.0 && runs[2].color.g === 1.0, "only the nested run is red";
	assert label.paint().color.g === 1.0, "a styled paragraph draws its runs untinted";
	assert label.textWidth() <= 120.0, "the paragraph wraps inside 120, got " + label.textWidth().toString();
	assert label.lineBoxAt(label.text().length as int32 - 1).top > 0.0, "the tail lands on a later line";
}

test "a nested Text's colour and content changes reach its run, and the runs go when the last styled span does" {
	const vh = host();
	const [hot, setHot] = createSignal(true);
	const [word, setWord] = createSignal("red");
	const [shown, setShown] = createSignal(true);
	render(element(<View style={{ width: 300 }}><Text>a <Show when={shown()}><Text style={{ color: hot() ? "#ff0000" : "#0000ff", textDecorationLine: "underline" }}>{word()}</Text></Show> b</Text></View>), vh.host, vh.root);
	const label = paragraph(vh.tree.childrenOf(top(vh))[0]);
	assert label.text() === "a red b", "start: \"" + label.text() + "\"";
	assert runsOf(vh, label)[1].underline.r === 1.0, "the underline takes the run colour";
	setHot(false);
	flush();
	assert runsOf(vh, label)[1].color.b === 1.0 && runsOf(vh, label)[1].color.r === 0.0, "the run turned blue";
	setWord("blue");
	flush();
	assert label.text() === "a blue b" && runsOf(vh, label)[1].len === 4, "the run follows its string: \"" + label.text() + "\"";
	setShown(false);
	flush();
	assert label.text() === "a  b", "the span left: \"" + label.text() + "\"";
	assert runsOf(vh, label).length === 0, "no styled span left, so no runs";
}

test "cellWidth puts every grapheme of the paragraph on a fixed cell, and follows a change" {
	const vh = host();
	const [cell, setCell] = createSignal(10);
	render(element(<View style={{ width: 300 }}><Text cellWidth={cell()}>ab<Text style={{ color: "#ff0000" }}>cd</Text></Text></View>), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	const label = paragraph(vh.tree.childrenOf(top(vh))[0]);
	label.textWidth();
	assert label.xForIndex(1) === 10.0 && label.xForIndex(3) === 30.0, "cells of 10: " + label.xForIndex(1).toString() + ", " + label.xForIndex(3).toString();
	setCell(7);
	flush();
	label.textWidth();
	assert label.xForIndex(2) === 14.0, "cells of 7: " + label.xForIndex(2).toString();
}

test "a cellWidth Text narrower than its text stays one line" {
	const vh = host();
	render(element(<View style={{ width: 100 }}><Text cellWidth={10}>abcdefghijklmnopqrst</Text></View>), vh.host, vh.root);
	vh.layout(100.0, 100.0);
	const label = paragraph(vh.tree.childrenOf(top(vh))[0]);
	label.textWidth();
	assert label.xForIndex(15) === 150.0, "grapheme 15 stays on the first line: x=" + label.xForIndex(15).toString();
}

test "a cellWidth that arrives after the first layout ends the wrap, and one that goes back to 0 wraps again" {
	const vh = host();
	const [cell, setCell] = createSignal(0);
	render(element(<View style={{ width: 100 }}><Text cellWidth={cell()}>abcdefghij klmnopqrst</Text></View>), vh.host, vh.root);
	vh.layout(100.0, 100.0);
	const label = paragraph(vh.tree.childrenOf(top(vh))[0]);
	const rowOf15 = (): float32 => label.lineBoxAt(15).top;
	const first = label.lineBoxAt(0).top;
	assert rowOf15() > first, `plain text wraps in 100 points: ${rowOf15()}`;
	flush((): void => { setCell(10); });
	vh.layout(100.0, 100.0);
	assert rowOf15() === first && label.xForIndex(15) === 150.0, `one row of cells: ${rowOf15()} ${label.xForIndex(15)}`;
	flush((): void => { setCell(0); });
	vh.layout(100.0, 100.0);
	assert rowOf15() > first, `plain again: ${rowOf15()}`;
}

test "cellWidths puts a wide grapheme on two cells of the grid, and follows a change" {
	const vh = host();
	const [widths, setWidths] = createSignal<uint8[]>([2, 0, 0, 2, 0, 0, 1]);
	render(element(<View style={{ width: 300 }}><Text cellWidth={16} cellWidths={widths()}>{"\u{4F60}\u{597D}a"}</Text></View>), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	const label = paragraph(vh.tree.childrenOf(top(vh))[0]);
	label.textWidth();
	const wide = labelTexts[vh.scene.payloads[label.id.index]].layout.glyphs;
	assert (wide.length as int32) === 3 && wide[0].x === 0.0 && wide[1].x === 32.0 && wide[2].x === 64.0, "cells 0, 2 and 4: " + wide[1].x.toString() + ", " + wide[2].x.toString();
	setWidths([1, 0, 0, 1, 0, 0, 1]);
	flush();
	label.textWidth();
	const narrow = labelTexts[vh.scene.payloads[label.id.index]].layout.glyphs;
	assert narrow[1].x === 16.0 && narrow[2].x === 32.0, "cells 0, 1 and 2: " + narrow[1].x.toString() + ", " + narrow[2].x.toString();
}

test "cellWidths without cellWidth is refused" {
	const vh = host();
	let message = "";
	try {
		render(element(<Text cellWidths={[1]}>a</Text>), vh.host, vh.root);
	} catch (e) { message = e.message; }
	assert message.indexOf("cellWidths needs cellWidth") >= 0, "cellWidths alone: " + message;
	resetErrorHalt();
}

test "spans draw as one paragraph label on the Void host, with no node per span" {
	const vh = host();
	const red: Style = { color: "#ff0000", textDecorationLine: "underline" };
	const [spans, setSpans] = createSignal<TextSpan[]>([{ text: "error", style: red }, { text: ": not found" }]);
	render(element(<View style={{ width: 300 }}><Text spans={spans()} /></View>), vh.host, vh.root);
	const text = vh.tree.childrenOf(top(vh))[0];
	const label = paragraph(text);
	assert label.text() === "error: not found", "one paragraph: \"" + label.text() + "\"";
	assert vh.tree.childrenOf(text).length === 0 && text.ref.numChildren() === 1, "no host node per span";
	const runs = runsOf(vh, label);
	assert runs.length === 2 && runs[0].len === 5 && runs[1].len === 11, "a run per span";
	assert runs[0].color.r === 1.0 && runs[0].color.g === 0.0 && runs[0].underline.r === 1.0 && runs[1].color.g === 1.0, "only the first span is red and underlined";
	setSpans([{ text: "warning", style: { color: "#0000ff" } }, { text: ": slow" }]);
	flush();
	assert label.text() === "warning: slow" && runsOf(vh, label)[0].len === 7 && runsOf(vh, label)[0].color.b === 1.0, "a new line of spans: \"" + label.text() + "\"";
	setSpans([{ text: "plain" }]);
	flush();
	assert label.text() === "plain" && runsOf(vh, label).length === 0, "unstyled spans draw without runs";
}

test "a press over a nested Text's run fires that run's onPress, and the plain text around it does not" {
	const vh = host();
	let link = 0;
	let outer = 0;
	render(element(<View style={{ width: 400 }}><Text style={{ height: 30 }} onPress={(): void => { outer += 1; }}>plain <Text onPress={(): void => { link += 1; }}>link</Text> tail</Text></View>), vh.host, vh.root);
	vh.layout(400.0, 100.0);
	const label = paragraph(vh.tree.childrenOf(top(vh))[0]);
	label.textWidth();
	const at = (index: int32): Vec2 => label.localToGlobal(vec2(label.xForIndex(index) + 1.0, label.lineBoxAt(index).top + 2.0));
	const inLink = at(7);
	tapAt(vh, inLink.x, inLink.y);
	assert link === 1 && outer === 0, "a press inside \"link\" is the run's: link=" + link.toString() + " outer=" + outer.toString();
	const inPlain = at(1);
	tapAt(vh, inPlain.x, inPlain.y);
	assert link === 1 && outer === 1, "a press on the plain text is the Text's: link=" + link.toString() + " outer=" + outer.toString();
	const pastEnd = label.localToGlobal(vec2(label.textWidth() + 40.0, label.lineBoxAt(0).top + 2.0));
	tapAt(vh, pastEnd.x, pastEnd.y);
	assert link === 1, "past the line's end there is no run";
}

test "what a Void paragraph cannot draw yet is refused by name" {
	let message = "";
	const a = host();
	try {
		render(element(<Text>a <View style={{ width: 4, height: 4 }} /></Text>), a.host, a.root);
	} catch (e) { message = e.message; }
	assert message.indexOf("inline view") >= 0, "a View inside a Text: " + message;
	message = "";
	const d = host();
	try {
		render(element(<Text>a <Text cellWidth={8}>b</Text></Text>), d.host, d.root);
	} catch (e) { message = e.message; }
	assert message.indexOf("outermost Text") >= 0, "cellWidth on a nested Text: " + message;
	resetErrorHalt();
	message = "";
	const e = host();
	try {
		render(element(<Text>a <Text spans={[{ text: "b" }]} /></Text>), e.host, e.root);
	} catch (err) { message = err.message; }
	assert message.indexOf("spans belong on the outermost Text") >= 0, "spans on a nested Text: " + message;
}

test "a key event carries the physical detail the window supplied, to the focused node and its parents" {
	const vh = host();
	let seen = "";
	let inner: VoidNode | null = null;
	render(element(
		<View onKeyDown={(e: NeonEvent): void => { seen = seen + "outer "; }}>
			<View ref={(h: ViewHandle): void => { inner = h.node as VoidNode; }}
				onKeyDown={(e: NeonEvent): void => { seen = seen + `${e.scancode} ${e.mods} ${e.consumedMods} ${e.unshifted} ${e.text} `; }} />
		</View>
	), vh.host, vh.root);
	vh.focus(inner);
	const e = key("A");
	e.scancode = 30;
	e.mods = 1;
	e.consumedMods = 1;
	e.unshifted = 97;
	e.text = "A";
	vh.keyDown(e);
	assert seen === "30 1 1 97 A outer ", "seen: " + seen;
}

test "a focused View hears committed and composing text, and a TextInput keeps its own path" {
	const vh = host();
	let log = "";
	let plain: VoidNode | null = null;
	render(element(
		<View style={{ width: 300, height: 100 }}
			onTextInput={(e: NeonEvent): void => { log = log + "outer:" + e.text + " "; }}>
			<View style={{ width: 100, height: 20 }}
				ref={(h: ViewHandle): void => { plain = h.node as VoidNode; }}
				onTextInput={(e: NeonEvent): void => { log = log + "text:" + e.text + " "; }}
				onPreedit={(e: NeonEvent): void => { log = log + "pre:" + e.text + "@" + e.cursor.toString() + " "; }} />
			<TextInput style={{ width: 100, height: 20 }} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	vh.focus(plain);
	vh.composeText("ni", 2);
	vh.textInput("你");
	vh.commitText("typed");
	assert log === "pre:ni@2 text:你 outer:你 ", "a typed key's text is not a second text event: " + log;
	vh.focus(vh.tree.childrenOf(top(vh))[1]);
	vh.textInput("é");
	assert log === "pre:ni@2 text:你 outer:你 ", "the TextInput took the text, nothing bubbled: " + log;
	assert labelOf(vh.tree.childrenOf(top(vh))[1]).text() === "é", "the field shows the commit";
}

function seen(who: string, sink: string[]): (e: NeonEvent) => void {
	return (e: NeonEvent): void => {
		sink.push(`${who}:${e.type}@${e.locationX},${e.locationY}/${e.x},${e.y} b${e.button} ${e.pressed ? "down" : "up"} d${e.deltaX},${e.deltaY}`);
	};
}

test "pointer events go to the deepest node under the pointer, bubble, and carry coordinates relative to that target" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 300, height: 100, paddingLeft: 20, paddingTop: 20 }}
			onPointerDown={seen("outer", log)} onPointerMove={seen("outer", log)} onPointerUp={seen("outer", log)} onWheel={seen("outer", log)}>
			<View style={{ width: 100, height: 50 }}
				onPointerDown={seen("inner", log)} onPointerMove={seen("inner", log)} onPointerUp={seen("inner", log)} onWheel={seen("inner", log)} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	vh.pointerDown(30.0, 35.0, 0);
	assert log.join("|") === "inner:pointerdown@10,15/30,35 b0 down d0,0|outer:pointerdown@10,15/30,35 b0 down d0,0", "down: " + log.join("|");
	log.length = 0;
	vh.pointerMove(31.0, 36.0, 0, true);
	vh.pointerUp(31.0, 36.0, 0);
	vh.wheel(31.0, 36.0, 0.0, -3.0, DOM_DELTA_LINE);
	assert log.join("|") === "inner:pointermove@11,16/31,36 b0 down d0,0|outer:pointermove@11,16/31,36 b0 down d0,0"
		+ "|inner:pointerup@11,16/31,36 b0 up d0,0|outer:pointerup@11,16/31,36 b0 up d0,0"
		+ "|inner:wheel@11,16/31,36 b0 up d0,-3|outer:wheel@11,16/31,36 b0 up d0,-3", "move, up, wheel: " + log.join("|");
	log.length = 0;
	vh.pointerMove(200.0, 90.0, 0, false);
	assert log.join("|") === "outer:pointermove@200,90/200,90 b0 up d0,0", "outside the inner node only the outer hears: " + log.join("|");
	log.length = 0;
	vh.pointerMove(290.0, 190.0, 0, false);
	assert log.length === 0, "outside everything nothing is heard: " + log.join("|");
}

function pressedWith(mode: string, x: float32, y: float32): string {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 200, height: 100, pointerEvents: mode }} onPointerDown={seen("outer", log)}>
			<View style={{ width: 100, height: 50 }} onPointerDown={seen("inner", log)} />
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	vh.pointerDown(x, y, 1);
	return log.join("|");
}

test "pointerEvents auto, none, box-none and box-only choose the target" {
	assert pressedWith("auto", 10.0, 10.0) === "inner:pointerdown@10,10/10,10 b1 down d0,0|outer:pointerdown@10,10/10,10 b1 down d0,0", "auto: " + pressedWith("auto", 10.0, 10.0);
	assert pressedWith("none", 10.0, 10.0) === "", "none hides the node and its subtree: " + pressedWith("none", 10.0, 10.0);
	assert pressedWith("box-none", 10.0, 10.0) === "inner:pointerdown@10,10/10,10 b1 down d0,0|outer:pointerdown@10,10/10,10 b1 down d0,0", "box-none: the child is the target, the event still bubbles: " + pressedWith("box-none", 10.0, 10.0);
	assert pressedWith("box-none", 150.0, 80.0) === "", "box-none: the box itself is no target: " + pressedWith("box-none", 150.0, 80.0);
	assert pressedWith("box-only", 10.0, 10.0) === "outer:pointerdown@10,10/10,10 b1 down d0,0", "box-only: the box is the target, its child inert: " + pressedWith("box-only", 10.0, 10.0);
	assert pressedWith("box-only", 150.0, 80.0) === "outer:pointerdown@150,80/150,80 b1 down d0,0", "box-only outside the child: " + pressedWith("box-only", 150.0, 80.0);
}

test "a box-only parent takes the focus from its focusable child" {
	const vh = host();
	render(element(
		<View style={{ width: 200, height: 100, pointerEvents: "box-only" }} focusable>
			<View style={{ width: 100, height: 50 }} focusable />
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	vh.clickAt(10.0, 10.0);
	assert vh.focused() === top(vh), "the box, not its child, took the press";
}

test "pressing a component with a pointer, wheel or text handler, or focusable, focuses it, and onPress still fires" {
	const vh = host();
	let pressed = 0;
	render(element(
		<View style={{ width: 400, height: 50, flexDirection: "row" }}>
			<View style={{ width: 100, height: 50 }} onPointerDown={(e: NeonEvent): void => {}} />
			<View style={{ width: 100, height: 50 }} onWheel={(e: NeonEvent): void => {}} />
			<View style={{ width: 100, height: 50 }} focusable />
			<Pressable style={{ width: 100, height: 50 }} onPress={(): void => { pressed = pressed + 1; }} />
		</View>
	), vh.host, vh.root);
	vh.layout(400.0, 50.0);
	const row = top(vh);
	tapAt(vh, 10.0, 10.0);
	assert vh.focused() === vh.tree.childrenOf(row)[0], "onPointerDown makes it focusable";
	tapAt(vh, 110.0, 10.0);
	assert vh.focused() === vh.tree.childrenOf(row)[1], "onWheel makes it focusable";
	tapAt(vh, 210.0, 10.0);
	assert vh.focused() === vh.tree.childrenOf(row)[2], "the focusable prop makes it focusable";
	tapAt(vh, 310.0, 10.0);
	assert pressed === 1, "onPress fired once";
	assert vh.focused() === null, "a pressable with no key handler takes no focus";
}

test "a focused component places the IME rect with its imeRect prop, in its own coordinates" {
	const vh = host();
	const [at, setAt] = createSignal(3);
	let woke = 0;
	let node: VoidNode | null = null;
	render(element(
		<View style={{ width: 300, height: 100, paddingLeft: 20, paddingTop: 30 }}>
			<View style={{ width: 200, height: 24 }} ref={(h: ViewHandle): void => { node = h.node as VoidNode; }}
				imeRect={{ x: at(), y: 4, width: 8, height: 16 }} focusable />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	assert vh.imeRect() === null, "no focus, no rect";
	settle(vh);
	vh.onDirty((): void => { woke = woke + 1; });
	vh.focus(node);
	let r = vh.imeRect() as CaretRect;
	assert r.x === 23.0 && r.y === 34.0 && r.w === 8.0 && r.h === 16.0, `rect ${r.x},${r.y} ${r.w}x${r.h}`;
	assert woke === 1, "focusing it asks for a frame so Ion hears the rect: " + woke.toString();
	setAt(10);
	flush();
	r = vh.imeRect() as CaretRect;
	assert r.x === 30.0, "the rect follows the signal: " + r.x.toString();
	assert woke === 2, "moving it asks for a frame: " + woke.toString();
}

interface Line {
	id: number;
	text: string;
}

function lineRow(item: Accessor<Line>): NeonNode {
	return element(<Text>{item().text}</Text>);
}

function shapeAll(vh: VoidHost, n: VoidNode): void {
	if (n.para !== null) {
		(n.para as NodeRef).textWidth();
		return;
	}
	if (n.ref.kind() === DrawKind.Label) { n.ref.textWidth(); }
	for (const c of vh.tree.childrenOf(n)) { shapeAll(vh, c); }
}

// Labels whose text or style changed since the last paint, or whose shaped layout is out of date.
function textTouched(vh: VoidHost, n: VoidNode): number {
	if (n.para !== null) {
		const row = (n.para as NodeRef).id.index;
		return labelTexts[vh.scene.payloads[row]].stale || vh.scene.changed[row].has(Changed.Text) ? 1 : 0;
	}
	let count: number = 0;
	if (n.ref.kind() === DrawKind.Label) {
		const row = n.ref.id.index;
		if (labelTexts[vh.scene.payloads[row]].stale || vh.scene.changed[row].has(Changed.Text)) { count = 1; }
	}
	for (const c of vh.tree.childrenOf(n)) { count = count + textTouched(vh, c); }
	return count;
}

test "a ForList scroll moves 59 of 60 rows without reshaping or rebuilding them" {
	const vh = host();
	const items: Line[] = [];
	for (let i = 0; i < 60; i += 1) { items.push({ id: i, text: "row " + i.toString() }); }
	const rows = createList<Line>(items);
	render(element(<View style={{ width: 300, height: 1200 }}>{ForList<Line>({ each: rows, children: lineRow })}</View>), vh.host, vh.root);
	vh.layout(300.0, 1200.0);
	shapeAll(vh, vh.root as VoidNode);
	settle(vh);
	const root = vh.root as VoidNode;
	const before = vh.tree.childrenOf(top(vh)).slice(0);
	assert before.length === 61 && textTouched(vh, root) === 0, "60 rows and the region anchor, all shaped and painted: " + textTouched(vh, root).toString();
	rows.remove(0);
	flush();
	rows.push({ id: 60, text: "row 60" });
	flush();
	assert textTouched(vh, root) === 1, "after the ops only the pushed row's label is new: " + textTouched(vh, root).toString();
	vh.layout(300.0, 1200.0);
	const after = vh.tree.childrenOf(top(vh));
	assert after.length === 61 && after[60] === before[60], "still 60 rows before the same anchor";
	for (let i = 0; i < 59; i += 1) {
		assert after[i] === before[i + 1], "row " + (i + 1).toString() + " kept its node";
	}
	assert textTouched(vh, root) === 1, "a layout pass touched no kept row's text: " + textTouched(vh, root).toString();
	assert after[0].ref.local().y === 0.0, "the kept row 1 now sits at the top, y=" + after[0].ref.local().y.toString();
}

test "a pointer, key or press handler that mounts or unmounts handler-bearing nodes does not break the dispatch" {
	const vh = host();
	const [open, setOpen] = createSignal<boolean>(false);
	const log: string[] = [];
	let inner: VoidNode | null = null;
	render(element(
		<View style={{ width: 400, height: 300 }}
			onPointerUp={(e: NeonEvent): void => { log.push("outer up"); setOpen(!open()); }}
			onKeyDown={(e: NeonEvent): void => { log.push("outer key"); }}>
			{Show({ when: open, children: element(
				<View ref={(h: ViewHandle): void => { inner = h.node as VoidNode; }} style={{ width: 400, height: 300 }} focusable
					onPointerUp={(e: NeonEvent): void => { log.push("inner up"); }}
					onKeyDown={(e: NeonEvent): void => { log.push("inner key"); setOpen(false); }} />
			) })}
		</View>
	), vh.host, vh.root);
	vh.layout(400.0, 300.0);
	vh.pointerDown(100.0, 100.0, 0);
	vh.pointerUp(100.0, 100.0, 0);
	flush();
	assert open() && log.join("|") === "outer up", "mounted from a pointer handler; the new node missed the event that made it: " + log.join("|");
	log.length = 0;
	vh.layout(400.0, 300.0);
	vh.pointerUp(100.0, 100.0, 0);
	flush();
	assert !open() && log.join("|") === "inner up|outer up", "unmounted from the parent's handler after the target heard it: " + log.join("|");
	setOpen(true);
	flush();
	vh.layout(400.0, 300.0);
	log.length = 0;
	vh.focus(inner);
	vh.keyDown(key("a"));
	flush();
	assert !open() && log.join("|") === "inner key|outer key", "a key handler that unmounts its own node, and the parent still hears it: " + log.join("|");
}

test "a press handler that mounts a pressable does not break the press dispatch" {
	const vh = host();
	const [more, setMore] = createSignal<boolean>(false);
	let presses = 0;
	render(element(
		<View style={{ width: 200, height: 100 }}>
			<Pressable style={{ width: 200, height: 50 }} onPress={(): void => { presses = presses + 1; setMore(true); }} />
			{Show({ when: more, children: element(
				<Pressable style={{ width: 200, height: 50 }} onPress={(): void => { presses = presses + 100; }} />
			) })}
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	tapAt(vh, 10.0, 10.0);
	flush();
	assert more() && presses === 1, "the press mounted a pressable and fired once: " + presses.toString();
}

test "a pressed node keeps the pointer until that button's release, with coordinates relative to it outside its box" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 300, height: 100 }} onPointerMove={seen("outer", log)} onPointerUp={seen("outer", log)}>
			<View style={{ width: 100, height: 50 }} onPointerDown={seen("inner", log)} onPointerMove={seen("inner", log)} onPointerUp={seen("inner", log)} />
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	vh.pointerDown(10.0, 10.0, 0);
	log.length = 0;
	vh.pointerMove(250.0, 80.0, 0, true);
	vh.pointerDown(250.0, 80.0, 2);
	vh.pointerUp(250.0, 80.0, 2);
	vh.pointerUp(260.0, 90.0, 0);
	assert log.join("|") === "inner:pointermove@250,80/250,80 b0 down d0,0|outer:pointermove@250,80/250,80 b0 down d0,0"
		+ "|inner:pointerdown@250,80/250,80 b2 down d0,0"
		+ "|inner:pointerup@250,80/250,80 b2 up d0,0|outer:pointerup@250,80/250,80 b2 up d0,0"
		+ "|inner:pointerup@260,90/260,90 b0 up d0,0|outer:pointerup@260,90/260,90 b0 up d0,0", "captured: " + log.join("|");
	log.length = 0;
	vh.pointerMove(250.0, 80.0, 0, false);
	assert log.join("|") === "outer:pointermove@250,80/250,80 b0 up d0,0", "released, the node under the pointer hears again: " + log.join("|");
}

test "a View hears the pointer enter it and leave it once, not when it goes between its children, and leave with the window" {
	const vh = host();
	const log: string[] = [];
	const say = (who: string): ((e: NeonEvent) => void) => (e: NeonEvent): void => { log.push(`${who} ${e.type} ${e.locationX}`); };
	render(element(
		<View style={{ width: 300, height: 100, flexDirection: "row" }}>
			<View style={{ width: 200, height: 100, flexDirection: "row" }} onPointerEnter={say("pane")} onPointerLeave={say("pane")}>
				<View style={{ width: 100, height: 100 }} onPointerLeave={say("left")} />
				<View style={{ width: 100, height: 100 }} />
			</View>
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	const heard = (): string => { const all = log.join("|"); log.length = 0; return all; };
	vh.pointerMove(10.0, 10.0, 0, false);
	assert heard() === "pane pointerenter 10";
	vh.pointerMove(150.0, 10.0, 0, false);
	const between = heard();
	assert between === "left pointerleave 150", between;
	vh.pointerMove(250.0, 10.0, 0, false);
	const gone = heard();
	assert gone === "pane pointerleave 250", gone;
	vh.pointerMove(150.0, 10.0, 0, false);
	vh.pointerLeave();
	const out = heard();
	assert out.startsWith("pane pointerenter 150|pane pointerleave"), out;
	vh.pointerLeave();
	assert heard() === "", "a pointer that is out leaves nothing";
}

test "a captured node that unmounts gives the pointer back to the node under it" {
	const vh = host();
	const [shown, setShown] = createSignal<boolean>(true);
	const log: string[] = [];
	render(element(
		<View style={{ width: 300, height: 100 }} onPointerMove={seen("outer", log)}>
			{Show({ when: shown, children: element(
				<View style={{ width: 100, height: 50 }} onPointerDown={(e: NeonEvent): void => { setShown(false); }} onPointerMove={seen("inner", log)} />
			) })}
		</View>
	), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	vh.pointerDown(10.0, 10.0, 0);
	flush();
	vh.layout(300.0, 100.0);
	vh.pointerMove(250.0, 80.0, 0, true);
	assert log.join("|") === "outer:pointermove@250,80/250,80 b0 down d0,0", "the gone node hears nothing: " + log.join("|");
}

test "pointer and wheel events carry the window's modifiers and a time" {
	const vh = host();
	const log: string[] = [];
	const times: number[] = [];
	const mods = (e: NeonEvent): void => {
		log.push(`${e.type} shift=${e.shiftKey} ctrl=${e.ctrlKey} alt=${e.altKey} meta=${e.metaKey} mods=${e.mods}`);
		times.push(e.timeStamp);
	};
	render(element(
		<View style={{ width: 100, height: 100 }} onPointerDown={mods} onPointerMove={mods} onPointerUp={mods} onWheel={mods} />
	), vh.host, vh.root);
	vh.layout(100.0, 100.0);
	vh.pointerDown(10.0, 10.0, 0, 1);
	vh.pointerMove(20.0, 10.0, 0, true, 5);
	vh.pointerUp(20.0, 10.0, 0, 2);
	vh.wheel(20.0, 10.0, 0.0, 1.0, DOM_DELTA_LINE, 8);
	vh.pointerMove(30.0, 10.0, 0, false);
	assert log.join("|") === [
		"pointerdown shift=true ctrl=false alt=false meta=false mods=1",
		"pointermove shift=true ctrl=false alt=true meta=false mods=5",
		"pointerup shift=false ctrl=true alt=false meta=false mods=2",
		"wheel shift=false ctrl=false alt=false meta=true mods=8",
		"pointermove shift=false ctrl=false alt=false meta=false mods=0",
	].join("|"), log.join("|");
	assert times[0] > 0 && times[1] >= times[0] && times[4] >= times[3], "timeStamps rise: " + times.join(",");
}

test "a style change that only moves layout asks the window for a frame" {
	const vh = host();
	let woke = 0;
	vh.onDirty((): void => { woke = woke + 1; });
	const [rowHeight, setRowHeight] = createSignal<number>(0);
	render(element(<View style={{ width: 400 }}><View style={{ height: rowHeight() }} /><View style={{ height: 10 }} /></View>), vh.host, vh.root);
	vh.layout(400.0, 300.0);
	settle(vh);
	const before = woke;
	setRowHeight(18);
	flush();
	assert woke === before + 1, "a height-only change woke the host: " + (woke - before).toString();
	vh.layout(400.0, 300.0);
	assert vh.tree.childrenOf(top(vh))[1].ref.local().y === 18.0, "the next layout moves the row below: y=" + vh.tree.childrenOf(top(vh))[1].ref.local().y.toString();
}

test "a View's handle focuses it on the Void host and blur clears it" {
	const vh = host();
	let log = "";
	let grid: ViewHandle | null = null;
	render(element(<View ref={(h: ViewHandle): void => { grid = h; h.focus(); }} focusable={true}
		onFocus={(e: NeonEvent): void => { log += "focus;"; }} onBlur={(e: NeonEvent): void => { log += "blur;"; }} />), vh.host, vh.root);
	assert log === "focus;", "focused on mount: " + log;
	(grid as ViewHandle).blur();
	assert log === "focus;blur;", "blur: " + log;
	(grid as ViewHandle).blur();
	assert log === "focus;blur;", "a second blur of an unfocused view fires nothing: " + log;
}
