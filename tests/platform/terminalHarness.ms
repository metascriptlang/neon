import { cells } from "../../src/platform/terminal/paint";
import { TerminalClock } from "../../src/platform/terminal/run";
import { TerminalSize, TerminalSurface } from "../../src/platform/terminal/tty";

class ManualTimer {
	at: float64;
	wake: () => void;
	live: boolean = true;

	constructor(at: float64, wake: () => void) {
		this.at = at;
		this.wake = wake;
	}
}

export function bytesOf(s: string): int32[] {
	const out: int32[] = [];
	for (let i = 0; i < s.length; i += 1) {
		let cp: int32 = s.charCodeAt(i);
		if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < s.length) {
			cp = 0x10000 + (cp - 0xd800) * 0x400 + (s.charCodeAt(i + 1) - 0xdc00);
			i += 1;
		}
		if (cp < 0x80) {
			out.push(cp);
		} else if (cp < 0x800) {
			out.push(0xc0 | (cp >> 6));
			out.push(0x80 | (cp & 63));
		} else if (cp < 0x10000) {
			out.push(0xe0 | (cp >> 12));
			out.push(0x80 | ((cp >> 6) & 63));
			out.push(0x80 | (cp & 63));
		} else {
			out.push(0xf0 | (cp >> 18));
			out.push(0x80 | ((cp >> 12) & 63));
			out.push(0x80 | ((cp >> 6) & 63));
			out.push(0x80 | (cp & 63));
		}
	}
	return out;
}

export class ManualTerminal {
	time: float64 = 0;
	private timers: ManualTimer[] = [];

	clock(): TerminalClock {
		return {
			now: (): number => this.time,
			wakeAt: (time: number, wake: () => void): (() => void) => {
				const timer = new ManualTimer(time, wake);
				this.timers.push(timer);
				return (): void => { timer.live = false; };
			},
		};
	}

	pending(): int32 {
		let count: int32 = 0;
		for (const timer of this.timers) {
			if (timer.live) { count += 1; }
		}
		return count;
	}

	advance(ms: float64): void {
		const target = this.time + ms;
		while (true) {
			let next: ManualTimer | null = null;
			for (const timer of this.timers) {
				if (timer.live && timer.at <= target && (next === null || timer.at < (next as ManualTimer).at)) {
					next = timer;
				}
			}
			if (next === null) { break; }
			const due = next as ManualTimer;
			due.live = false;
			this.timers = this.timers.filter((timer: ManualTimer): boolean => timer.live);
			this.time = Math.max(this.time, due.at);
			due.wake();
		}
		this.time = target;
	}
}

const ESC = 0x1b;

export class VirtualScreen {
	columns: int32;
	rows: int32;
	glyphs: string[] = [];
	styles: string[] = [];
	x: int32 = 0;
	y: int32 = 0;
	style: string = "";
	armed: boolean = false;
	alternate: boolean = false;
	cursorVisible: boolean = true;
	wrap: boolean = true;
	syncOpen: boolean = false;
	bracketedPaste: boolean = false;
	mouseButtons: boolean = false;
	mouseSgr: boolean = false;

	constructor(columns: int32, rows: int32) {
		this.columns = columns;
		this.rows = rows;
		this.blankAll();
	}

	private blankAll(): void {
		this.glyphs = [];
		this.styles = [];
		for (let i: int32 = 0; i < this.columns * this.rows; i += 1) {
			this.glyphs.push(" ");
			this.styles.push("");
		}
	}

	resize(columns: int32, rows: int32): void {
		this.columns = columns;
		this.rows = rows;
		this.x = Math.min(this.x, columns - 1);
		this.y = Math.min(this.y, rows - 1);
		this.blankAll();
	}

	private blank(index: int32): void {
		this.glyphs[index] = " ";
		this.styles[index] = "";
	}

