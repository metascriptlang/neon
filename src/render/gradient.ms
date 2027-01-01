// CSS background-image gradients (CSS Images 3 §3, hints from CSS Images 4 §3.5), as React Native's processBackgroundImage.js
// reads the string and RCTLinearGradient.mm, RCTRadialGradient.mm and RCTGradientUtils.mm place it in a box. A host paints
// what gradientPaints gives; a value no host here draws is refused by name rather than dropped.
import { Rgba, parseColor } from "../components/svg/color";
import { formatNumber } from "../components/svg/pathData";

struct Length {
	value: float64;
	percent: boolean;
}

// A colour and where it is. Without a colour it is a transition hint.
interface Stop {
	color: Rgba | null;
	at: Length | null;
}

enum Extent {
	ClosestSide,
	ClosestCorner,
	FarthestSide,
	FarthestCorner,
}

interface Place {
	offset: Length;
	fromEnd: boolean;
}

export interface Gradient {
	radial: boolean;
	// Linear: degrees clockwise from up, unless it runs to a corner (-1 or 1 on each axis).
	angle: float64;
	cornerX: int32;
	cornerY: int32;
	circle: boolean;
	extent: Extent;
	radii: Length[];
	centerX: Place;
	centerY: Place;
	stops: Stop[];
}

export struct PlacedStop {
	offset: float64;
	color: Rgba;
}

// A linear gradient's line runs from (x1, y1) to (x2, y2). A radial one has its centre in (x1, y1) and its radii in (x2, y2).
export interface PlacedGradient {
	radial: boolean;
	x1: float64;
	y1: float64;
	x2: float64;
	y2: float64;
	stops: PlacedStop[];
}

const HALF: Length = { value: 50, percent: true };
const EMPTY = 0.001;

function refuse(css: string, why: string): Error {
	return new Error(`backgroundImage "${css}": ${why}`);
}

function splitOutside(text: string, separator: string): string[] {
	const parts: string[] = [];
	let depth = 0;
	let start = 0;
	for (let i = 0; i < text.length; i += 1) {
		const c = text.charAt(i);
		if (c === "(") { depth += 1; }
		else if (c === ")") { depth -= 1; }
		else if (c === separator && depth === 0) {
			parts.push(text.substring(start, i).trim());
			start = i + 1;
		}
	}
	parts.push(text.substring(start).trim());
	return parts;
}

function words(text: string): string[] {
	return splitOutside(text, " ").filter((word: string): boolean => word !== "");
}

function numberIn(text: string): float64 | null {
	let digits = 0;
	let dots = 0;
	for (let i = 0; i < text.length; i += 1) {
		const c = text.charAt(i);
		if (c >= "0" && c <= "9") { digits += 1; }
		else if (c === ".") { dots += 1; }
		else if (i > 0 || (c !== "-" && c !== "+")) { return null; }
	}
	return digits > 0 && dots <= 1 ? parseFloat(text.startsWith("+") ? text.substring(1) : text) : null;
}

function lengthIn(word: string): Length | null {
	const percent = word.endsWith("%");
	const cut = percent ? 1 : word.endsWith("px") ? 2 : 0;
	const value = numberIn(word.substring(0, word.length - cut));
	if (value === null || (cut === 0 && value !== 0)) { return null; }
	return { value: value as float64, percent };
}

function angleIn(word: string): float64 | null {
	const unit = word.endsWith("deg") ? "deg" : word.endsWith("grad") ? "grad" : word.endsWith("rad") ? "rad" : word.endsWith("turn") ? "turn" : "";
	if (unit === "") { return null; }
	const value = numberIn(word.substring(0, word.length - unit.length));
	if (value === null) { return null; }
	const n = value as float64;
	return unit === "deg" ? n : unit === "grad" ? n * 0.9 : unit === "turn" ? n * 360 : n * 180 / Math.PI;
}

