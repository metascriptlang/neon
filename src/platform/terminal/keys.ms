const ESC = 0x1b;
const DEL = 0x7f;
const REPLACEMENT = "�";
const PASTE_END = [0x1b, 0x5b, 0x32, 0x30, 0x31, 0x7e];
const PASTE_END_LENGTH = 6;
const SHIFT_BIT = 1;
const ALT_BIT = 2;
const CTRL_BIT = 4;
const MOUSE_WHEEL_BIT = 64;
const MOUSE_MOTION_BIT = 32;
const MOUSE_BUTTON_MASK = 3;

export class TerminalInput {
	kind: string;
	key: string = "";
	text: string = "";
	ctrl: boolean = false;
	alt: boolean = false;
	shift: boolean = false;
	x: int32 = 0;
	y: int32 = 0;
	button: int32 = 0;
	pressed: boolean = false;

	constructor(kind: string) {
		this.kind = kind;
	}
}

function keyInput(key: string, text: string, ctrl: boolean, alt: boolean, shift: boolean): TerminalInput {
	const input = new TerminalInput("key");
	input.key = key;
	input.text = text;
	input.ctrl = ctrl;
	input.alt = alt;
	input.shift = shift;
	return input;
}

function fromCode(cp: int32): string {
	return fromCodePoint(cp as number);
}

function utf8Length(lead: int32): int32 {
	if (lead >= 0xf0 && lead <= 0xf4) { return 4; }
	if (lead >= 0xe0 && lead <= 0xef) { return 3; }
	if (lead >= 0xc2 && lead <= 0xdf) { return 2; }
	return 0;
}

function utf8Minimum(length: int32): int32 {
	if (length === 4) { return 0x10000; }
	if (length === 3) { return 0x800; }
	return 0x80;
}

function decodeUtf8(bytes: int32[], start: int32, end: int32): string {
	let out = "";
	let i = start;
	while (i < end) {
		const lead = bytes[i];
		if (lead < 0x80) {
			out += String.fromCharCode(lead);
			i += 1;
			continue;
		}
		const length = utf8Length(lead);
		let ok = length > 0 && i + length <= end;
		let cp: int32 = 0;
		if (ok) {
			cp = lead & (length === 2 ? 0x1f : length === 3 ? 0x0f : 0x07);
			for (let k = 1; k < length; k += 1) {
				const next = bytes[i + k];
				if ((next & 0xc0) !== 0x80) { ok = false; break; }
				cp = cp * 64 + (next & 0x3f);
			}
		}
		if (ok && (cp < utf8Minimum(length) || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff))) { ok = false; }
		if (ok) {
			out += fromCode(cp);
			i += length;
		} else {
			out += REPLACEMENT;
			i += 1;
		}
	}
	return out;
}

function letterKey(code: int32): string {
	return String.fromCharCode(code + 0x60);
}

const CONTROL_PUNCTUATION = ["\\", "]", "^", "_"];

function controlKey(b: int32): TerminalInput {
	if (b === 0x0d || b === 0x0a) { return keyInput("Enter", "", false, false, false); }
	if (b === 0x09) { return keyInput("Tab", "", false, false, false); }
	if (b === 0x08 || b === DEL) { return keyInput("Backspace", "", false, false, false); }
	if (b === 0) { return keyInput(" ", "", true, false, false); }
	if (b <= 0x1a) { return keyInput(letterKey(b), "", true, false, false); }
	return keyInput(CONTROL_PUNCTUATION[b - 0x1c], "", true, false, false);
}

function isControl(b: int32): boolean {
	return b < 0x20 || b === DEL;
}

function csiKeyName(final: string): string {
	match (final) {
		"A" => { return "ArrowUp"; },
		"B" => { return "ArrowDown"; },
		"C" => { return "ArrowRight"; },
		"D" => { return "ArrowLeft"; },
		"H" => { return "Home"; },
		"F" => { return "End"; },
		"P" => { return "F1"; },
		"Q" => { return "F2"; },
		"R" => { return "F3"; },
		"S" => { return "F4"; },
		_ => { return ""; },
	};
}

