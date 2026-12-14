import { createVoidHostWith, VoidHost, VoidNode } from "../../src/platform/void/host";
import { Scene2D, localToGlobal, filterChain } from "../../../void/src/void2d/node";
import { FilterKind } from "../../../void/src/void2d/types";
import { resetErrorHalt } from "../../src/core/runtime";
import { create } from "../../../void/src/void2d/scene";
import { rgba, vec2, Vec2 } from "../../../void/src/void2d/types";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { NeonNode } from "../../src/render/hostTypes";
import { View } from "../../src/components/primitives";

function testFont(): FontId {
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font ../void/assets/font.ttf did not load"); }
	return font.value;
}

const FONT = testFont();

function mounted(app: NeonNode): VoidHost {
	const vh = createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), FONT);
	render(app, vh.host, vh.root);
	vh.layout(400.0, 400.0);
	return vh;
}

function box(vh: VoidHost): VoidNode { return vh.tree.childrenOf(vh.root as VoidNode)[0]; }

function near(p: Vec2, x: float32, y: float32): boolean {
	return Math.abs(p.x - x) < 0.001 && Math.abs(p.y - y) < 0.001;
}

function at(n: VoidNode, x: float32, y: float32): Vec2 { return n.ref.localToGlobal(vec2(x, y)); }

test "rotate turns a View about its centre, as CSS does" {
	const vh = mounted(element(<View style={{ marginLeft: 20, marginTop: 10, width: 14, height: 14, transform: "rotate(90deg)" }} />));
	const n = box(vh);
	const tl = at(n, 0.0, 0.0);
	assert near(tl, 34.0, 10.0), `the top-left corner turns to the top-right, got ${tl.x},${tl.y}`;
	const mid = at(n, 7.0, 7.0);
	assert near(mid, 27.0, 17.0), `the centre stays put, got ${mid.x},${mid.y}`;
}

test "translate and scale compose about the centre and leave onLayout's frame alone" {
	let seen = "";
	const vh = mounted(element(
		<View style={{ marginLeft: 20, width: 10, height: 10, transform: "translate(5px, 3px) scale(2)" }}
			onLayout={(e) => { seen = `${e.x},${e.y},${e.width},${e.height}`; }} />
	));
	const tl = at(box(vh), 0.0, 0.0);
	assert near(tl, 20.0, -2.0), `scaled 2x about the centre (25,5) then moved by (5,3), got ${tl.x},${tl.y}`;
	assert seen === "20,0,10,10", `onLayout reports the untransformed frame, got ${seen}`;
}

test "a changed transform follows, and none returns the View to its frame" {
	const [t, setT] = createSignal<string | null>("rotate(180deg)");
	const vh = mounted(element(<View style={{ width: 10, height: 10, transform: t() }} />));
	const n = box(vh);
	assert near(at(n, 0.0, 0.0), 10.0, 10.0), "rotated half a turn";
	setT("rotate(0.25turn)");
	flush();
	assert near(at(n, 0.0, 0.0), 10.0, 0.0), "a quarter turn";
	setT(null);
	flush();
	assert near(at(n, 0.0, 0.0), 0.0, 0.0), "back at its frame";
	assert n.ref.local().rotation === 0.0, "no rotation left";
}

test "a resized View keeps turning about its new centre" {
	const [w, setW] = createSignal(10);
	const vh = mounted(element(<View style={{ width: w(), height: 10, transform: "rotate(180deg)" }} />));
	const n = box(vh);
	setW(20);
	flush();
	vh.layout(400.0, 400.0);
	assert near(at(n, 0.0, 0.0), 20.0, 10.0), `turned about (10,5), got ${at(n, 0.0, 0.0).x},${at(n, 0.0, 0.0).y}`;
}

test "a transform Void cannot draw is an error, not a silent drop" {
	let caught = "";
	try { mounted(element(<View style={{ width: 10, height: 10, transform: "skewX(10deg)" }} />)); }
	catch (e) { caught = (e as Error).message; }
	assert caught.length > 0, "skew is refused";
	caught = "";
	try { mounted(element(<View style={{ width: 10, height: 10, transform: "rotate(10deg)", transformOrigin: "top left" }} />)); }
	catch (e) { caught = (e as Error).message; }
	assert caught.includes("transformOrigin"), `a transformOrigin other than the centre is refused, got "${caught}"`;
}