function readStops(css: string, parts: string[]): Stop[] {
	const stops: Stop[] = [];
	for (let i = 0; i < parts.length; i += 1) {
		const part = words(parts[i]);
		if (part.length === 0 || part.length > 3) { throw refuse(css, `"${parts[i]}" is not a colour stop`); }
		const hint = part.length === 1 ? lengthIn(part[0]) : null;
		if (hint !== null) {
			if (i === 0 || i === parts.length - 1 || stops[stops.length - 1].color === null) {
				throw refuse(css, `the transition hint "${part[0]}" needs a colour on both sides`);
			}
			stops.push({ color: null, at: hint });
			continue;
		}
		const color = parseColor(part[0]);
		if (!color.ok) { throw refuse(css, `"${part[0]}" is not a colour`); }
		if (part.length === 1) { stops.push({ color: color.value, at: null }); }
		for (let k = 1; k < part.length; k += 1) {
			const at = lengthIn(part[k]);
			if (at === null) { throw refuse(css, `"${part[k]}" is not a stop position in px or %`); }
			stops.push({ color: color.value, at });
		}
	}
	if (parts.length < 2) { throw refuse(css, "a gradient needs two colour stops"); }
	return stops;
}

function plain(radial: boolean): Gradient {
	return {
		radial, angle: 180, cornerX: 0, cornerY: 0, circle: false, extent: Extent.FarthestCorner, radii: [],
		centerX: { offset: HALF, fromEnd: false }, centerY: { offset: HALF, fromEnd: false }, stops: [],
	};
}

function readLinear(css: string, parts: string[]): Gradient {
	const g = plain(false);
	const first = words(parts[0]);
	const angle = first.length === 1 ? angleIn(first[0]) : null;
	if (angle !== null) { g.angle = angle as float64; }
	else if (first.length > 0 && first[0] === "to") {
		for (let i = 1; i < first.length; i += 1) {
			const side = first[i];
			if ((side === "left" || side === "right") && g.cornerX === 0) { g.cornerX = side === "right" ? 1 : -1; }
			else if ((side === "top" || side === "bottom") && g.cornerY === 0) { g.cornerY = side === "bottom" ? 1 : -1; }
			else { throw refuse(css, `"${parts[0]}" is not a direction`); }
		}
		if (first.length === 1) { throw refuse(css, `"${parts[0]}" is not a direction`); }
		if (g.cornerX === 0 || g.cornerY === 0) {
			g.angle = g.cornerX === 1 ? 90 : g.cornerX === -1 ? 270 : g.cornerY === 1 ? 180 : 0;
			g.cornerX = 0;
			g.cornerY = 0;
		}
	} else {
		g.stops = readStops(css, parts);
		return g;
	}
	g.stops = readStops(css, parts.slice(1));
	return g;
}

function isAcross(word: string): boolean { return word === "left" || word === "right"; }
function isDown(word: string): boolean { return word === "top" || word === "bottom"; }

function placeIn(word: string): Place | null {
	if (word === "center") { return { offset: HALF, fromEnd: false }; }
	if (isAcross(word) || isDown(word)) { return { offset: { value: 0, percent: true }, fromEnd: word === "right" || word === "bottom" }; }
	const offset = lengthIn(word);
	return offset === null ? null : { offset, fromEnd: false };
}

function readPosition(css: string, g: Gradient, at: string[]): void {
	const wrong = refuse(css, `"at ${at.join(" ")}" is not a position`);
	if (at.length === 1 || at.length === 2) {
		const swapped = isDown(at[0]) || (at.length === 2 && isAcross(at[1]));
		const across = swapped ? (at.length === 2 ? at[1] : "center") : at[0];
		const down = swapped ? at[0] : at.length === 2 ? at[1] : "center";
		const x = placeIn(across);
		const y = placeIn(down);
		if (x === null || y === null || isDown(across) || isAcross(down) || (swapped && at.length === 2 && lengthIn(at[0]) !== null)) { throw wrong; }
		g.centerX = x as Place;
		g.centerY = y as Place;
		return;
	}
	if (at.length !== 4 || isAcross(at[0]) === isAcross(at[2]) || isDown(at[0]) === isDown(at[2])) { throw wrong; }
	for (const k of [0, 2]) {
		const offset = lengthIn(at[k + 1]);
		if (offset === null) { throw wrong; }
		const place: Place = { offset: offset as Length, fromEnd: at[k] === "right" || at[k] === "bottom" };
		if (isAcross(at[k])) { g.centerX = place; } else { g.centerY = place; }
	}
}

