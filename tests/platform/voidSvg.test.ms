// An <Svg> on the Void host: its display list (src/components/svg/scene.ms encodeScene) recorded into one void2d picture,
// as src/platform/macos/svg.m paints the same list.
import { element } from "../../src/macros/ui/element";
import { render, HostNode } from "../../src/render/host";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { createVoidHost, VoidNode } from "../../src/platform/void/host";
import { recordSvg, viewBoxMatrix } from "../../src/platform/void/svgPicture";
import { Svg, Path, Circle } from "../../src/components/svg/elements";
import { Picture, StrokeCap, StrokeJoin, StrokeStyle } from "../../../void/src/void2d/pictureData";
import { NodeRef } from "../../../void/src/void2d/node";

function near(a: float32, b: float32): boolean { return Math.abs(a - b) < 1e-4; }

test "a viewBox maps meet, slice and none as SVG 1.1 §7.8, with the alignment's offset" {
	const meet = viewBoxMatrix(48.0, 24.0, 0.0, 0.0, 24.0, 24.0, 5 as int32, 0 as int32);
	assert near(meet.a, 1.0) && near(meet.d, 1.0) && near(meet.tx, 12.0) && near(meet.ty, 0.0), `xMidYMid meet: ${meet.a} ${meet.tx}`;
	const slice = viewBoxMatrix(48.0, 24.0, 0.0, 0.0, 24.0, 24.0, 1 as int32, 1 as int32);
	assert near(slice.a, 2.0) && near(slice.tx, 0.0), `xMinYMin slice: ${slice.a} ${slice.tx}`;
	const none = viewBoxMatrix(48.0, 24.0, 2.0, 0.0, 24.0, 24.0, 0 as int32, 0 as int32);
	assert near(none.a, 2.0) && near(none.d, 1.0) && near(none.tx, -4.0), `none stretches: ${none.a} ${none.d} ${none.tx}`;
}

test "a filled path is recorded in viewBox space scaled to the frame, then the matrix X sets" {
	const p = recordSvg("V 0 0 24 24 5 0 X 1 0 0 1 2 0 F c 255 0 0 1 S n E 0 W 1 0 0 4 D 0 0 M 0 0 L 10 0 L 10 10 Z O", 48.0, 48.0);
	assert p.draws.length === 1, `one fill: ${p.draws.length}`;
	assert near(p.points[0], 4.0) && near(p.points[1], 0.0) && near(p.points[2], 24.0), `x2 scale after a 2 unit shift: ${p.points[0]} ${p.points[1]} ${p.points[2]}`;
	assert near(p.draws[0].paint.color.r, 1.0) && p.draws[0].stroke === null;
}

test "a stroke keeps its width, caps, joins and dashes in X's space, under the composed matrix" {
	const p = recordSvg("X 2 0 0 2 0 0 F n S c 0 0 0 1 E 0 W 3 1 2 8 D 2 4 2 1 M 0 0 L 10 0 O", 20.0, 20.0);
	assert p.draws.length === 1, `one stroke: ${p.draws.length}`;
	const style = p.draws[0].stroke as StrokeStyle;
	assert near(style.width, 3.0) && style.cap === StrokeCap.Round && style.join === StrokeJoin.Bevel && near(style.miterLimit, 8.0), `${style.width}`;
	assert style.dashes.length === 2 && near(style.dashes[0], 4.0) && near(style.dashes[1], 2.0) && near(style.dashOffset, 1.0), style.dashes.join(",");
	assert near(p.draws[0].matrix.a, 2.0), "the stroke draw keeps the matrix its width is measured under";
}

test "an op encodeScene does not write, and Svg text, are refused by name" {
	let unknown = "";
	try { recordSvg("M 0 0 Y 1", 10.0, 10.0); } catch (e) { unknown = (e as Error).message; }
	assert unknown.includes("\"Y\""), unknown;
	let text = "";
	try { recordSvg("T 0 0", 10.0, 10.0); } catch (e) { text = (e as Error).message; }
	assert text.includes("T op"), text;
}

test "an <Svg> on the Void host draws its display list as a picture, and records it again when its frame changes" {
	const vh = createVoidHost();
	const [size, setSize] = createSignal<number>(24);
	render(element(
		<Svg width={size()} height={size()} viewBox="0 0 24 24">
			<Path d="M2 12 L22 12" stroke="#000000" strokeWidth={2} strokeDasharray={[3, 1]} />
			<Circle cx={12} cy={12} r={4} fill="#ff0000" />
		</Svg>
	), vh.host, vh.root);
	vh.layout(100.0, 100.0);
	const svg = vh.tree.childrenOf(vh.root as VoidNode)[0];
	assert svg.tag === "svg" && svg.svgPicture !== null, `the svg node holds a picture: ${svg.tag}`;
	const held = svg.svgPicture as NodeRef;
	const first = held.scene.meshes[held.scene.payloads[held.liveRow("test")]].picture;
	assert first !== null && (first as Picture).draws.length === 3, `the path's fill (black, SVG's initial fill) and dashed stroke, and the circle's fill: ${first !== null ? (first as Picture).draws.length : -1}`;
	setSize(48);
	flush();
	vh.layout(100.0, 100.0);
	const second = held.scene.meshes[held.scene.payloads[held.liveRow("test")]].picture;
	assert second !== null && (second as Picture).hash !== (first as Picture).hash, "the bigger frame recorded the list again";
}
