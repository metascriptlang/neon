import { createVoidHostWith, VoidHost, VoidNode } from "../../src/platform/void/host";
import { Scene2D, NodeRef, content, filterChain } from "../../../void/src/void2d/node";
import { labelTexts } from "../../../void/src/void2d/labelText";
import { lineBoxAt, textLayout } from "../../../void/src/void2d/render";
import { Style, TextAlign } from "../../src/render/style";
import { create } from "../../../void/src/void2d/scene";
import { Filter, FilterKind, rgba } from "../../../void/src/void2d/types";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { TextLayout, LineBox, Align } from "../../../void/src/void2d/textLayout";
import { createSignal } from "../../src/core/signal";
import { flush, resetErrorHalt } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { NeonNode } from "../../src/render/hostTypes";
import { Pressable, Text, View } from "../../src/components/primitives";

function testFont(): FontId {
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font ../void/assets/font.ttf did not load"); }
	return font.value;
}

const FONT = testFont();
const LONG = "a sentence long enough to wrap in a narrow column";
const ELLIPSIS: int32 = 0x2026;

function mounted(app: NeonNode, w: float32): VoidHost {
	const vh = createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), FONT);
	render(app, vh.host, vh.root);
	vh.layout(w, 400.0);
	return vh;
}

function child(vh: VoidHost, n: VoidNode, i: int32): VoidNode { return vh.tree.childrenOf(n)[i]; }

function oneLine(s: string, size: float32 = 14.0): float32 {
	const laid = TextLayout.layout(s, { font: FONT, size, letterSpacing: 0.0, lineSpacing: 0.0, maxWidth: 0.0, align: Align.Left });
	if (!laid.ok || !(laid.value.height > 0.0)) { throw new Error("the reference layout of one line has no height"); }
	return Math.ceil(laid.value.height) as float32;
}

test "a Text in a column takes the height of its one line" {
	const vh = mounted(element(<View style={{ flexDirection: "column" }}><Text style={{ fontSize: 14 }}>Hello</Text></View>), 480.0);
	const t = child(vh, child(vh, vh.root as VoidNode, 0), 0);
	assert t.ref.content().h === oneLine("Hello"), `one line high, got ${t.ref.content().h}`;
	assert t.ref.content().w === 480.0, `stretched across the column, got ${t.ref.content().w}`;
}

test "a Text in a narrow column wraps and grows a line per wrap" {
	const vh = mounted(element(<View style={{ width: 80 }}><Text style={{ fontSize: 14 }}>{LONG}</Text></View>), 480.0);
	const t = child(vh, child(vh, vh.root as VoidNode, 0), 0);
	assert t.ref.content().h >= 2.0 * oneLine(LONG), `wrapped onto several lines, got ${t.ref.content().h}`;
}

test "a flex-start Pressable wraps its Text instead of shrinking to its padding" {
	const vh = mounted(element(
		<View style={{ flexDirection: "column" }}>
			<Pressable style={{ alignSelf: "flex-start", padding: 14 }}><Text style={{ fontSize: 14 }}>Press me</Text></Pressable>
		</View>
	), 480.0);
	const p = child(vh, child(vh, vh.root as VoidNode, 0), 0);
	const t = child(vh, p, 0);
	assert t.ref.content().w > 0.0 && t.ref.content().w < 480.0, `the Text is as wide as its words, got ${t.ref.content().w}`;
	assert p.ref.content().h === 28.0 + t.ref.content().h, `the Pressable is its Text plus padding, got ${p.ref.content().h}`;
}

test "a Text whose content changes is measured again" {
	const [word, setWord] = createSignal("one");
	const vh = mounted(element(<View style={{ width: 80 }}><Text style={{ fontSize: 14 }}>{word()}</Text></View>), 480.0);
	const t = child(vh, child(vh, vh.root as VoidNode, 0), 0);
	const before = t.ref.content().h;
	setWord(LONG);
	flush();
	vh.layout(480.0, 400.0);
	assert t.ref.content().h > before, `the longer text grows the Text, ${before} then ${t.ref.content().h}`;
}

