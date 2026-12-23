import { characterBeyond } from "../../render/textEditing";
import { PaintCache, TerminalNode, TerminalStyle, inputText, isFocusable, isTextInput } from "./types";

const ESC = 0x1b;
const RESET = "\x1b[0m";
const BOLD = "\x1b[1m";
const DIM = "\x1b[2m";
const ITALIC = "\x1b[3m";
const UNDERLINE = "\x1b[4m";
const INVERSE = "\x1b[7m";
const SECRET_GLYPH = "\u2022";
const BACKGROUND_OFFSET = 10;
const MAX_GAP_HEIGHT = 1000;

function foregroundCode(name: string): int32 {
	match (name) {
		"black" => { return 30; },
		"red" => { return 31; },
		"green" => { return 32; },
		"yellow" => { return 33; },
		"blue" => { return 34; },
		"magenta" => { return 35; },
		"cyan" => { return 36; },
		"white" => { return 37; },
		"gray" => { return 90; },
		"bright-red" => { return 91; },
		"bright-green" => { return 92; },
		"bright-yellow" => { return 93; },
		"bright-blue" => { return 94; },
		"bright-magenta" => { return 95; },
		"bright-cyan" => { return 96; },
		_ => { throw new Error(`terminal paint: "${name}" is not an ansi colour name`); },
	};
}

function colorEscape(name: string, offset: int32): string {
	return "\x1b[" + String(foregroundCode(name) + offset) + "m";
}

function stylePrefix(s: TerminalStyle): string {
	let p = "";
	if (s.bold) { p += BOLD; }
	if (s.dim) { p += DIM; }
	if (s.italic) { p += ITALIC; }
	if (s.underline) { p += UNDERLINE; }
	if (s.color !== "") { p += colorEscape(s.color, 0); }
	if (s.bg !== "") { p += colorEscape(s.bg, BACKGROUND_OFFSET); }
	return p;
}

function cellWidth(cp: int32): int32 {
	if (cp < 0x300) { return 1; }
	if (cp === 0x200d || (cp >= 0x200b && cp <= 0x200f) || (cp >= 0x300 && cp <= 0x36f) || (cp >= 0xfe00 && cp <= 0xfe0f)) { return 0; }
	if ((cp >= 0x1100 && cp <= 0x115f) || (cp >= 0x2e80 && cp <= 0xa4cf) || (cp >= 0xac00 && cp <= 0xd7a3)
		|| (cp >= 0xf900 && cp <= 0xfaff) || (cp >= 0xfe30 && cp <= 0xfe6f) || (cp >= 0xff00 && cp <= 0xff60)
		|| (cp >= 0xffe0 && cp <= 0xffe6) || (cp >= 0x1f300 && cp <= 0x1f64f) || (cp >= 0x1f900 && cp <= 0x1f9ff)
		|| (cp >= 0x20000 && cp <= 0x3fffd)) { return 2; }
	return 1;
}

function codePointAt(s: string, i: int32): int32 {
	const hi = s.charCodeAt(i);
	if (hi >= 0xd800 && hi <= 0xdbff && i + 1 < s.length) {
		const lo = s.charCodeAt(i + 1);
		if (lo >= 0xdc00 && lo <= 0xdfff) { return 0x10000 + (hi - 0xd800) * 0x400 + (lo - 0xdc00); }
	}
	return hi;
}

function escapeEnd(s: string, start: int32): int32 {
	let i = start;
	while (i < s.length && s.charCodeAt(i) !== "m".code) { i += 1; }
	return i < s.length ? i + 1 : i;
}

export function cells(s: string): int32 {
	let total = 0;
	let i = 0;
	while (i < s.length) {
		if (s.charCodeAt(i) === ESC) { i = escapeEnd(s, i); continue; }
		const cp = codePointAt(s, i);
		total += cellWidth(cp);
		i += cp > 0xffff ? 2 : 1;
	}
	return total;
}

function isPlain(s: string): boolean {
	for (let i = 0; i < s.length; i += 1) {
		const c = s.charCodeAt(i);
		if (c < 0x20 || c > 0x7e) { return false; }
	}
	return true;
}

