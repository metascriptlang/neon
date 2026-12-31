import { createVoidHostWith, VoidHost, VoidNode } from "../../src/platform/void/host";
import { Scene2D } from "../../../void/src/void2d/node";
import { addFont } from "../../../void/src/void2d/font";
import { rgba } from "../../../void/src/void2d/types";
import { create, close } from "../../../void/src/void2d/scene";
import { Style } from "../../src/render/style";
import { GridTemplate } from "../../../yoga/src/style";
import { setStyle } from "../../src/render/hostStyle";

function host(): VoidHost {
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("test font unreadable"); }
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), font.value);
}

const FILL_120: GridTemplate = {
	tracks: [{ size: { kind: "points", value: 120.0 }, max: { kind: "fr", value: 1.0 } }],
	repeat: "auto-fill", repeatStart: null, repeatCount: null,
};

function gridOf(vh: VoidHost, count: int32, style: Style): VoidNode[] {
	const grid = vh.host.createElement("view") as VoidNode;
	setStyle(vh.host, grid, style);
	vh.host.append(vh.root, grid);
	const cells: VoidNode[] = [];
	for (let i = 0; i < count; i += 1) {
		const cell = vh.host.createElement("view") as VoidNode;
		setStyle(vh.host, cell, { height: 50 });
		vh.host.append(grid, cell);
		cells.push(cell);
	}
	return cells;
}

test "display grid with repeat(auto-fill, minmax(120, 1fr)) lays 7 children as 4 columns of 125 and re-flows on resize" {
	const vh = host();
	try {
		const cells = gridOf(vh, 7, { display: "grid", gridTemplateColumns: FILL_120 });
		vh.layout(500.0, 400.0);
		for (let i = 0; i < 7; i += 1) {
			assert cells[i].ref.content().w === 125.0, `cell ${i} width ${cells[i].ref.content().w}`;
			assert cells[i].ref.local().x === ((i % 4) * 125) as float32, `cell ${i} x ${cells[i].ref.local().x}`;
			assert cells[i].ref.local().y === ((i / 4) as int32 * 50) as float32, `cell ${i} y ${cells[i].ref.local().y}`;
		}
		vh.layout(260.0, 400.0);
		for (let i = 0; i < 7; i += 1) {
			assert cells[i].ref.content().w === 130.0, `260: cell ${i} width ${cells[i].ref.content().w}`;
			assert cells[i].ref.local().x === ((i % 2) * 130) as float32, `260: cell ${i} x ${cells[i].ref.local().x}`;
		}
	} finally { vh.scene.close(); }
}

test "boxSizing content-box adds padding to a sized child" {
	const vh = host();
	try {
		const box = vh.host.createElement("view") as VoidNode;
		setStyle(vh.host, box, { width: 50, height: 50, padding: 10, boxSizing: "content-box" });
		vh.host.append(vh.root, box);
		vh.layout(300.0, 300.0);
		assert box.ref.content().w === 70.0 && box.ref.content().h === 70.0, `${box.ref.content().w}x${box.ref.content().h}`;
	} finally { vh.scene.close(); }
}

test "width fit-content shrinks to the child inside a flex-start column" {
	const vh = host();
	try {
		const outer = vh.host.createElement("view") as VoidNode;
		setStyle(vh.host, outer, { alignItems: "flex-start" });
		const fit = vh.host.createElement("view") as VoidNode;
		setStyle(vh.host, fit, { width: "fit-content" });
		const inner = vh.host.createElement("view") as VoidNode;
		setStyle(vh.host, inner, { width: 80, height: 20 });
		vh.host.append(vh.root, outer);
		vh.host.append(outer, fit);
		vh.host.append(fit, inner);
		vh.layout(300.0, 300.0);
		assert fit.ref.content().w === 80.0, `${fit.ref.content().w}`;
	} finally { vh.scene.close(); }
}

test "a grid line number and span place an item" {
	const vh = host();
	try {
		const three: GridTemplate = {
			tracks: [{ size: { kind: "fr", value: 1.0 }, max: null }, { size: { kind: "fr", value: 1.0 }, max: null }, { size: { kind: "fr", value: 1.0 }, max: null }],
			repeat: null, repeatStart: null, repeatCount: null,
		};
		const cells = gridOf(vh, 2, { display: "grid", gridTemplateColumns: three });
		setStyle(vh.host, cells[0], { height: 50, gridColumnStart: "span 2" });
		setStyle(vh.host, cells[1], { height: 50, gridColumnStart: 3 });
		vh.layout(300.0, 300.0);
		assert cells[0].ref.content().w === 200.0, `${cells[0].ref.content().w}`;
		assert cells[1].ref.local().x === 200.0 && cells[1].ref.content().w === 100.0;
	} finally { vh.scene.close(); }
}
