import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { flush } from "../../src/core/runtime";
import { render } from "../../src/render/host";
import { ActivityIndicator } from "../../src/components/activityIndicator";
import { View } from "../../src/components/primitives";
import { setFrameDriver, useManualFrames } from "../../src/animation/frame";
import { VoidHost, VoidNode, createVoidHostWith } from "../../src/platform/void/host";
import { Scene2D, NodeRef, GraphicsMesh, local, order, getChildAt, graphics, dispose } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { Color, rgba } from "../../../void/src/void2d/types";
import { fillRing } from "../../../void/src/void2d/graphics";
import { addFont } from "../../../void/src/void2d/font";
import { setAttr } from "../../src/render/hostAttrs";

function host(): VoidHost {
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font did not load; run from the Neon checkout root beside ../void"); }
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), font.value);
}

function ringOf(vh: VoidHost): NodeRef {
	const indicator = vh.tree.childrenOf(vh.root as VoidNode)[0];
	return indicator.ref.getChildAt(0);
}

// Whether the ring's geometry is Void's own three-quarter ring of that outer radius, 3 thick, in that colour.
function drawsRing(ring: NodeRef, outer: float32, color: Color): boolean {
	const control = ring.scene.graphics().fillRing(0.0, 0.0, outer, outer - 3.0, 0.0, (Math.PI * 1.5) as float32, color);
	const mesh = (n: NodeRef): GraphicsMesh => n.scene.meshes[n.scene.payloads[n.id.index]];
	const actual = mesh(ring).mesh;
	const expected = mesh(control).mesh;
	let same = actual.length === expected.length && actual.length > 0;
	for (let i: int32 = 0; same && i < actual.length; i++) { same = actual[i] === expected[i]; }
	control.dispose();
	return same;
}

test "an ActivityIndicator on the Void host draws RN's grey ring at its size and turns it once every 800 ms" {
	const clock = useManualFrames();
	const vh = host();
	render(element(<View><ActivityIndicator size="large" /></View>), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	const ring = vh.tree.childrenOf(vh.tree.childrenOf(vh.root as VoidNode)[0])[0].ref.getChildAt(0);
	assert drawsRing(ring, 18.0, rgba(0x99 / 255.0, 0x99 / 255.0, 0x99 / 255.0, 1.0)), "a 36-point grey ring";
	assert ring.local().x === 18.0 && ring.local().y === 18.0, `centred, got ${ring.local().x},${ring.local().y}`;
	clock.advance(200.0);
	const quarter = ring.local().rotation;
	assert Math.abs(quarter - Math.PI * 0.5) < 0.2, `a quarter turn after 200 ms, got ${quarter}`;
	clock.advance(200.0);
	assert ring.local().rotation > quarter, "and it keeps turning";
	setFrameDriver(null);
}

test "a stopped ActivityIndicator hides unless hidesWhenStopped is false, and color repaints the ring" {
	const clock = useManualFrames();
	const vh = host();
	const [animating, setAnimating] = createSignal(true);
	const [hides, setHides] = createSignal(true);
	render(element(<ActivityIndicator animating={animating()} hidesWhenStopped={hides()} color="#ff0000" />), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	const ring = ringOf(vh);
	assert drawsRing(ring, 10.0, rgba(1.0, 0.0, 0.0, 1.0)), "a 20-point red ring";
	setAnimating(false);
	flush();
	assert !ring.order().visible, "a stopped indicator hides";
	const still = ring.local().rotation;
	clock.advance(300.0);
	assert ring.local().rotation === still, "and stops turning";
	setHides(false);
	flush();
	assert ring.order().visible, "hidesWhenStopped false keeps it drawn";
	let thrown = "";
	try { setAttr(vh.host, vh.root, "animating", "true"); } catch (e) { thrown = String(e); }
	assert thrown.indexOf("animating belongs on an ActivityIndicator") >= 0, thrown;
	setFrameDriver(null);
}