function tildeKeyName(code: int32): string {
	match (code) {
		1 => { return "Home"; },
		2 => { return "Insert"; },
		3 => { return "Delete"; },
		4 => { return "End"; },
		5 => { return "PageUp"; },
		6 => { return "PageDown"; },
		7 => { return "Home"; },
		8 => { return "End"; },
		11 => { return "F1"; },
		12 => { return "F2"; },
		13 => { return "F3"; },
		14 => { return "F4"; },
		15 => { return "F5"; },
		17 => { return "F6"; },
		18 => { return "F7"; },
		19 => { return "F8"; },
		20 => { return "F9"; },
		21 => { return "F10"; },
		23 => { return "F11"; },
		24 => { return "F12"; },
		_ => { return ""; },
	};
}

function numbers(params: string): int32[] {
	const out: int32[] = [];
	for (const part of params.split(";")) {
		let n: int32 = 0;
		for (let i = 0; i < part.length; i += 1) {
			const digit = part.charCodeAt(i) - "0".code;
			if (digit < 0 || digit > 9 || n > 100000) { return []; }
			n = n * 10 + digit;
		}
		out.push(n);
	}
	return out;
}

function withModifiers(input: TerminalInput, modifier: int32): TerminalInput {
	const bits = modifier > 0 ? modifier - 1 : 0;
	input.shift = (bits & SHIFT_BIT) !== 0;
	input.alt = (bits & ALT_BIT) !== 0;
	input.ctrl = (bits & CTRL_BIT) !== 0;
	return input;
}

function mouseInput(params: string, pressed: boolean): TerminalInput | null {
	const parts = numbers(params.slice(1, params.length));
	if (parts.length !== 3) { return null; }
	const code = parts[0];
	if ((code & MOUSE_WHEEL_BIT) !== 0 || (code & MOUSE_MOTION_BIT) !== 0) { return null; }
	const input = new TerminalInput("mouse");
	input.button = (code & MOUSE_BUTTON_MASK) + 1;
	input.pressed = pressed;
	input.x = Math.max(parts[1], 1) - 1;
	input.y = Math.max(parts[2], 1) - 1;
	input.shift = (code & 4) !== 0;
	input.alt = (code & 8) !== 0;
	input.ctrl = (code & 16) !== 0;
	return input;
}

// Bytes in, keys out. A sequence cut at the end of a read waits in `buf` for the next read; `flush`
// settles what is still waiting when no read follows (termwiz `parse`'s `maybe_more` is the same split,
// `~/projects/wezterm/termwiz/src/input.rs:1446-1455`), and the runtime calls it after an escape timeout.
export class KeyDecoder {
	private buf: int32[] = [];
	private pasting: boolean = false;
	private scanned: int32 = 0;

	feed(bytes: int32[]): TerminalInput[] {
		for (const b of bytes) { this.buf.push(b); }
		return this.drain(false);
	}

	flush(): TerminalInput[] {
		return this.drain(true);
	}

	waiting(): boolean {
		return this.buf.length > 0 && !this.pasting;
	}

	private drain(final: boolean): TerminalInput[] {
		const out: TerminalInput[] = [];
		const buf = this.buf;
		let i = 0;
		while (i < buf.length) {
			if (this.pasting) {
				const end = this.findPasteEnd(i);
				if (end < 0) { break; }
				const input = new TerminalInput("paste");
				input.text = decodeUtf8(buf, i, end);
				out.push(input);
				this.pasting = false;
				i = end + PASTE_END_LENGTH;
				continue;
			}
			const b = buf[i];
			if (b === ESC) {
				const used = this.escape(i, final, out);
				if (used === 0) { break; }
				i += used;
				continue;
			}
			if (isControl(b)) {
				out.push(controlKey(b));
				i += 1;
				continue;
			}
			const used = this.character(i, final, false, out);
			if (used === 0) { break; }
			i += used;
		}
		this.buf = i === 0 ? buf : buf.slice(i);
		if (this.pasting) { this.scanned = Math.max(0, this.buf.length - PASTE_END_LENGTH); }
		return out;
	}