export function clip(s: string, width: int32): string {
	if (s.length <= width && isPlain(s)) { return s; }
	let out = "";
	let used = 0;
	let full = false;
	let i = 0;
	while (i < s.length) {
		if (s.charCodeAt(i) === ESC) {
			const end = escapeEnd(s, i);
			out += s.slice(i, end);
			i = end;
			continue;
		}
		const cp = codePointAt(s, i);
		const units = cp > 0xffff ? 2 : 1;
		const w = cellWidth(cp);
		if (!full && used + w > width) { full = true; }
		if (!full) {
			out += s.slice(i, i + units);
			used += w;
		}
		i += units;
	}
	return out;
}

function padTo(s: string, width: int32): string {
	const have = cells(s);
	if (have >= width) { return s; }
	return s + " ".repeat(width - have);
}

function wrapText(s: string, width: int32): string[] {
	if (width <= 0) { return [""]; }
	if ((s.length === 0 || s.charCodeAt(0) !== 0x20) && cells(s) <= width) { return [s]; }
	const lines: string[] = [];
	let current = "";
	for (const word of s.split(" ")) {
		if (current === "") {
			current = word;
		} else if (cells(current) + 1 + cells(word) <= width) {
			current += " " + word;
		} else {
			lines.push(current);
			current = word;
		}
	}
	if (current !== "" || lines.length === 0) { lines.push(current); }
	return lines;
}

function splitLines(s: string, width: int32): string[] {
	const result: string[] = [];
	for (const seg of s.split("\n")) {
		for (const w of wrapText(seg, width)) { result.push(w); }
	}
	return result;
}

function styleLine(content: string, width: int32, s: TerminalStyle): string {
	const body = clip(content, width);
	const prefix = stylePrefix(s);
	if (prefix === "") { return body; }
	return prefix + body + RESET;
}

function getAttr(node: TerminalNode, name: string, fallback: string): string {
	if (!node.attrs.has(name)) { return fallback; }
	const v = node.attrs.get(name);
	if (v === null) { return fallback; }
	return v;
}

function getAttrCount(node: TerminalNode, name: string, fallback: int32, max: int32): int32 {
	const v = getAttr(node, name, "");
	if (v === "") { return fallback; }
	let n = 0;
	for (let i = 0; i < v.length; i += 1) {
		const digit = v.charCodeAt(i) - "0".code;
		n = n * 10 + digit;
		if (digit < 0 || digit > 9 || n > max) { throw new Error(`terminal paint: ${name}="${v}" is not a whole number from 0 to ${max}`); }
	}
	return n;
}

function paintLines(text: string, width: int32, style: TerminalStyle): string[] {
	if (text.indexOf("\n") < 0 && (text.length === 0 || text.charCodeAt(0) !== 0x20) && cells(text) <= width && width > 0) {
		return [styleLine(text, width, style)];
	}
	const result: string[] = [];
	for (const line of splitLines(text, width)) { result.push(styleLine(line, width, style)); }
	return result;
}

function highlight(line: string): string {
	return INVERSE + line.split(RESET).join(RESET + INVERSE) + RESET;
}

function dropLeadingCells(s: string, keep: int32): string {
	let from = 0;
	let have = cells(s);
	while (have > keep && from < s.length) {
		const cp = codePointAt(s, from);
		have -= cellWidth(cp);
		from += cp > 0xffff ? 2 : 1;
	}
	return s.slice(from, s.length);
}

function secret(s: string): string {
	let glyphs = "";
	let i = 0;
	while (i < s.length) {
		glyphs += SECRET_GLYPH;
		i += codePointAt(s, i) > 0xffff ? 2 : 1;
	}
	return glyphs;
}

function paintField(line: string, caret: int32, node: TerminalNode, width: int32): string {
	const base = stylePrefix(node.style) + (node.focused ? "" : UNDERLINE);
	if (!node.focused) { return clip(base + line + RESET, width); }
	const before = line.slice(0, caret);
	const rest = line.slice(caret, line.length);
	const unit = characterBeyond(rest, 0, true);
	const at = unit === 0 ? " " : rest.slice(0, unit);
	const visible = dropLeadingCells(before, Math.max(width - cells(at), 0) as int32);
	return clip(base + visible + INVERSE + at + RESET + base + rest.slice(unit, rest.length) + RESET, width);
}

