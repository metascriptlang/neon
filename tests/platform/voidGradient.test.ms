import { element } from "../../src/macros/ui/element";
import { render, HostNode } from "../../src/render/host";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { createVoidHost, VoidNode } from "../../src/platform/void/host";
import { Picture, PaintKind } from "../../../void/src/void2d/pictureData";
import { NodeRef } from "../../../void/src/void2d/node";
import { View } from "../../src/components/primitives";

function pictureOf(n: VoidNode): Picture | null {
	const held = n.gradientPicture;
	if (held === null) { return null; }
	const ref = held as NodeRef;
	return ref.scene.meshes[ref.scene.payloads[ref.liveRow("test")]].picture;
}

test "a gradient on the Void host is a picture under the children, inside the border, recorded again as the box changes" {
	const vh = createVoidHost();
	const [css, setCss] = createSignal<string | null>("linear-gradient(to right, red, blue), radial-gradient(white, black)");
	const [width, setWidth] = createSignal<number>(100);
	render(element(
		<View style={{ width: width(), height: 40, borderWidth: 2, borderRadius: 8, backgroundColor: "#00ff00", backgroundImage: css() }}>
			<View style={{ width: 10, height: 10, zIndex: -1 }} />
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 200.0);
	const box = vh.tree.childrenOf(vh.root as VoidNode)[0];
	const first = pictureOf(box) as Picture;
	assert first.draws.length === 2 && first.draws[0].paint.kind === PaintKind.Radial && first.draws[1].paint.kind === PaintKind.Linear, "the first gradient is drawn last";
	assert first.draws[1].paint.geometry[2] === 96.0, `inside the border: ${first.draws[1].paint.geometry[2]}`;
	assert box.ref.getChildIndex(box.gradientPicture as NodeRef) === 0, "under a child of a negative zIndex";
	setWidth(60);
	flush();
	vh.layout(200.0, 200.0);
	assert (pictureOf(box) as Picture).draws[1].paint.geometry[2] === 56.0, "the narrower box";
	setCss("linear-gradient(red, blue)");
	flush();
	assert (pictureOf(box) as Picture).draws.length === 1, "only the gradient changed";
	setCss(null);
	flush();
	assert box.gradientPicture === null, "cleared";
}

test "more stops than a Void picture paints are refused" {
	const vh = createVoidHost();
	let message = "";
	const many = `linear-gradient(${"red, blue, ".repeat(8)}red)`;
	try {
		render(element(<View style={{ width: 10, height: 10, backgroundImage: many }} />), vh.host, vh.root);
		vh.layout(20.0, 20.0);
	} catch (e) { message = (e as Error).message; }
	assert message.indexOf("17 stops") >= 0, message;
}
