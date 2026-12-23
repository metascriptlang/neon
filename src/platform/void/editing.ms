// Flutter's editing model (services/text_input.dart TextEditingValue, TextRange):
// a composing range of -1..-1 means no IME composition is in progress.
import { startGraphemes, breaksBefore } from "../../../../void/src/void2d/grapheme";

export interface TextRange {
	start: int32;
	end: int32;
}

export interface TextEditingValue {
	text: string;
	selection: TextRange;
	composing: TextRange;
}

export function textRange(start: int32, end: int32): TextRange {
	return { start, end };
}

export function noRange(): TextRange {
	return { start: -1, end: -1 };
}

export function isEmptyRange(r: TextRange): boolean {
	return r.start < 0 || r.start === r.end;
}

export function editingValue(text: string): TextEditingValue {
	return { text, selection: textRange(text.length, text.length), composing: noRange() };
}

function replaced(v: TextEditingValue, r: TextRange, s: string): string {
	return v.text.substring(0, r.start) + s + v.text.substring(r.end, v.text.length);
}

function target(v: TextEditingValue): TextRange {
	return isEmptyRange(v.composing) ? v.selection : v.composing;
}

export function commitText(v: TextEditingValue, s: string): TextEditingValue {
	const r = target(v);
	const caret = r.start + s.length;
	return { text: replaced(v, r, s), selection: textRange(caret, caret), composing: noRange() };
}

export const UNLIMITED: int32 = -1;

function codePoint(s: string, at: int32): int32 {
	const high = s.charCodeAt(at);
	if (high < 0xd800 || high > 0xdbff || at + 1 >= s.length) { return high; }
	const low = s.charCodeAt(at + 1);
	return low >= 0xdc00 && low <= 0xdfff ? 0x10000 + (high - 0xd800) * 0x400 + (low - 0xdc00) : high;
}

// The start of s that fits in room UTF-16 units, cut between whole characters.
function fitted(s: string, room: int32): string {
	if (s.length <= room) { return s; }
	let cursor = startGraphemes();
	let end = 0;
	for (let i = 0; i <= room; ) {
		const c = codePoint(s, i);
		if (breaksBefore(cursor, c)) { end = i; }
		i += c > 0xffff ? 2 : 1;
	}
	return s.slice(0, end);
}

// RN's maxLength (RCTTextInputComponentView.mm:454-470 @693e9628e8c): what does not fit is cut, and text with no room at all changes nothing.
export function commitWithin(v: TextEditingValue, s: string, limit: int32): TextEditingValue {
	if (limit < 0 || s === "") { return commitText(v, s); }
	const r = target(v);
	const add = fitted(s, Math.max(0, limit - (v.text.length - (r.end - r.start))) as int32);
	return add === "" && isEmptyRange(v.composing) ? v : commitText(v, add);
}

export function composeText(v: TextEditingValue, s: string, cursor: int32): TextEditingValue {
	const r = target(v);
	const caret = r.start + cursor;
	const composing = s.length === 0 ? noRange() : textRange(r.start, r.start + s.length);
	return { text: replaced(v, r, s), selection: textRange(caret, caret), composing };
}

export function deleteBackward(v: TextEditingValue): TextEditingValue {
	if (!isEmptyRange(v.composing)) { return v; }
	const s = v.selection;
	if (s.start !== s.end) { return commitText(v, ""); }
	if (s.start <= 0) { return v; }
	return commitText({ text: v.text, selection: textRange(s.start - 1, s.start), composing: noRange() }, "");
}

export function deleteForward(v: TextEditingValue): TextEditingValue {
	if (!isEmptyRange(v.composing)) { return v; }
	const s = v.selection;
	if (s.start !== s.end) { return commitText(v, ""); }
	if (s.end >= v.text.length) { return v; }
	return commitText({ text: v.text, selection: textRange(s.start, s.start + 1), composing: noRange() }, "");
}

export function moveCaret(v: TextEditingValue, to: int32): TextEditingValue {
	if (!isEmptyRange(v.composing)) { return v; }
	const c = to < 0 ? 0 : (to > v.text.length ? v.text.length : to);
	return { text: v.text, selection: textRange(c, c), composing: noRange() };
}
