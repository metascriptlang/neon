// An <Svg>'s display list (src/components/svg/scene.ms encodeScene) recorded into one void2d picture, op for op as the
// macOS host paints it with CoreGraphics (src/platform/macos/svg.m drawRect:): V's viewBox mapping comes first, X sets
// the matrix after it, O fills then strokes the current path, and a stroke's width and dashes stay in X's space.
import {
	Picture, PictureRecorder, Paint, GradientStop, StrokeStyle, StrokeCap, StrokeJoin, create, setMatrix, moveTo, lineTo,
	quadTo, cubicTo, close, drawPath, pushClip, pushLayer, finish, solid, linear, radial,
} from "../../../../void/src/void2d/pictureData";
import { FillRule } from "../../../../void/src/void2d/fillTessellator";
import { Transform2D } from "../../../../void/src/void2d/types";
import { CornerRadii } from "../../../../void/src/void2d/boxStyle";
import { rgba } from "../../../../void/src/void2d/color";

const MAX_STOPS: int32 = 16;
const IDENTITY: Transform2D = { a: 1.0, b: 0.0, c: 0.0, d: 1.0, tx: 0.0, ty: 0.0 };

// p -> outer(inner(p)), as CGContextConcatCTM(outer) then CGContextConcatCTM(inner) maps a point.
function compose(outer: Transform2D, inner: Transform2D): Transform2D {
	return {
		a: outer.a * inner.a + outer.c * inner.b,
		b: outer.b * inner.a + outer.d * inner.b,
		c: outer.a * inner.c + outer.c * inner.d,
		d: outer.b * inner.c + outer.d * inner.d,
		tx: outer.a * inner.tx + outer.c * inner.ty + outer.tx,
		ty: outer.b * inner.tx + outer.d * inner.ty + outer.ty,
	};
}

// SVG 1.1 §7.8, as svg.m svgViewBox: align 0 none, 1..9 xMinYMin..xMaxYMax; slice 0 meet, 1 slice.
export function viewBoxMatrix(width: float32, height: float32, vx: float32, vy: float32, vw: float32, vh: float32, align: int32, slice: int32): Transform2D {
	const sx: float32 = width / vw;
	const sy: float32 = height / vh;
	if (align === (0 as int32)) { return { a: sx, b: 0.0, c: 0.0, d: sy, tx: -vx * sx, ty: -vy * sy }; }
	const s: float32 = slice !== (0 as int32) ? Math.max(sx, sy) as float32 : Math.min(sx, sy) as float32;
	const ax = ((align - 1) % 3) as float32;
	const ay = (((align - 1) / 3) as int32) as float32;
	return { a: s, b: 0.0, c: 0.0, d: s, tx: -vx * s + (width - vw * s) * ax / 2.0, ty: -vy * s + (height - vh * s) * ay / 2.0 };
}

class Tokens {
	t: string[];
	i: int32 = 0;

	constructor(list: string) { this.t = list === "" ? [] : list.split(" "); }

	more(): boolean { return this.i < (this.t.length as int32); }

	word(): string {
		if (!this.more()) { throw new Error("void host: an <Svg> display list ends inside an op"); }
		const w = this.t[this.i];
		this.i += 1;
		return w;
	}

	num(): float32 { return parseFloat(this.word()) as float32; }

	int(): int32 { return parseInt(this.word()) as int32; }
}

function readPaint(t: Tokens): Paint | null {
	const kind = t.word();
	if (kind === "n") { return null; }
	if (kind === "c") {
		const r = t.num();
		const g = t.num();
		const b = t.num();
		return Paint.solid(rgba(r / 255.0, g / 255.0, b / 255.0, t.num()));
	}
	if (kind !== "l" && kind !== "r") { throw new Error(`void host: an <Svg> paint of kind "${kind}" is not one encodeScene writes`); }
	const space: Transform2D = { a: t.num(), b: t.num(), c: t.num(), d: t.num(), tx: t.num(), ty: t.num() };
	const geometry: float32[] = [];
	for (let k: int32 = 0; k < (kind === "l" ? 4 : 5); k += 1) { geometry.push(t.num()); }
	const count = t.int();
	if (count > MAX_STOPS) { throw new Error(`void host: a gradient has ${count} stops; a Void picture paints at most ${MAX_STOPS}`); }
	const stops: GradientStop[] = [];
	for (let s: int32 = 0; s < count; s += 1) {
		const offset = t.num();
		const r = t.num();
		const g = t.num();
		const b = t.num();
		stops.push({ offset, color: rgba(r / 255.0, g / 255.0, b / 255.0, t.num()) });
	}
	if (kind === "l") { return Paint.linear(space, geometry[0], geometry[1], geometry[2], geometry[3], stops); }
	const focal = focalInside(geometry[0], geometry[1], geometry[2], geometry[3], geometry[4]);
	return Paint.radial(space, geometry[0], geometry[1], geometry[2], focal[0], focal[1], stops);
}

// SVG 1.1 §13.2.3 moves a focal point outside the circle onto it; Void needs it strictly inside, so it goes to
// r * 0.999 along the same line, as resvg's usvg prepare_focal does.
function focalInside(cx: float32, cy: float32, r: float32, fx: float32, fy: float32): float32[] {
	const dx = fx - cx;
	const dy = fy - cy;
	const distance = Math.sqrt(dx * dx + dy * dy) as float32;
	const limit: float32 = r - r * 0.001;
	if (distance <= limit) { return [fx, fy]; }
	const k: float32 = limit / distance;
	return [cx + dx * k, cy + dy * k];
}

