// GridText's shapingBreaks where Void joins glyphs, so tests/run.sh builds this file with -d:voidShaper.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { flush } from "../../src/core/runtime";
import { render } from "../../src/render/host";
import { View } from "../../src/components/primitives";
import { GridText } from "../../src/components/areaPrimitives";
import { createVoidHostWith, VoidHost, VoidNode } from "../../src/platform/void/host";
import { TextSpan } from "../../src/render/hostTypes";
import { Scene2D, NodeRef } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { textWidth } from "../../../void/src/void2d/render";
import { rgba, trs2d } from "../../../void/src/void2d/types";
import { placeLabel } from "../../../void/src/void2d/labelText";
import { addFont } from "../../../void/src/void2d/font";

// A font whose "fi" is one glyph.
function joiningHost(): VoidHost {
	const joining = addFont("../void/tests/fonts/shapeFixture.ttf");
	if (!joining.ok) { throw new Error("the joining font did not load; run from the Neon checkout root beside ../void"); }
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), joining.value);
}

function glyphsDrawn(vh: VoidHost, label: NodeRef): int32 {
	label.textWidth();
	return placeLabel(vh.scene.payloads[label.id.index], trs2d(0.0, 0.0, 0.0, 1.0, 1.0), 1.0).placed.length as int32;
}

function rowOf(vh: VoidHost): NodeRef {
	const view = vh.tree.childrenOf(vh.root as VoidNode)[0];
	return vh.tree.childrenOf(view)[0].para as NodeRef;
}

test "shapingBreaks keeps two letters apart in a font that joins them, and follows a change" {
	const vh = joiningHost();
	const [breaks, setBreaks] = createSignal<int32[]>([1]);
	render(element(<View style={{ width: 300 }}><GridText cellWidth={10} shapingBreaks={breaks()}>fi</GridText></View>), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	const label = rowOf(vh);
	assert glyphsDrawn(vh, label) === 2, "f and i: " + glyphsDrawn(vh, label).toString();
	setBreaks([]);
	flush();
	assert glyphsDrawn(vh, label) === 1, "joined: " + glyphsDrawn(vh, label).toString();
}

test "a row that shrinks before its shapingBreaks do is laid out, and one that grows again has them" {
	const vh = joiningHost();
	const [breaks, setBreaks] = createSignal<int32[]>([9]);
	const [spans, setSpans] = createSignal<TextSpan[]>([{ text: "bbbbbbbbfi" }]);
	render(element(<View style={{ width: 300 }}><GridText cellWidth={10} shapingBreaks={breaks()} spans={spans()} /></View>), vh.host, vh.root);
	vh.layout(300.0, 100.0);
	const label = rowOf(vh);
	assert glyphsDrawn(vh, label) === 10, "a break before the last letter: " + glyphsDrawn(vh, label).toString();
	setSpans([{ text: "bfi" }]);
	flush();
	vh.layout(300.0, 100.0);
	assert glyphsDrawn(vh, label) === 2, "three letters, the last two joined: " + glyphsDrawn(vh, label).toString();
	setSpans([{ text: "bbbbbbbbfi" }]);
	flush();
	assert glyphsDrawn(vh, label) === 10, "the break is back: " + glyphsDrawn(vh, label).toString();
	setSpans([{ text: "bfi" }]);
	setBreaks([]);
	flush();
	vh.layout(300.0, 100.0);
	assert glyphsDrawn(vh, label) === 2, "both at once: " + glyphsDrawn(vh, label).toString();
}