	private findPasteEnd(from: int32): int32 {
		const buf = this.buf;
		let start = Math.max(from, this.scanned);
		for (; start + PASTE_END_LENGTH <= buf.length; start += 1) {
			let same = true;
			for (let k = 0; k < PASTE_END_LENGTH; k += 1) {
				if (buf[start + k] !== PASTE_END[k]) { same = false; break; }
			}
			if (same) { return start; }
		}
		this.scanned = Math.max(from, start);
		return -1;
	}

	private character(at: int32, final: boolean, alt: boolean, out: TerminalInput[]): int32 {
		const buf = this.buf;
		const lead = buf[at];
		let length: int32 = 1;
		if (lead >= 0x80) {
			length = utf8Length(lead);
			if (length === 0) {
				out.push(keyInput(REPLACEMENT, REPLACEMENT, false, alt, false));
				return 1;
			}
			for (let k = 1; k < length && at + k < buf.length; k += 1) {
				if ((buf[at + k] & 0xc0) !== 0x80) {
					out.push(keyInput(REPLACEMENT, REPLACEMENT, false, alt, false));
					return 1;
				}
			}
			if (at + length > buf.length) {
				if (!final) { return 0; }
				out.push(keyInput(REPLACEMENT, REPLACEMENT, false, alt, false));
				return buf.length - at;
			}
		}
		const text = decodeUtf8(buf, at, at + length);
		out.push(keyInput(text, text, false, alt, false));
		return length;
	}

	private escape(at: int32, final: boolean, out: TerminalInput[]): int32 {
		const buf = this.buf;
		if (at + 1 >= buf.length) {
			if (!final) { return 0; }
			out.push(keyInput("Escape", "", false, false, false));
			return 1;
		}
		const next = buf[at + 1];
		if (next === 0x5b) { return this.csi(at, final, out); }
		if (next === 0x4f) {
			if (at + 2 >= buf.length) {
				if (!final) { return 0; }
				out.push(keyInput("Escape", "", false, false, false));
				return 1;
			}
			const name = csiKeyName(String.fromCharCode(buf[at + 2]));
			if (name !== "") { out.push(keyInput(name, "", false, false, false)); }
			return 3;
		}
		if (next === ESC) {
			out.push(keyInput("Escape", "", false, true, false));
			return 2;
		}
		if (isControl(next)) {
			const input = controlKey(next);
			input.alt = true;
			out.push(input);
			return 2;
		}
		const used = this.character(at + 1, final, true, out);
		if (used === 0) { return 0; }
		return used + 1;
	}

	private csi(at: int32, final: boolean, out: TerminalInput[]): int32 {
		const buf = this.buf;
		let j = at + 2;
		while (j < buf.length && buf[j] >= 0x30 && buf[j] <= 0x3f) { j += 1; }
		const paramsEnd = j;
		while (j < buf.length && buf[j] >= 0x20 && buf[j] <= 0x2f) { j += 1; }
		if (j >= buf.length) {
			if (!final) { return 0; }
			out.push(keyInput("Escape", "", false, false, false));
			return 1;
		}
		const finalByte = buf[j];
		if (finalByte < 0x40 || finalByte > 0x7e) {
			out.push(keyInput("Escape", "", false, false, false));
			return 1;
		}
		const params = decodeUtf8(buf, at + 2, paramsEnd);
		const letter = String.fromCharCode(finalByte);
		const used = j + 1 - at;
		if (params.startsWith("<")) {
			if (letter === "M" || letter === "m") {
				const mouse = mouseInput(params, letter === "M");
				if (mouse !== null) { out.push(mouse as TerminalInput); }
			}
			return used;
		}
		const parts = numbers(params);
		if (letter === "~") {
			const code = parts.length > 0 ? parts[0] : 0;
			if (code === 200) {
				this.pasting = true;
				this.scanned = 0;
				return used;
			}
			const name = tildeKeyName(code);
			if (name !== "") { out.push(withModifiers(keyInput(name, "", false, false, false), parts.length > 1 ? parts[1] : 0)); }
			return used;
		}
		if (letter === "Z") {
			out.push(keyInput("Tab", "", false, false, true));
			return used;
		}
		const name = csiKeyName(letter);
		if (name !== "") { out.push(withModifiers(keyInput(name, "", false, false, false), parts.length > 1 ? parts[1] : 0)); }
		return used;
	}
}