	private clearPartners(from: int32, width: int32): void {
		const row = this.y * this.columns;
		for (let k: int32 = 0; k < width; k += 1) {
			const column = from + k;
			if (this.glyphs[row + column] === "" && column > 0) { this.blank(row + column - 1); }
			const next = column + 1;
			if (next < this.columns && next >= from + width && this.glyphs[row + next] === "") { this.blank(row + next); }
		}
	}

	private put(glyph: string, width: int32): void {
		if (width === 0) { return; }
		if (this.armed || this.x + width > this.columns) {
			throw new Error(`virtual screen: ${glyph} written past the last column of row ${this.y}`);
		}
		this.clearPartners(this.x, width);
		const at = this.y * this.columns + this.x;
		this.glyphs[at] = glyph;
		this.styles[at] = this.style;
		for (let k: int32 = 1; k < width; k += 1) {
			this.glyphs[at + k] = "";
			this.styles[at + k] = this.style;
		}
		this.x += width;
		if (this.x >= this.columns) {
			this.x = this.columns - 1;
			this.armed = true;
		}
	}

	private eraseFrom(column: int32, row: int32): void {
		if (this.style !== "") {
			throw new Error(`virtual screen: an erase with attributes ${this.style} open`);
		}
		for (let c = column; c < this.columns; c += 1) { this.blank(row * this.columns + c); }
	}

	private number(params: string, fallback: int32): int32 {
		return params === "" ? fallback : (parseInt(params) as int32);
	}

	private csi(priv: boolean, params: string, final: string): void {
		if (priv) {
			const mode = parseInt(params) as int32;
			const on = final === "h";
			if (final !== "h" && final !== "l") { throw new Error(`virtual screen: private mode final ${final}`); }
			match (mode) {
				1049 => { this.alternate = on; },
				25 => { this.cursorVisible = on; },
				7 => { this.wrap = on; },
				2004 => { this.bracketedPaste = on; },
				1000 => { this.mouseButtons = on; },
				1006 => { this.mouseSgr = on; },
				2026 => {
					if (on && this.syncOpen) { throw new Error("virtual screen: synchronized output opened twice"); }
					this.syncOpen = on;
				},
				_ => { throw new Error(`virtual screen: private mode ${mode}`); },
			};
			return;
		}
		match (final) {
			"H" => {
				const parts = params.split(";");
				const row = parts.length > 0 ? this.number(parts[0], 1) : 1;
				const column = parts.length > 1 ? this.number(parts[1], 1) : 1;
				this.y = Math.min(Math.max(row - 1, 0), this.rows - 1);
				this.x = Math.min(Math.max(column - 1, 0), this.columns - 1);
				this.armed = false;
			},
			"K" => {
				if (this.number(params, 0) !== 0) { throw new Error(`virtual screen: EL ${params}`); }
				this.eraseFrom(this.x, this.y);
			},
			"J" => {
				const mode = this.number(params, 0);
				if (mode === 0) {
					this.eraseFrom(this.x, this.y);
					for (let r = this.y + 1; r < this.rows; r += 1) { this.eraseFrom(0, r); }
				} else if (mode === 2) {
					this.blankAll();
				} else {
					throw new Error(`virtual screen: ED ${mode}`);
				}
			},
			"m" => {
				for (const part of (params === "" ? "0" : params).split(";")) {
					if (part === "0" || part === "") { this.style = ""; }
					else { this.style = this.style === "" ? part : this.style + ";" + part; }
				}
			},
			_ => { throw new Error(`virtual screen: CSI ${final}`); },
		};
	}

