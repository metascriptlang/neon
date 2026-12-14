// CSS Filter Effects 1 (§13 Filter Functions) read into steps a host can draw: the colour functions as one 3x4 matrix
// over straight RGB (alpha untouched), blur and drop-shadow as their own steps, in the order written. Adjacent colour
// functions multiply into one matrix, so `brightness(1.4) saturate(0.8)` is one step.

export enum FilterStepKind {
	Color,
	Blur,
	DropShadow,
}

export interface FilterStep {
	kind: FilterStepKind;
	// Color: rows R, G, B, each (r, g, b, offset), as Heaps' ColorMatrix reads its fourth column as the offset.
	matrix: float64[];
	// Blur and DropShadow: the radius in points; DropShadow also its offset and colour.
	radius: float64;
	dx: float64;
	dy: float64;
	color: string;
}

const IDENTITY: float64[] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0];

function refuse(css: string, why: string): Error {
	return new Error(`filter "${css}": ${why}`);
}

// a then b: the matrix that applies a first.
function multiply(b: float64[], a: float64[]): float64[] {
	const out: float64[] = [];
	for (let row = 0; row < 3; row += 1) {
		for (let col = 0; col < 4; col += 1) {
			let sum: float64 = col === 3 ? b[row * 4 + 3] : 0;
			for (let k = 0; k < 3; k += 1) { sum += b[row * 4 + k] * a[k * 4 + col]; }
			out.push(sum);
		}
	}
	return out;
}

function amount(css: string, arg: string, fallback: float64): float64 {
	const text = arg.trim();
	if (text === "") { return fallback; }
	const percent = text.endsWith("%");
	const n = parseFloat(percent ? text.substring(0, text.length - 1) : text);
	if (!(n === n) || n < 0) { throw refuse(css, `"${text}" is not a number or percentage at or above 0`); }
	return percent ? n / 100 : n;
}

function degrees(css: string, arg: string): float64 {
	const text = arg.trim();
	if (text === "" || text === "0") { return 0; }
	const unit = text.endsWith("deg") ? "deg" : text.endsWith("turn") ? "turn" : text.endsWith("rad") ? "rad" : "";
	if (unit === "") { throw refuse(css, `hue-rotate takes an angle with deg, turn or rad, not "${text}"`); }
	const n = parseFloat(text.substring(0, text.length - unit.length));
	if (!(n === n)) { throw refuse(css, `"${text}" is not an angle`); }
	return unit === "deg" ? n : unit === "turn" ? n * 360 : n * 180 / Math.PI;
}

function linear(slope: float64, intercept: float64): float64[] {
	return [slope, 0, 0, intercept, 0, slope, 0, intercept, 0, 0, slope, intercept];
}

function rows(m: float64[]): float64[] {
	return [m[0], m[1], m[2], 0, m[3], m[4], m[5], 0, m[6], m[7], m[8], 0];
}

function colorMatrixOf(css: string, name: string, arg: string): float64[] | null {
	if (name === "brightness") { return linear(amount(css, arg, 1), 0); }
	if (name === "contrast") { const c = amount(css, arg, 1); return linear(c, 0.5 - 0.5 * c); }
	if (name === "invert") { const a = Math.min(amount(css, arg, 1), 1); return linear(1 - 2 * a, a); }
	if (name === "saturate") {
		const s = amount(css, arg, 1);
		return rows([
			0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s,
			0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s,
			0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s,
		]);
	}
	if (name === "grayscale") {
		const g = 1 - Math.min(amount(css, arg, 1), 1);
		return rows([
			0.2126 + 0.7874 * g, 0.7152 - 0.7152 * g, 0.0722 - 0.0722 * g,
			0.2126 - 0.2126 * g, 0.7152 + 0.2848 * g, 0.0722 - 0.0722 * g,
			0.2126 - 0.2126 * g, 0.7152 - 0.7152 * g, 0.0722 + 0.9278 * g,
		]);
	}
	if (name === "sepia") {
		const s = 1 - Math.min(amount(css, arg, 1), 1);
		return rows([
			0.393 + 0.607 * s, 0.769 - 0.769 * s, 0.189 - 0.189 * s,
			0.349 - 0.349 * s, 0.686 + 0.314 * s, 0.168 - 0.168 * s,
			0.272 - 0.272 * s, 0.534 - 0.534 * s, 0.131 + 0.869 * s,
		]);
	}
	if (name === "hue-rotate") {
		const a = degrees(css, arg) * Math.PI / 180;
		const c = Math.cos(a);
		const s = Math.sin(a);
		return rows([
			0.213 + c * 0.787 - s * 0.213, 0.715 - c * 0.715 - s * 0.715, 0.072 - c * 0.072 + s * 0.928,
			0.213 - c * 0.213 + s * 0.143, 0.715 + c * 0.285 + s * 0.140, 0.072 - c * 0.072 - s * 0.283,
			0.213 - c * 0.213 - s * 0.787, 0.715 - c * 0.715 + s * 0.715, 0.072 + c * 0.928 + s * 0.072,
		]);
	}
	return null;
}