test "perspective with rotateY tilts a View's subtree as one plane about its centre, and hits follow the tilted plane" {
	const vh = mounted(element(<View style={{ width: 400, height: 400 }}>
		<View style={{ position: "absolute", left: 100, top: 100, width: 100, height: 100, transform: "perspective(1000px) rotateY(20deg)" }}>
			<View style={{ width: 100, height: 100 }} />
		</View>
	</View>));
	const tilted = vh.tree.childrenOf(box(vh))[0];
	const face = vh.tree.childrenOf(tilted)[0];
	assert vh.hitAt(103.0, 150.0) === face, "the near edge came forward to x 102.2, so 103 is on the card";
	assert vh.hitAt(198.0, 150.0) !== face, "the far edge went back to x 196.2, so 198 misses though the frame reaches 200";
	assert vh.hitAt(105.0, 99.6) === face, "the near edge grew past the frame's top, to y 99.1";
	assert vh.hitAt(195.0, 100.5) !== face, "the far edge shrank below the frame's top, to y 100.8";
}

test "a tilt that goes back to none or to a 2D transform leaves the plane flat again" {
	const [css, setCss] = createSignal("perspective(1000px) rotateY(20deg)");
	const vh = mounted(element(<View style={{ width: 400, height: 400 }}>
		<View style={{ position: "absolute", left: 100, top: 100, width: 100, height: 100, transform: css() }}>
			<View style={{ width: 100, height: 100 }} />
		</View>
	</View>));
	const tilted = vh.tree.childrenOf(box(vh))[0];
	const face = vh.tree.childrenOf(tilted)[0];
	setCss("none"); flush(); vh.layout(400.0, 400.0);
	assert vh.hitAt(198.0, 150.0) === face, "flat again, the frame's far side hits";
	setCss("rotate(90deg)"); flush(); vh.layout(400.0, 400.0);
	assert near(at(tilted, 0.0, 0.0), 200.0, 100.0), `a 2D turn after the tilt turns about the centre: ${at(tilted, 0.0, 0.0).x},${at(tilted, 0.0, 0.0).y}`;
}

test "a View's CSS filter becomes void2d's filter chain on its subtree, in order, and a resting brightness carries no step" {
	const [css, setCss] = createSignal("brightness(1.4)");
	const vh = mounted(element(<View style={{ width: 100, height: 100, filter: css() }}><View style={{ width: 50, height: 50 }} /></View>));
	const n = box(vh);
	let chain = n.ref.filterChain().steps;
	assert chain.length === 1 && chain[0].kind === FilterKind.ColorMatrix, `one colour step: ${chain.length}`;
	assert Math.abs(chain[0].matrix.m11 - 1.4) < 1e-6 && Math.abs(chain[0].matrix.m22 - 1.4) < 1e-6 && chain[0].matrix.m44 === 1.0 && chain[0].matrix.m12 === 0.0, "brightness scales R, G, B and keeps alpha";
	setCss("contrast(0.5) blur(2px)"); flush();
	chain = n.ref.filterChain().steps;
	assert chain.length === 2 && chain[0].kind === FilterKind.ColorMatrix && chain[1].kind === FilterKind.Blur, "contrast then blur, in order";
	assert Math.abs(chain[0].color.r - 0.25) < 1e-6 && chain[0].color.a === 0.0, `contrast's offset rides in the add colour: ${chain[0].color.r}`;
	setCss("brightness(1)"); flush();
	assert n.ref.filterChain().steps.length === 0, "a resting brightness is the identity and carries no step";
	setCss("none"); flush();
	assert n.ref.filterChain().steps.length === 0, "none clears the chain";
	let caught = "";
	try { mounted(element(<View style={{ width: 10, height: 10, filter: "url(#f)" }} />)); }
	catch (e) { caught = (e as Error).message; }
	finally { resetErrorHalt(); }
	assert caught.includes("url() is not a filter function"), `a function Neon does not draw is refused by name: "${caught}"`;
}