test "a nested Text has its own fontSize: the line grows with the tallest, a smaller one leaves it, and a change is measured again" {
	const [size, setSize] = createSignal<number | null>(28);
	const vh = mounted(element(<View style={{ alignItems: "flex-start" }}>
		<Text style={{ fontSize: 14 }}>small <Text style={{ fontSize: size() }}>nested</Text></Text>
	</View>), 480.0);
	const t = child(vh, child(vh, vh.root as VoidNode, 0), 0);
	const box = (): string => {
		flush();
		vh.layout(480.0, 400.0);
		return `${t.ref.content().w}x${t.ref.content().h}`;
	};
	const wide = (): float32 => t.ref.content().w;
	const big = box();
	assert big.endsWith(`x${oneLine("nested", 28.0)}`), `as high as a line at 28, ${oneLine("nested", 28.0)}: ${big}`;
	const bigWide = wide();
	setSize(null);
	const same = box();
	assert same.endsWith(`x${oneLine("nested")}`) && wide() < bigWide, `at the Text's own 14 again: ${same}, was ${big}`;
	const sameWide = wide();
	setSize(7);
	const small = box();
	assert small.endsWith(`x${oneLine("nested")}`) && wide() < sameWide, `narrower at 7, and no lower: ${small}, was ${same}`;
}

test "a nested fontSize wraps by its own width, and a row without it stays low" {
	const word = TextLayout.layout("words", { font: FONT, size: 40.0, letterSpacing: 0.0, lineSpacing: 0.0, maxWidth: 0.0, align: Align.Left });
	assert word.ok;
	const vh = mounted(element(<View style={{ width: Math.ceil(word.value.width) + 1 }}>
		<Text style={{ fontSize: 14 }}>ab <Text style={{ fontSize: 40 }}>words words</Text></Text>
	</View>), 480.0);
	const laid = (child(vh, child(vh, vh.root as VoidNode, 0), 0).para as NodeRef).textLayout();
	assert laid.lines.length === 3, `"ab" and each "words" on a row of their own, got ${laid.lines.length}`;
	assert laid.lines[0].height < laid.lines[1].height, `the first row holds small text alone: ${laid.lines[0].height} against ${laid.lines[1].height}`;
}

test "numberOfLines one keeps a long Text on one line in a narrow column" {
	const vh = mounted(element(<View style={{ width: 80 }}><Text numberOfLines={1} style={{ fontSize: 14 }}>{LONG}</Text></View>), 480.0);
	const t = child(vh, child(vh, vh.root as VoidNode, 0), 0);
	assert t.ref.content().h === oneLine(LONG), `one line high, got ${t.ref.content().h}`;
	assert t.ref.content().w <= 80.0, `no wider than its column, got ${t.ref.content().w}`;
}

test "a numberOfLines that drops back to zero lets the Text wrap again" {
	const [lines, setLines] = createSignal<number>(1);
	const vh = mounted(element(<View style={{ width: 80 }}><Text numberOfLines={lines()} style={{ fontSize: 14 }}>{LONG}</Text></View>), 480.0);
	const t = child(vh, child(vh, vh.root as VoidNode, 0), 0);
	assert t.ref.content().h === oneLine(LONG), `one line high while clamped, got ${t.ref.content().h}`;
	setLines(0);
	flush();
	vh.layout(480.0, 400.0);
	assert t.ref.content().h >= 2.0 * oneLine(LONG), `wrapped again once unclamped, got ${t.ref.content().h}`;
}

test "numberOfLines above one takes that many rows, ends in an ellipsis, and leaves a shorter Text alone" {
	const [lines, setLines] = createSignal<number>(2);
	const vh = mounted(element(<View style={{ width: 80, alignItems: "stretch" }}>
		<Text numberOfLines={lines()} style={{ fontSize: 14 }}>{LONG}</Text>
		<Text numberOfLines={3} style={{ fontSize: 14 }}>one</Text>
	</View>), 480.0);
	const t = child(vh, child(vh, vh.root as VoidNode, 0), 0);
	const shown = (): string => {
		const l = (t.para as NodeRef).textLayout();
		const last = l.lines[l.lines.length - 1];
		return `${l.lines.length} rows, ellipsis ${l.glyphs[last.firstGlyph + last.glyphCount - 1].codepoint === ELLIPSIS}`;
	};
	assert Math.abs(t.ref.content().h - 2.0 * oneLine(LONG)) <= 1.0 && shown() === "2 rows, ellipsis true", `two rows, got ${t.ref.content().h}, ${shown()}`;
	assert child(vh, child(vh, vh.root as VoidNode, 0), 1).ref.content().h === oneLine("one"), "a Text that needs one takes one";
	setLines(3);
	flush();
	vh.layout(480.0, 400.0);
	assert Math.abs(t.ref.content().h - 3.0 * oneLine(LONG)) <= 1.0 && shown() === "3 rows, ellipsis true", `three once asked, got ${t.ref.content().h}, ${shown()}`;
	setLines(0);
	flush();
	vh.layout(480.0, 400.0);
	assert t.ref.content().h > 3.0 * oneLine(LONG) && shown().endsWith("ellipsis false"), `all of it, got ${t.ref.content().h}, ${shown()}`;
}