function extentIn(word: string): Extent | null {
	if (word === "closest-side") { return Extent.ClosestSide; }
	if (word === "closest-corner") { return Extent.ClosestCorner; }
	if (word === "farthest-side") { return Extent.FarthestSide; }
	return word === "farthest-corner" ? Extent.FarthestCorner : null;
}

function readRadial(css: string, parts: string[]): Gradient {
	const g = plain(true);
	const first = words(parts[0]);
	let at = 0;
	let shape = "";
	let sized = false;
	while (at < first.length) {
		const word = first[at];
		const extent = extentIn(word);
		const radius = lengthIn(word);
		if ((word === "circle" || word === "ellipse") && shape === "") { shape = word; }
		else if (extent !== null && !sized) {
			g.extent = extent as Extent;
			sized = true;
		} else if (radius !== null && (!sized || g.radii.length === 1)) {
			if ((radius as Length).value < 0) { throw refuse(css, `the size "${word}" is negative`); }
			g.radii.push(radius as Length);
			sized = true;
		} else { break; }
		at += 1;
	}
	if (at < first.length && first[at] === "at") {
		readPosition(css, g, first.slice(at + 1));
		at = first.length;
	}
	if (at === 0) {
		g.stops = readStops(css, parts);
		return g;
	}
	if (at < first.length) { throw refuse(css, `"${first[at]}" does not belong in "${parts[0]}"`); }
	g.circle = shape === "circle" || (shape === "" && g.radii.length === 1);
	if (g.circle ? g.radii.length === 2 || (g.radii.length === 1 && g.radii[0].percent) : g.radii.length === 1) {
		throw refuse(css, g.circle ? "a circle takes one size in px" : "an ellipse takes two sizes");
	}
	g.stops = readStops(css, parts.slice(1));
	return g;
}

// The gradients of the list, the topmost first; "none" or null has none.
export function cssGradients(css: string | null): Gradient[] {
	if (css === null) { return []; }
	const whole = css as string;
	const text = whole.toLowerCase().split("\n").join(" ").split("\t").join(" ").trim();
	if (text === "" || text === "none") { return []; }
	return splitOutside(text, ",").map((layer: string): Gradient => {
		const open = layer.indexOf("(");
		const name = open < 0 ? layer : layer.substring(0, open).trim();
		if (!layer.endsWith(")") || (name !== "linear-gradient" && name !== "radial-gradient")) {
			throw refuse(whole, `"${name}" is not drawn here; linear-gradient() and radial-gradient() are`);
		}
		const parts = splitOutside(layer.substring(open + 1, layer.length - 1), ",");
		return name === "linear-gradient" ? readLinear(whole, parts) : readRadial(whole, parts);
	});
}

function resolve(length: Length, whole: float64): float64 {
	return length.percent ? length.value * whole / 100 : length.value;
}

function placeOn(place: Place, whole: float64): float64 {
	const offset = resolve(place.offset, whole);
	return place.fromEnd ? whole - offset : offset;
}

function radiiOf(g: Gradient, x: float64, y: float64, w: float64, h: float64): float64[] {
	if (g.radii.length === 1) { return [g.radii[0].value, g.radii[0].value]; }
	if (g.radii.length === 2) { return [resolve(g.radii[0], w), resolve(g.radii[1], h)]; }
	const closest = g.extent === Extent.ClosestSide || g.extent === Extent.ClosestCorner;
	const left = Math.abs(x);
	const right = Math.abs(w - x);
	const top = Math.abs(y);
	const bottom = Math.abs(h - y);
	const across = closest ? Math.min(left, right) : Math.max(left, right);
	const down = closest ? Math.min(top, bottom) : Math.max(top, bottom);
	if (g.extent === Extent.ClosestSide || g.extent === Extent.FarthestSide) {
		const round = closest ? Math.min(across, down) : Math.max(across, down);
		return g.circle ? [round, round] : [across, down];
	}
	const corner = Math.sqrt(across * across + down * down);
	return g.circle ? [corner, corner] : [across * Math.SQRT2, down * Math.SQRT2];
}