export function recordSvg(list: string, width: float32, height: float32): Picture {
	const t = new Tokens(list);
	const r = PictureRecorder.create();
	let view = IDENTITY;
	let m = IDENTITY;
	let fill: Paint | null = null;
	let stroke: Paint | null = null;
	let rule = FillRule.NonZero;
	let style: StrokeStyle = StrokeStyle.solidLine(1.0);
	const place = (): void => {
		const c = compose(view, m);
		r.setMatrix(c.a, c.b, c.c, c.d, c.tx, c.ty);
	};
	place();
	while (t.more()) {
		const op = t.word();
		if (op === "") { continue; }
		if (op === "V") {
			const vx = t.num();
			const vy = t.num();
			const vw = t.num();
			const vh = t.num();
			const align = t.int();
			view = viewBoxMatrix(width, height, vx, vy, vw, vh, align, t.int());
			place();
		} else if (op === "X") {
			m = { a: t.num(), b: t.num(), c: t.num(), d: t.num(), tx: t.num(), ty: t.num() };
			place();
		} else if (op === "M") {
			const x = t.num();
			r.moveTo(x, t.num());
		} else if (op === "L") {
			const x = t.num();
			r.lineTo(x, t.num());
		} else if (op === "C") {
			const x1 = t.num();
			const y1 = t.num();
			const x2 = t.num();
			const y2 = t.num();
			const x = t.num();
			r.cubicTo(x1, y1, x2, y2, x, t.num());
		} else if (op === "Q") {
			const x1 = t.num();
			const y1 = t.num();
			const x = t.num();
			r.quadTo(x1, y1, x, t.num());
		} else if (op === "Z") {
			r.close();
		} else if (op === "F") {
			fill = readPaint(t);
		} else if (op === "S") {
			stroke = readPaint(t);
		} else if (op === "E") {
			rule = t.int() === (1 as int32) ? FillRule.EvenOdd : FillRule.NonZero;
		} else if (op === "W") {
			const w = t.num();
			const cap = t.int();
			const join = t.int();
			style = {
				...style,
				width: w,
				cap: cap === (1 as int32) ? StrokeCap.Round : cap === (2 as int32) ? StrokeCap.Square : StrokeCap.Butt,
				join: join === (1 as int32) ? StrokeJoin.Round : join === (2 as int32) ? StrokeJoin.Bevel : StrokeJoin.Miter,
				miterLimit: t.num(),
			};
		} else if (op === "D") {
			const count = t.int();
			const dashes: float32[] = [];
			for (let k: int32 = 0; k < count; k += 1) { dashes.push(t.num()); }
			style = { ...style, dashes, dashOffset: t.num() };
		} else if (op === "O") {
			r.drawPath(fill, stroke, rule, style);
		} else if (op === "K") {
			r.pushClip();
		} else if (op === "G") {
			r.pushLayer(t.num());
		} else if (op === "T") {
			throw new Error("void host: <Svg> text (the display list's T op) is not drawn on the Void host");
		} else {
			throw new Error(`void host: an <Svg> display list has the op "${op}", which encodeScene does not write`);
		}
	}
	return r.finish();
}

// How far a cubic's handles reach for a quarter of a circle.
const QUARTER: float32 = 0.5523;

// A box's gradients (src/render/gradient.ms gradientPaints), the lowest first, each filling the box with its corners.
export function recordGradients(paints: string, x: float32, y: float32, width: float32, height: float32, corners: CornerRadii): Picture {
	const t = new Tokens(paints);
	const r = PictureRecorder.create();
	r.setMatrix(1.0, 0.0, 0.0, 1.0, x, y);
	const fit = Math.min(1.0, width / Math.max(corners.topLeft + corners.topRight, corners.bottomLeft + corners.bottomRight, 0.001),
		height / Math.max(corners.topLeft + corners.bottomLeft, corners.topRight + corners.bottomRight, 0.001)) as float32;
	const a = corners.topLeft * fit;
	const b = corners.topRight * fit;
	const c = corners.bottomRight * fit;
	const d = corners.bottomLeft * fit;
	const k: float32 = 1.0 - QUARTER;
	while (t.more()) {
		const paint = readPaint(t);
		r.moveTo(a, 0.0);
		r.lineTo(width - b, 0.0);
		if (b > 0.0) { r.cubicTo(width - b * k, 0.0, width, b * k, width, b); }
		r.lineTo(width, height - c);
		if (c > 0.0) { r.cubicTo(width, height - c * k, width - c * k, height, width - c, height); }
		r.lineTo(d, height);
		if (d > 0.0) { r.cubicTo(d * k, height, 0.0, height - d * k, 0.0, height - d); }
		r.lineTo(0.0, a);
		if (a > 0.0) { r.cubicTo(0.0, a * k, a * k, 0.0, a, 0.0); }
		r.close();
		r.drawPath(paint, null, FillRule.NonZero, StrokeStyle.solidLine(1.0));
	}
	return r.finish();
}