test "a word wider than its box breaks, and one that fits the next row does not" {
	const vh = mounted(element(<View style={{ width: 60 }}>
		<Text style={{ fontSize: 14 }}>abcdefghijklmnopqrstuvwxyz</Text>
		<Text style={{ fontSize: 14 }}>abcd efghi</Text>
	</View>), 480.0);
	const box = child(vh, vh.root as VoidNode, 0);
	const rows = (at: int32): string => (child(vh, box, at).para as NodeRef).textLayout().lines.map((l: LineBox): string => l.indexStart.toString()).join(",");
	assert child(vh, box, 0).ref.content().w <= 60.0 && rows(0) !== "0", "the long word goes on in the next row: " + rows(0);
	assert rows(1) === "0,5", "the second word stays whole: " + rows(1);
}

test "ellipsizeMode head keeps the one line and clip is refused by name" {
	const vh = mounted(element(<View style={{ width: 80 }}><Text numberOfLines={1} ellipsizeMode="head" style={{ fontSize: 14 }}>{LONG}</Text></View>), 480.0);
	const t = child(vh, child(vh, vh.root as VoidNode, 0), 0);
	assert t.ref.content().h === oneLine(LONG), `one line high, got ${t.ref.content().h}`;
	let message = "";
	try {
		mounted(element(<View style={{ width: 80 }}><Text numberOfLines={1} ellipsizeMode="clip" style={{ fontSize: 14 }}>{LONG}</Text></View>), 480.0);
	} catch (e) {
		message = (e as Error).message;
	}
	assert message.includes("ellipsizeMode clip"), `refused naming the mode, got "${message}"`;
}

test "a Text's textStrokeWidth outlines its glyphs by half the stroke outside them, follows a signal, and clears" {
	const [stroke, setStroke] = createSignal<number | null>(6);
	const app = element(<View style={{ flexDirection: "column" }}>
		<Text style={stroke() === null ? { fontSize: 14 } as Style : { fontSize: 14, textStrokeWidth: stroke() as number, textStrokeColor: "#ff0000" } as Style}>Hello</Text>
	</View>);
	when (voidTextOutline) {
		const vh = mounted(app, 480.0);
		const t = child(vh, child(vh, vh.root as VoidNode, 0), 0);
		const label = t.para as NodeRef;
		const row = label.scene.payloads[label.id.index];
		assert labelTexts[row].outlineWidth === 3.0 && labelTexts[row].outlineColor.r === 1.0, `a 6-wide stroke is a 3-wide outline: ${labelTexts[row].outlineWidth}`;
		setStroke(10); flush();
		assert labelTexts[row].outlineWidth === 5.0, `the outline follows the stroke: ${labelTexts[row].outlineWidth}`;
		setStroke(null); flush();
		assert labelTexts[row].outlineWidth === 0.0, `a style without a stroke clears the outline: ${labelTexts[row].outlineWidth}`;
	} else {
		let message = "";
		try { mounted(app, 480.0); } catch (error) { message = error.message; } finally { resetErrorHalt(); }
		assert message.includes("textStrokeWidth needs void2d's text outline; build with -d:voidTextOutline"), message;
	}
}

test "a span that sets its own text stroke is refused by name: a Void paragraph has one outline" {
	let message = "";
	try {
		mounted(element(<Text style={{ fontSize: 14 }}>plain <Text style={{ textStrokeWidth: 2, textStrokeColor: "#000" }}>stroked</Text></Text>), 480.0);
	} catch (e) {
		message = (e as Error).message;
	} finally { resetErrorHalt(); }
	assert message.includes("a span changes its text stroke"), message;
}