function mix(a: Rgba, b: Rgba, t: float64): Rgba {
	const alpha = a.a + (b.a - a.a) * t;
	const channel = (from: int32, to: int32): int32 =>
		alpha <= 0 ? to : Math.round((from * a.a * (1 - t) + to * b.a * t) / alpha) as int32;
	return { r: channel(a.r, b.r), g: channel(a.g, b.g), b: channel(a.b, b.b), a: alpha };
}

// CSS Images 4 §3.5.3: the unplaced spread evenly and none before the one ahead of it.
function placeStops(stops: Stop[], line: float64): float64[] {
	const at: float64[] = [];
	const known: boolean[] = [];
	let furthest = -Infinity;
	const last = stops.length - 1;
	for (let i = 0; i <= last; i += 1) {
		const given = stops[i].at;
		known.push(given !== null || i === 0 || i === last);
		let here = i === last ? 1.0 : 0.0;
		if (given !== null) {
			const l = given as Length;
			here = l.percent ? l.value / 100 : l.value / Math.max(line, EMPTY);
		}
		if (known[i]) { furthest = Math.max(furthest, here); }
		at.push(furthest);
	}
	let from = 0;
	for (let i = 1; i <= last; i += 1) {
		if (!known[i]) { continue; }
		for (let k = from + 1; k < i; k += 1) { at[k] = at[from] + (at[i] - at[from]) * (k - from) / (i - from); }
		from = i;
	}
	return at;
}

// Blink's nine stops for a hint (css_gradient_value.cc ReplaceColorHintsWithColorStops), as React Native has them.
function hinted(a: PlacedStop, hint: float64, b: PlacedStop): PlacedStop[] {
	const left = hint - a.offset;
	const right = b.offset - hint;
	if (Math.abs(left - right) < 1e-9) { return []; }
	if (left <= 0) { return [{ offset: hint, color: b.color }]; }
	if (right <= 0) { return [{ offset: hint, color: a.color }]; }
	const at: float64[] = [];
	if (left > right) {
		for (let y = 0; y < 7; y += 1) { at.push(a.offset + left * (7 + y) / 13); }
		for (let y = 1; y < 3; y += 1) { at.push(hint + right * y / 3); }
	} else {
		for (let y = 1; y < 3; y += 1) { at.push(a.offset + left * y / 3); }
		for (let y = 0; y < 7; y += 1) { at.push(hint + right * y / 13); }
	}
	const whole = left + right;
	const power = Math.log(0.5) / Math.log(left / whole);
	return at.map((offset: float64): PlacedStop => ({ offset, color: mix(a.color, b.color, Math.pow((offset - a.offset) / whole, power)) }));
}

function colorStops(stops: Stop[], line: float64): PlacedStop[] {
	const at = placeStops(stops, line);
	const out: PlacedStop[] = [];
	for (let i = 0; i < stops.length; i += 1) {
		const color = stops[i].color;
		if (color !== null) {
			out.push({ offset: at[i], color: color as Rgba });
			continue;
		}
		const next: PlacedStop = { offset: at[i + 1], color: stops[i + 1].color as Rgba };
		for (const stop of hinted(out[out.length - 1], at[i], next)) { out.push(stop); }
	}
	return out;
}

// CSS mixes premultiplied colours and most painters do not. A clear stop then takes each neighbour's colour, which mixes alike in both.
function clearedStops(stops: PlacedStop[]): PlacedStop[] {
	const out: PlacedStop[] = [];
	for (let i = 0; i < stops.length; i += 1) {
		const stop = stops[i];
		if (stop.color.a > 0) {
			out.push(stop);
			continue;
		}
		const before = i > 0 ? stops[i - 1].color : stop.color;
		const after = i < stops.length - 1 ? stops[i + 1].color : stop.color;
		const same = before.r === after.r && before.g === after.g && before.b === after.b;
		if (i > 0) { out.push({ offset: stop.offset, color: { ...before, a: 0 } }); }
		if (i === 0 || (i < stops.length - 1 && !same)) { out.push({ offset: stop.offset, color: { ...after, a: 0 } }); }
	}
	return out;
}