	apply(bytes: string): void {
		let i: int32 = 0;
		while (i < bytes.length) {
			const c = bytes.charCodeAt(i);
			if (c === ESC) {
				if (i + 1 >= bytes.length || bytes.charCodeAt(i + 1) !== "[".code) {
					throw new Error(`virtual screen: ESC at ${i} does not open a CSI`);
				}
				let j = i + 2;
				const priv = j < bytes.length && bytes.charCodeAt(j) === "?".code;
				if (priv) { j += 1; }
				let params = "";
				while (j < bytes.length && bytes.charCodeAt(j) >= 0x30 && bytes.charCodeAt(j) <= 0x3b) {
					params += bytes.slice(j, j + 1);
					j += 1;
				}
				if (j >= bytes.length) { throw new Error("virtual screen: a CSI cut off at the end of a write"); }
				this.csi(priv, params, bytes.slice(j, j + 1));
				i = j + 1;
				continue;
			}
			if (c < 0x20 || c === 0x7f) { throw new Error(`virtual screen: control character ${c} reached the terminal`); }
			const high = c >= 0xd800 && c <= 0xdbff && i + 1 < bytes.length;
			const units = high ? 2 : 1;
			const glyph = bytes.slice(i, i + units);
			this.put(glyph, cells(glyph));
			i += units;
		}
	}

	text(row: int32): string {
		let out = "";
		for (let c: int32 = 0; c < this.columns; c += 1) { out += this.glyphs[row * this.columns + c]; }
		let end = out.length;
		while (end > 0 && out.charCodeAt(end - 1) === " ".code) { end -= 1; }
		return out.slice(0, end);
	}

	snapshot(): string {
		const rows: string[] = [];
		for (let r: int32 = 0; r < this.rows; r += 1) {
			let line = "";
			let current = "";
			for (let c: int32 = 0; c < this.columns; c += 1) {
				const at = r * this.columns + c;
				if (this.styles[at] !== current) {
					current = this.styles[at];
					line += "<" + current + ">";
				}
				line += this.glyphs[at];
			}
			rows.push(line);
		}
		return rows.join("\n");
	}
}

export class FakeSurface {
	screen: VirtualScreen;
	writes: string[] = [];
	columns: int32;
	rows: int32;
	attached: boolean = false;
	restore: string = "";
	crashed: string | null = null;
	inputOn: boolean = false;
	interrupts: int32 = 0;
	private resized: (() => void) | null = null;
	private typed: ((bytes: int32[]) => void) | null = null;

	constructor(columns: int32, rows: int32) {
		this.columns = columns;
		this.rows = rows;
		this.screen = new VirtualScreen(columns, rows);
	}

	surface(): TerminalSurface {
		return {
			size: (): TerminalSize => ({ columns: this.columns, rows: this.rows }),
			write: (chunk: string): void => {
				this.writes.push(chunk);
				this.screen.apply(chunk);
			},
			attach: (restore: string, resized: () => void): (() => void) => {
				if (this.attached) { throw new Error("fake surface: attached twice"); }
				this.attached = true;
				this.restore = restore;
				this.resized = resized;
				return (): void => {
					this.attached = false;
					this.resized = null;
				};
			},
			readInput: (onBytes: (bytes: int32[]) => void): (() => void) => {
				if (this.inputOn) { throw new Error("fake surface: input read twice"); }
				this.inputOn = true;
				this.typed = onBytes;
				return (): void => {
					this.inputOn = false;
					this.typed = null;
				};
			},
			interrupt: (): void => { this.interrupts += 1; },
			crash: (message: string): never => {
				this.crashed = message;
				throw new Error("terminal crash: " + message);
			},
		};
	}

	type(text: string): void {
		const typed = this.typed;
		if (typed === null) { throw new Error("fake surface: nobody reads the keyboard"); }
		typed(bytesOf(text));
	}

	typeBytes(bytes: int32[]): void {
		const typed = this.typed;
		if (typed === null) { throw new Error("fake surface: nobody reads the keyboard"); }
		typed(bytes);
	}

	resize(columns: int32, rows: int32): void {
		this.columns = columns;
		this.rows = rows;
		this.screen.resize(columns, rows);
		const resized = this.resized;
		if (resized !== null) { resized(); }
	}
}