function paintInput(node: TerminalNode, width: int32): string[] {
	const text = inputText(node);
	const holder = node.attrs.get("placeholder");
	if (text === "" && !node.focused) {
		return [clip(DIM + (holder === null ? "" : holder) + RESET, width)];
	}
	const shown = node.attrs.get("secureTextEntry") === "true" ? secret(text) : text;
	const at = node.caret < 0 || node.caret > text.length ? text.length : node.caret;
	const shownAt = shown.length === text.length ? at : secret(text.slice(0, at)).length;
	if (text === "") {
		return [clip(INVERSE + " " + RESET + DIM + (holder === null ? "" : holder) + RESET, width)];
	}
	if (node.kind !== "multilinetextinput") { return [paintField(shown, shownAt, node, width)]; }
	const lines: string[] = [];
	let start = 0;
	const parts = shown.split("\n");
	for (let i = 0; i < parts.length; i += 1) {
		const end = start + parts[i].length;
		const here = shownAt >= start && shownAt <= end;
		lines.push(paintField(parts[i], here ? shownAt - start : -1, node, width));
		start = end + 1;
	}
	return lines;
}

export function paintNode(node: TerminalNode, width: int32): string[] {
	return paintCached(node, width).lines;
}

// A node whose subtree no host call or key has touched since its last paint, and whose width is the same,
// hands back the lines it made then. This is the terminal's retained mode: the dirty marks that `host.ms`
// and the router set (`markDirty`) walk up the parents, so a changed cell repaints its own path and nothing
// else. Nim Neon's terminal repainted the whole tree per key (`~/projects/neon/src/platform/terminal/render.nim`
// `render`), the sokol canvas paints only when its `owed` flag is up (`src/platform/sokol/canvas.ms:95-99,163-164`),
// and Void's host skips a clean node's draw list the same way (`src/platform/void/host.ms` dirty marks).
function paintCached(node: TerminalNode, width: int32): PaintCache {
	const kept = node.cache;
	if (!node.dirty && kept !== null && (kept as PaintCache).width === width) { return kept as PaintCache; }
	let lines = paintBox(node, width);
	if (node.focused && node.kind === "pressable") {
		lines = lines.map((line: string): string => highlight(line));
	}
	const made = new PaintCache(width, lines);
	node.cache = made;
	node.dirty = false;
	return made;
}

class Layout {
	innerWidth: int32;
	inset: int32;
	hasBorder: boolean;
	padding: int32;
	row: boolean;

	constructor(innerWidth: int32, inset: int32, hasBorder: boolean, padding: int32, row: boolean) {
		this.innerWidth = innerWidth;
		this.inset = inset;
		this.hasBorder = hasBorder;
		this.padding = padding;
		this.row = row;
	}
}

function layoutOf(node: TerminalNode, width: int32): Layout {
	if (node.attrs.size === 0) {
		return new Layout(width, 0, false, 0, node.tag === "row");
	}
	const hasBorder = getAttr(node, "border", "false") === "true";
	const padding = getAttrCount(node, "padding", 0, width);
	const flexDirection = getAttr(node, "flexDirection", node.tag === "row" ? "row" : "column");
	const innerWidth = Math.max(0, width - (hasBorder ? 2 : 0) - padding * 2) as int32;
	return new Layout(innerWidth, (hasBorder ? 1 : 0) + padding, hasBorder, padding, flexDirection === "row");
}

function paintBox(node: TerminalNode, width: int32): string[] {
	if (node.style.hidden) { return []; }
	if (node.isText) { return paintLines(node.text, width, node.style); }
	if (isTextInput(node)) { return paintInput(node, width); }

	match (node.tag) {
		"text" => { return paintLines(node.text, width, node.style); },
		"span" => { return [styleLine(node.text, width, node.style)]; },
		"hr" => { return [styleLine("─".repeat(width), width, node.style)]; },
		"gap" => {
			const result: string[] = [];
			for (let i = 0; i < getAttrCount(node, "height", 1, MAX_GAP_HEIGHT); i += 1) { result.push(""); }
			return result;
		},
		_ => {},
	};

	const layout = layoutOf(node, width);
	if (layout.row) { return paintRow(node, layout); }
	return paintColumn(node, layout);
}