function colorAt(stops: PlacedStop[], offset: float64): Rgba {
	for (let i = 1; i < stops.length; i += 1) {
		const a = stops[i - 1];
		const b = stops[i];
		if (offset < b.offset) { return offset <= a.offset ? a.color : mix(a.color, b.color, (offset - a.offset) / (b.offset - a.offset)); }
	}
	return stops[stops.length - 1].color;
}

// A painter takes offsets from 0 to 1, so the line is cut to run from its first stop to its last. Painters disagree about
// two stops in one place at an end of the line, so there the line runs on.
function fitted(g: PlacedGradient): PlacedGradient {
	const stops = g.stops;
	const head = stops[0];
	const tail = stops[stops.length - 1];
	const first = g.radial ? 0 : stops[1].offset - head.offset < EMPTY ? head.offset - 1 : head.offset;
	const last = tail.offset - Math.max(stops[stops.length - 2].offset, first) < EMPTY ? Math.max(tail.offset, first) + 1 : tail.offset;
	const inside: PlacedStop[] = [];
	if (head.offset !== first) { inside.push({ offset: 0, color: colorAt(stops, first) }); }
	for (const stop of stops) {
		if (stop.offset >= first) { inside.push({ offset: (stop.offset - first) / (last - first), color: stop.color }); }
	}
	if (tail.offset !== last) { inside.push({ offset: 1, color: tail.color }); }
	if (g.radial) { return { ...g, x2: Math.max(g.x2 * last, EMPTY), y2: Math.max(g.y2 * last, EMPTY), stops: inside }; }
	const dx = g.x2 - g.x1;
	const dy = g.y2 - g.y1;
	return { radial: false, x1: g.x1 + dx * first, y1: g.y1 + dy * first, x2: g.x1 + dx * last, y2: g.y1 + dy * last, stops: inside };
}

export function placeGradient(g: Gradient, w: float64, h: float64): PlacedGradient {
	if (g.radial) {
		const x = placeOn(g.centerX, w);
		const y = placeOn(g.centerY, h);
		const r = radiiOf(g, x, y, w, h);
		// A px stop lies on the ray to the right, as CSS Images 3 §3.2.3 has it.
		const stops = clearedStops(colorStops(g.stops, r[0]));
		return fitted({ radial: true, x1: x, y1: y, x2: Math.max(r[0], EMPTY), y2: Math.max(r[1], EMPTY), stops });
	}
	const turn = g.angle * Math.PI / 180;
	// To a corner, the middle colour runs through the two corners beside it.
	const corner = g.cornerX !== 0;
	const across = corner ? g.cornerX * h : Math.sin(turn);
	const down = corner ? g.cornerY * w : -Math.cos(turn);
	const size = Math.sqrt(across * across + down * down);
	const ux = across / size;
	const uy = down / size;
	const line = Math.abs(w * ux) + Math.abs(h * uy);
	const dx = ux * line / 2;
	const dy = uy * line / 2;
	return fitted({ radial: false, x1: w / 2 - dx, y1: h / 2 - dy, x2: w / 2 + dx, y2: h / 2 + dy, stops: clearedStops(colorStops(g.stops, line)) });
}

// The gradients in a box, the lowest first, each as the paint of an Svg's display list (src/components/svg/scene.ms).
export function gradientPaints(list: Gradient[], w: float64, h: float64): string {
	if (w <= 0 || h <= 0) { return ""; }
	const out: string[] = [];
	for (let i = list.length - 1; i >= 0; i -= 1) {
		const g = placeGradient(list[i], w, h);
		const placed = g.radial ? [g.x2, 0, 0, g.y2, g.x1, g.y1, 0, 0, 1, 0, 0] : [1, 0, 0, 1, 0, 0, g.x1, g.y1, g.x2, g.y2];
		out.push(g.radial ? "r" : "l");
		for (const n of placed) { out.push(formatNumber(n)); }
		out.push(g.stops.length.toString());
		for (const s of g.stops) { out.push(`${formatNumber(s.offset)} ${s.color.r} ${s.color.g} ${s.color.b} ${formatNumber(s.color.a)}`); }
	}
	return out.join(" ");
}