function shadowsOf(vh: VoidHost, style: () => Style): () => Filter[] {
	render(element(<Text style={style()}>Hello</Text>), vh.host, vh.root);
	vh.layout(480.0, 400.0);
	const label = child(vh, vh.root as VoidNode, 0).para as NodeRef;
	return (): Filter[] => [...label.filterChain().steps];
}

test "a Text's textShadow is one drop shadow under its glyphs, half its blur as the sigma, follows a signal, and clears" {
	const [shadow, setShadow] = createSignal<string | null>("1px 2px 6px #ff0000");
	const cast = shadowsOf(createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), FONT), (): Style => ({ fontSize: 14, color: "#00ff00", textShadow: shadow() }));
	assert cast().length === 1 && cast()[0].kind === FilterKind.DropShadow, `one shadow, got ${cast().length}`;
	assert cast()[0].offsetX === 1.0 && cast()[0].offsetY === 2.0 && cast()[0].radius === 3.0 && cast()[0].color.r === 1.0, `offset, sigma and colour: ${cast()[0].radius}`;
	setShadow("1px 1px"); flush();
	assert cast()[0].radius === 0.0 && cast()[0].color.g === 1.0 && cast()[0].color.r === 0.0, "no blur is a sharp shadow, and no colour is the text's own";
	setShadow("none"); flush();
	assert cast().length === 0, "none casts nothing";
	setShadow("0 0 4px #fff"); flush();
	assert cast().length === 1, "a shadow comes back";
	setShadow(null); flush();
	assert cast().length === 0, "a style without a shadow clears it";
}

test "a textShadow a Void text cannot cast is refused by name" {
	const said = (app: NeonNode): string => {
		try { mounted(app, 480.0); } catch (e) { return (e as Error).message; } finally { resetErrorHalt(); }
		return "";
	};
	const two = said(element(<Text style={{ textShadow: "0 0 1px #000, 0 0 2px #000" }}>x</Text>));
	assert two.includes("lists 2 shadows"), two;
	const spread = said(element(<Text style={{ textShadow: "0 0 1px 2px #000" }}>x</Text>));
	assert spread.includes("needs two to three lengths"), spread;
	const inset = said(element(<Text style={{ textShadow: "inset 0 0 1px #000" }}>x</Text>));
	assert inset.includes("is inset"), inset;
	const blur = said(element(<Text style={{ textShadow: "0 0 -1px #000" }}>x</Text>));
	assert blur.includes("negative blur"), blur;
	const span = said(element(<Text>a <Text style={{ textShadow: "0 0 1px #000" }}>b</Text></Text>));
	assert span.includes("a span changes its text shadow"), span;
	const boxed = said(element(<Text style={{ textShadow: "0 0 1px #000" }}>a <Text style={{ backgroundColor: "#fff" }}>b</Text></Text>));
	assert boxed.includes("a span with a background"), boxed;
}

test "a Text's textAlign places its line in its box: left at 0, center in the middle, right at the end; justify is refused by name" {
	const xs: float32[] = [];
	let width: float32 = 0.0;
	for (const align of ["left", "center", "right"]) {
		const vh = mounted(element(<View style={{ flexDirection: "column" }}>
			<Text style={{ fontSize: 14, width: 300, textAlign: align as TextAlign }}>Hi</Text>
		</View>), 480.0);
		const t = child(vh, child(vh, vh.root as VoidNode, 0), 0);
		const line = (t.para as NodeRef).lineBoxAt(0);
		xs.push(line.x);
		width = line.width;
	}
	assert width > 0.0 && width < 300.0, `the line is narrower than its box: ${width}`;
	assert Math.abs(xs[0]) < 0.01, `left starts at 0: ${xs[0]}`;
	assert Math.abs(xs[1] - (300.0 - width) / 2.0) < 0.01, `center sits in the middle: ${xs[1]} for a ${width} line`;
	assert Math.abs(xs[2] - (300.0 - width)) < 0.01, `right ends at the box's edge: ${xs[2]} for a ${width} line`;
	let message = "";
	try {
		mounted(element(<Text style={{ fontSize: 14, width: 300, textAlign: "justify" }}>Hi</Text>), 480.0);
	} catch (e) {
		message = (e as Error).message;
	} finally { resetErrorHalt(); }
	assert message.includes("textAlign justify has no Void layout"), message;
}
