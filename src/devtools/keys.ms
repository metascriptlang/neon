import { AreaKeyAction, AreaKeyEvent, AreaKeyMod } from "../render/voidAreaHandle";

// A key as Playwright spells it, on a US keyboard: a `key` name or a `code`, with modifiers in front (`Enter`, `s`, `Meta+s`, `Shift+Tab`).
export interface ScriptedKey {
	code: string;
	text: string;
	unshifted: int32;
	own: AreaKeyMod | null;
	held: AreaKeyMod[];
}

const NAMED = ["Enter", "Escape", "Tab", "Backspace", "Delete", "Insert", "Home", "End", "PageUp", "PageDown", "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", "ContextMenu"];
const DIGIT_SHIFTED = ")!@#$%^&*(";
const SYMBOL_CODES = ["Minus", "Equal", "BracketLeft", "BracketRight", "Backslash", "Semicolon", "Quote", "Backquote", "Comma", "Period", "Slash"];
const SYMBOLS = "-=[]\\;'`,./";
const SYMBOLS_SHIFTED = "_+{}|:\"~<>?";
const MODIFIERS: AreaKeyMod[] = [AreaKeyMod.Shift, AreaKeyMod.Ctrl, AreaKeyMod.Alt, AreaKeyMod.Super];
const MODIFIER_NAMES = ["Shift", "Control", "Alt", "Meta"];

export function modifierNamed(name: string): AreaKeyMod | null {
	const at = MODIFIER_NAMES.indexOf(name);
	return at < 0 ? null : MODIFIERS[at];
}

function modifierCode(mod: AreaKeyMod): string {
	return `${MODIFIER_NAMES[MODIFIERS.indexOf(mod)]}Left`;
}

function typing(code: string, plain: string, shifted: string, asShifted: boolean, held: AreaKeyMod[]): ScriptedKey {
	const silent = held.includes(AreaKeyMod.Ctrl) || held.includes(AreaKeyMod.Super);
	const text = asShifted || held.includes(AreaKeyMod.Shift) ? shifted : plain;
	return { code, text: silent ? "" : text, unshifted: plain.charCodeAt(0) as int32, own: null, held };
}

function silentKey(code: string, held: AreaKeyMod[], own: AreaKeyMod | null = null): ScriptedKey {
	return { code, text: "", unshifted: 0, own, held };
}

function keyNamed(name: string, held: AreaKeyMod[]): ScriptedKey | null {
	if (name === " " || name === "Space") { return typing("Space", " ", " ", false, held); }
	if (NAMED.includes(name)) { return silentKey(name, held); }
	for (let i = 1; i <= 24; i += 1) {
		if (name === `F${i}`) { return silentKey(name, held); }
	}
	for (const mod of MODIFIERS) {
		const own = MODIFIER_NAMES[MODIFIERS.indexOf(mod)];
		if (name === own || name === `${own}Left`) { return silentKey(`${own}Left`, held, mod); }
		if (name === `${own}Right`) { return silentKey(name, held, mod); }
	}
	const letter = name.length === 4 && name.startsWith("Key") ? name.charAt(3) : name;
	if (letter.length === 1 && ((letter >= "a" && letter <= "z") || (letter >= "A" && letter <= "Z"))) {
		const upper = letter.toUpperCase();
		return typing(`Key${upper}`, letter.toLowerCase(), upper, name.length === 1 && letter === upper, held);
	}
	for (let i = 0; i < 10; i += 1) {
		const shifted = DIGIT_SHIFTED.charAt(i);
		if (name === `${i}` || name === `Digit${i}` || name === shifted) { return typing(`Digit${i}`, `${i}`, shifted, name === shifted, held); }
	}
	for (let i = 0; i < SYMBOL_CODES.length; i += 1) {
		const plain = SYMBOLS.charAt(i);
		const shifted = SYMBOLS_SHIFTED.charAt(i);
		if (name === plain || name === SYMBOL_CODES[i] || name === shifted) { return typing(SYMBOL_CODES[i], plain, shifted, name === shifted, held); }
	}
	return null;
}

export function scriptedKey(chord: string): Result<ScriptedKey, string> {
	const plus = chord === "+" || chord.endsWith("++");
	const front = plus ? chord.slice(0, Math.max(0, chord.length - 2)) : chord.slice(0, Math.max(0, chord.lastIndexOf("+")));
	const name = plus ? "+" : chord.slice(chord.lastIndexOf("+") + 1);
	const held: AreaKeyMod[] = [];
	for (const word of front === "" ? [] : front.split("+")) {
		const mod = modifierNamed(word);
		if (mod === null) { return Result.err(`"${word}" in "${chord}" is not a modifier; they are Shift, Control, Alt and Meta`); }
		if (!held.includes(mod as AreaKeyMod)) { held.push(mod as AreaKeyMod); }
	}
	const key = keyNamed(name, held);
	if (key === null) { return Result.err(`no key is named "${name}"`); }
	return Result.ok(key as ScriptedKey);
}

export function modifierKey(mod: AreaKeyMod): ScriptedKey { return silentKey(modifierCode(mod), [], mod); }

export function modSet(mods: AreaKeyMod[]): BitSet<AreaKeyMod> {
	let held = 0 as BitSet<AreaKeyMod>;
	for (const mod of mods) { held = held.incl(mod); }
	return held;
}

export function keyEvent(action: AreaKeyAction, key: ScriptedKey, mods: AreaKeyMod[]): AreaKeyEvent {
	const none = 0 as BitSet<AreaKeyMod>;
	return {
		action, key: 0, scancode: 0, mods: modSet(mods), consumedMods: none, unshifted: key.unshifted,
		text: action === AreaKeyAction.Release ? "" : key.text, imeHandled: false,
	};
}