function length(css: string, text: string): float64 {
	const t = text.trim();
	const n = parseFloat(t.endsWith("px") ? t.substring(0, t.length - 2) : t);
	if (!(n === n)) { throw refuse(css, `"${t}" is not a length`); }
	return n;
}

function step(kind: FilterStepKind): FilterStep {
	return { kind, matrix: IDENTITY, radius: 0, dx: 0, dy: 0, color: "" };
}

// The steps of a filter list in the order written; "none" or null is no step. A function no host here draws is refused
// by name rather than dropped.
export function cssFilterSteps(css: string | null): FilterStep[] {
	const steps: FilterStep[] = [];
	if (css === null) { return steps; }
	const text = (css as string).trim();
	if (text === "" || text === "none") { return steps; }
	let at = 0;
	while (at < text.length) {
		while (at < text.length && text.charAt(at) === " ") { at += 1; }
		if (at >= text.length) { break; }
		const open = text.indexOf("(", at);
		if (open < 0) { throw refuse(text, `"${text.substring(at)}" is not a function`); }
		let depth = 0;
		let close = -1;
		for (let i = open; i < text.length; i += 1) {
			if (text.charAt(i) === "(") { depth += 1; }
			if (text.charAt(i) === ")") { depth -= 1; if (depth === 0) { close = i; break; } }
		}
		if (close < 0) { throw refuse(text, "a function is not closed"); }
		const name = text.substring(at, open).trim();
		const arg = text.substring(open + 1, close);
		at = close + 1;
		const m = colorMatrixOf(text, name, arg);
		if (m !== null) {
			const last = steps.length > 0 ? steps[steps.length - 1] : null;
			if (last !== null && last.kind === FilterStepKind.Color) {
				last.matrix = multiply(m as float64[], last.matrix);
			} else {
				const s = step(FilterStepKind.Color);
				s.matrix = m as float64[];
				steps.push(s);
			}
			continue;
		}
		if (name === "blur") {
			const s = step(FilterStepKind.Blur);
			s.radius = arg.trim() === "" ? 0 : length(text, arg);
			steps.push(s);
			continue;
		}
		if (name === "drop-shadow") {
			const parts = arg.trim().split(" ").filter((p: string): boolean => p !== "");
			if (parts.length < 2) { throw refuse(text, "drop-shadow needs an x and a y offset"); }
			const s = step(FilterStepKind.DropShadow);
			s.dx = length(text, parts[0]);
			s.dy = length(text, parts[1]);
			let next = 2;
			if (parts.length > 2 && (parts[2].endsWith("px") || parseFloat(parts[2]) === parseFloat(parts[2]))) {
				s.radius = length(text, parts[2]);
				next = 3;
			}
			s.color = parts.length > next ? parts.slice(next).join(" ") : "#000000";
			steps.push(s);
			continue;
		}
		throw refuse(text, `${name}() is not a filter function Neon draws; it draws brightness, contrast, saturate, grayscale, sepia, invert, hue-rotate, blur and drop-shadow`);
	}
	return steps;
}

// Whether a colour step changes nothing, so a host can skip it.
export function isIdentityMatrix(m: float64[]): boolean {
	for (let i = 0; i < 12; i += 1) {
		if (Math.abs(m[i] - IDENTITY[i]) > 1e-9) { return false; }
	}
	return true;
}