function paintColumn(node: TerminalNode, layout: Layout): string[] {
	const lines: string[] = [];
	for (const child of node.children) {
		for (const line of paintCached(child, layout.innerWidth).lines) { lines.push(line); }
	}
	return applyBoxDecoration(lines, node, layout.innerWidth, layout.hasBorder, layout.padding);
}

function shownChildren(node: TerminalNode): TerminalNode[] {
	const shown: TerminalNode[] = [];
	for (const child of node.children) {
		if (!child.style.hidden) { shown.push(child); }
	}
	return shown;
}

function paintRow(node: TerminalNode, layout: Layout): string[] {
	const shown = shownChildren(node);
	if (shown.length === 0) { return applyBoxDecoration([], node, layout.innerWidth, layout.hasBorder, layout.padding); }

	const childWidth = layout.innerWidth / shown.length;
	const blocks: string[][] = [];
	let maxLines = 0;
	for (const child of shown) {
		const painted = paintCached(child, childWidth);
		blocks.push(painted.lines);
		if (painted.lines.length > maxLines) { maxLines = painted.lines.length; }
	}

	const lines: string[] = [];
	for (let row = 0; row < maxLines; row += 1) {
		let line = "";
		for (const block of blocks) {
			line += padTo(row < block.length ? block[row] : "", childWidth);
		}
		lines.push(line);
	}
	return applyBoxDecoration(lines, node, layout.innerWidth, layout.hasBorder, layout.padding);
}

// The focusable node under a cell of the last paint: the deepest one, first in tree order, as Nim Neon's
// `handleClick` found the clickable under a cell (`render.nim:1004-1054`). It walks the layout again over the
// cached lines, so painting keeps no rectangles.
export function hitTest(root: TerminalNode, width: int32, x: int32, y: int32): TerminalNode | null {
	return hitIn(root, width, x, y);
}

function hitIn(node: TerminalNode, width: int32, x: int32, y: int32): TerminalNode | null {
	if (node.style.hidden || node.cache === null) { return null; }
	const lines = (node.cache as PaintCache).lines.length;
	if (x < 0 || x >= width || y < 0 || y >= lines) { return null; }
	if (!node.isText && !isTextInput(node) && node.tag !== "text" && node.tag !== "span" && node.tag !== "hr" && node.tag !== "gap") {
		const layout = layoutOf(node, width);
		if (layout.row) {
			const shown = shownChildren(node);
			if (shown.length > 0) {
				const childWidth = layout.innerWidth / shown.length;
				for (let k = 0; k < shown.length; k += 1) {
					const found = hitIn(shown[k], childWidth, x - layout.inset - k * childWidth, y - layout.inset);
					if (found !== null) { return found; }
				}
			}
		} else {
			let top = layout.inset;
			for (const child of node.children) {
				const found = hitIn(child, layout.innerWidth, x - layout.inset, y - top);
				if (found !== null) { return found; }
				if (child.cache !== null) { top += (child.cache as PaintCache).lines.length; }
			}
		}
	}
	return isFocusable(node) ? node : null;
}

function applyBoxDecoration(
	lines: string[], node: TerminalNode, innerWidth: int32, hasBorder: boolean, padding: int32
): string[] {
	let working = lines;

	if (padding > 0) {
		const padLine = " ".repeat(innerWidth);
		const side = " ".repeat(padding);
		const padded: string[] = [];
		for (let i = 0; i < padding; i += 1) { padded.push(padLine); }
		for (const line of working) { padded.push(side + padTo(line, innerWidth) + side); }
		for (let i = 0; i < padding; i += 1) { padded.push(padLine); }
		working = padded;
	}

	if (hasBorder) {
		const totalWidth = innerWidth + padding * 2;
		const prefix = stylePrefix(node.style);
		const rule = "─".repeat(totalWidth);
		const bordered: string[] = [prefix + "┌" + rule + "┐" + RESET];
		for (const line of working) {
			bordered.push(prefix + "│" + padTo(line, totalWidth) + "│" + RESET);
		}
		bordered.push(prefix + "└" + rule + "┘" + RESET);
		working = bordered;
	}

	return working;
}

export function paintTree(root: TerminalNode, width: int32): string[] {
	return paintCached(root, width).lines;
}
