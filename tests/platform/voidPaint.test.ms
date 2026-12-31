import { Style } from "../../src/render/style";
import { createVoidHost, VoidHost, VoidNode, parseColor } from "../../src/platform/void/host";
import { DrawKind, kind, paint, order } from "../../../void/src/void2d/node";
import { Color } from "../../../void/src/void2d/types";
import { BoxStyle, boxStyles } from "../../../void/src/void2d/boxStyle";
import { setStyle } from "../../src/render/hostStyle";

function boxOf(vh: VoidHost, n: VoidNode): BoxStyle {
	return boxStyles[vh.scene.payloads[n.ref.id.index]];
}

function near(a: float32, b: number): boolean {
	return Math.abs((a as number) - b) < 0.002;
}

test "a View's border, corner radius and box shadow paint on the Void host" {
	const vh = createVoidHost();
	const n = vh.host.createElement("div") as VoidNode;
	setStyle(vh.host, n, {
		backgroundColor: "#ffffff", borderRadius: 8, borderWidth: 2, borderColor: "#ff0000",
		boxShadow: "0 4px 6px rgba(0, 0, 0, 0.3), inset 1px 1px 0 #00ff0080",
	} as Style);
	assert n.ref.kind() === DrawKind.Rect, "a boxed view draws as a rect";
	assert n.ref.paint().color.g > 0.99, "its background stays the fill";
	const box = boxOf(vh, n);
	assert near(box.radii.topLeft, 8) && near(box.radii.bottomRight, 8), "radius " + box.radii.topLeft.toString();
	assert near(box.borders.left, 2) && near(box.borders.bottom, 2), "border width " + box.borders.left.toString();
	assert near(box.borderColor.r, 1) && near(box.borderColor.g, 0), "border colour";
	assert box.shadows.length === 2, "two shadows";
	const drop = box.shadows[0];
	assert !drop.inset && near(drop.offsetX, 0) && near(drop.offsetY, 4) && near(drop.blur, 3) && near(drop.color.a, 0.3),
		`drop shadow ${drop.offsetY} ${drop.blur} ${drop.color.a}`;
	const inner = box.shadows[1];
	assert inner.inset && near(inner.offsetX, 1) && near(inner.color.g, 1) && near(inner.color.a, 128.0 / 255.0), "inset shadow";
}

test "each corner takes its own radius, then its logical side's, then borderRadius" {
	const vh = createVoidHost();
	const n = vh.host.createElement("div") as VoidNode;
	const corners = (s: Style): string => {
		setStyle(vh.host, n, s);
		const r = boxOf(vh, n).radii;
		return `${r.topLeft} ${r.topRight} ${r.bottomRight} ${r.bottomLeft}`;
	};
	const bottom = corners({ backgroundColor: "#ffffff", borderBottomLeftRadius: 12, borderBottomRightRadius: 6 } as Style);
	assert bottom === "0 0 6 12", bottom;
	const mixed = corners({ borderRadius: 8, borderTopLeftRadius: 0, borderTopStartRadius: 4, borderTopEndRadius: 3, borderBottomStartRadius: 2 } as Style);
	assert mixed === "0 3 8 2", mixed;
}

test "a border on a view with no background draws over a clear fill, and dropping it unboxes the view" {
	const vh = createVoidHost();
	const n = vh.host.createElement("div") as VoidNode;
	setStyle(vh.host, n, { borderWidth: 1 } as Style);
	assert n.ref.kind() === DrawKind.Rect && n.ref.paint().color.a === 0.0, "clear fill under the border";
	const box = boxOf(vh, n);
	assert near(box.borders.top, 1) && near(box.borderColor.a, 1) && near(box.borderColor.r, 0), "RN's default border colour is black";
	setStyle(vh.host, n, { backgroundColor: "#000000" } as Style);
	const after = boxOf(vh, n);
	assert near(after.borders.top, 0) && near(after.radii.topLeft, 0) && after.shadows.length === 0, "no border left";
}

test "display none hides a view and everything under it from drawing, and flex shows it again" {
	const vh = createVoidHost();
	const n = vh.host.createElement("div") as VoidNode;
	setStyle(vh.host, n, { display: "none", backgroundColor: "#ff00ff" } as Style);
	assert !n.ref.order().visible, "a display none view is not drawn, so its Text children are not either";
	setStyle(vh.host, n, { display: "flex" } as Style);
	assert n.ref.order().visible, "display flex draws it again";
	setStyle(vh.host, n, { display: "none" } as Style);
	setStyle(vh.host, n, {} as Style);
	assert n.ref.order().visible, "dropping display draws it again";
}

test "a colour or shadow the Void host cannot read is refused by name" {
	const vh = createVoidHost();
	let message = "";
	try { setStyle(vh.host, vh.host.createElement("div"), { borderWidth: 1, borderColor: "tomatoes" } as Style); } catch (e) { message = e.message; }
	assert message.indexOf(`borderColor "tomatoes" is not a CSS colour`) >= 0, "borderColor: " + message;
	message = "";
	try { setStyle(vh.host, vh.host.createElement("div"), { boxShadow: "2px #000" } as Style); } catch (e) { message = e.message; }
	assert message.indexOf("needs two to four lengths") >= 0, "boxShadow: " + message;
}

test "boxShadow none is no shadow" {
	const vh = createVoidHost();
	const n = vh.host.createElement("div") as VoidNode;
	setStyle(vh.host, n, { borderRadius: 4, boxShadow: "none" } as Style);
	assert boxOf(vh, n).shadows.length === 0;
}

test "parseColor reads the eight-digit hex, rgb() and named forms" {
	const a = parseColor("#11223380") as Color;
	assert near(a.r, 17.0 / 255.0) && near(a.a, 128.0 / 255.0), "#rrggbbaa";
	const b = parseColor("rgba(255, 0, 0, 0.5)") as Color;
	assert near(b.r, 1) && near(b.a, 0.5), "rgba()";
	const c = parseColor("rgb(0, 255, 0)") as Color;
	assert near(c.g, 1) && near(c.a, 1), "rgb()";
	const d = parseColor("tomato") as Color;
	assert near(d.r, 1) && near(d.g, 99.0 / 255.0), "a CSS name";
	assert parseColor("tomatoes") === null, "no colour by that name";
}

test "a paint-only style write keeps the node's flex style, so yoga stays clean, and a layout write replaces it" {
	const vh = createVoidHost();
	const n = vh.host.createElement("div") as VoidNode;
	vh.host.append(vh.root, n);
	setStyle(vh.host, n, { width: 100, height: 40, opacity: 1, backgroundColor: "#ff0000" } as Style);
	vh.layout(300.0, 100.0);
	const laid = n.flex;
	setStyle(vh.host, n, { width: 100, height: 40, opacity: 0.25, backgroundColor: "#00ff00" } as Style);
	assert n.flex === laid, "paint fields keep the flex style";
	assert near(n.ref.paint().color.g, 1), "the background repaints";
	setStyle(vh.host, n, { width: 60, height: 40, opacity: 0.25, backgroundColor: "#00ff00" } as Style);
	assert n.flex !== laid, "a layout field replaces the flex style";
	vh.layout(300.0, 100.0);
	assert n.ref.content().w === 60.0, "and lays out: " + n.ref.content().w.toString();
}
