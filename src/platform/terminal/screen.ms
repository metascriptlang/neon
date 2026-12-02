import { cells, clip } from "./paint";

const ESC = 0x1b;
const DEL = 0x7f;
const FIRST_C1 = 0x80;
const LAST_C1 = 0x9f;
const TAB = 0x09;
const SPACE = 0x20;

const ALTERNATE_SCREEN_ON = "\x1b[?1049h";
const ALTERNATE_SCREEN_OFF = "\x1b[?1049l";
const CURSOR_HIDE = "\x1b[?25l";
const CURSOR_SHOW = "\x1b[?25h";
const WRAP_OFF = "\x1b[?7l";
const WRAP_ON = "\x1b[?7h";
const SYNC_BEGIN = "\x1b[?2026h";
const SYNC_END = "\x1b[?2026l";
const PASTE_ON = "\x1b[?2004h";
const PASTE_OFF = "\x1b[?2004l";
const MOUSE_ON = "\x1b[?1000h\x1b[?1006h";
const MOUSE_OFF = "\x1b[?1006l\x1b[?1000l";
const ATTRIBUTES_RESET = "\x1b[0m";
const ERASE_SCREEN = "\x1b[2J";
const ERASE_BELOW = "\x1b[J";
const ERASE_LINE_TAIL = "\x1b[K";

export const ENTER = ALTERNATE_SCREEN_ON + CURSOR_HIDE + WRAP_OFF;
export const RESTORE = SYNC_END + ATTRIBUTES_RESET + WRAP_ON + CURSOR_SHOW + ALTERNATE_SCREEN_OFF;
export const ENTER_INPUT = ENTER + PASTE_ON + MOUSE_ON;
export const RESTORE_INPUT = SYNC_END + ATTRIBUTES_RESET + MOUSE_OFF + PASTE_OFF + WRAP_ON + CURSOR_SHOW + ALTERNATE_SCREEN_OFF;

function moveTo(row: int32): string {
	return "\x1b[" + (row + 1).toString() + ";1H";
}

function sgrEnd(s: string, start: int32): int32 {
	if (start + 1 >= s.length || s.charCodeAt(start + 1) !== "[".code) { return -1; }
	let i = start + 2;
	while (i < s.length) {
		const c = s.charCodeAt(i);
		if (c === "m".code) { return i + 1; }
		if (c !== ";".code && (c < "0".code || c > "9".code)) { return -1; }
		i += 1;
	}
	return -1;
}

function isUnsafe(c: int32): boolean {
	return c < SPACE || c === DEL || (c >= FIRST_C1 && c <= LAST_C1);
}

export function printable(s: string): string {
	let clean = true;
	for (let i = 0; i < s.length; i += 1) {
		if (isUnsafe(s.charCodeAt(i))) { clean = false; break; }
	}
	if (clean) { return s; }
	let out = "";
	let runStart = 0;
	let i = 0;
	while (i < s.length) {
		const c = s.charCodeAt(i);
		if (!isUnsafe(c)) {
			i += 1;
			continue;
		}
		out += s.slice(runStart, i);
		if (c === ESC) {
			const end = sgrEnd(s, i);
			if (end > 0) {
				out += s.slice(i, end);
				i = end;
				runStart = i;
				continue;
			}
		} else if (c === TAB) {
			out += " ";
		}
		i += 1;
		runStart = i;
	}
	return out + s.slice(runStart);
}

export class ScreenDiff {
	private shown: string[] = [];
	private source: string[] = [];
	private columns: int32 = 0;
	private rows: int32 = 0;

	draw(lines: string[], columns: int32, rows: int32): string {
		if (columns <= 0 || rows <= 0) {
			throw new Error(`terminal screen: ${columns}x${rows} has no cells`);
		}
		const resized = columns !== this.columns || rows !== this.rows;
		const wanted: string[] = [];
		const kept: boolean[] = [];
		for (let i = 0; i < lines.length && i < rows; i += 1) {
			if (!resized && i < this.source.length && lines[i] === this.source[i]) {
				wanted.push(this.shown[i]);
				kept.push(true);
			} else {
				wanted.push(clip(printable(lines[i]), columns));
				kept.push(false);
			}
		}
		let body = resized ? ERASE_SCREEN : "";
		for (let i = 0; i < wanted.length; i += 1) {
			if (kept[i]) { continue; }
			const before = resized || i >= this.shown.length ? "" : this.shown[i];
			if (wanted[i] === before) { continue; }
			body += moveTo(i) + wanted[i];
			if (cells(wanted[i]) < columns) { body += ERASE_LINE_TAIL; }
		}
		if (!resized && this.shown.length > wanted.length) {
			body += moveTo(wanted.length) + ERASE_BELOW;
		}
		this.shown = wanted;
		this.source = lines.length > rows ? lines.slice(0, rows) : lines;
		this.columns = columns;
		this.rows = rows;
		return body === "" ? "" : SYNC_BEGIN + body + SYNC_END;
	}
}
