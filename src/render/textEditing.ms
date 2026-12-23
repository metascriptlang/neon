import {
	breaksBefore,
	startGraphemes,
} from "../../../void/src/void2d/grapheme";
import { EditAction, EditCommand, EditUnit } from "./editKeys";

// Which of two rows a caret at a wrap sits on (Flutter's TextAffinity).
export enum TextAffinity {
	Upstream,
	Downstream,
}

export interface TextPosition {
	offset: int32;
	affinity: TextAffinity;
}

export interface TextRange {
	start: int32;
	end: int32;
}

// Flutter's TextSelection (services/text_editing.dart @f101991): the extent is the end that moves, and may come before the base.
export interface EditSelection {
	base: int32;
	extent: int32;
	affinity: TextAffinity;
}

// Flutter's TextEditingValue. A composing range of -1..-1 means no IME composition is in progress.
export interface TextEditingValue {
	text: string;
	selection: EditSelection;
	composing: TextRange;
}

export const UNLIMITED: int32 = -1;

export function textRange(start: int32, end: int32): TextRange {
	return { start, end };
}

export function noRange(): TextRange {
	return { start: -1, end: -1 };
}

export function isEmptyRange(r: TextRange): boolean {
	return r.start < 0 || r.start === r.end;
}

export function position(offset: int32): TextPosition {
	return { offset, affinity: TextAffinity.Downstream };
}

export function caretAt(at: TextPosition): EditSelection {
	return { base: at.offset, extent: at.offset, affinity: at.affinity };
}

export function selected(base: int32, extent: int32): EditSelection {
	return { base, extent, affinity: TextAffinity.Downstream };
}

export function rangeOf(s: EditSelection): TextRange {
	return textRange(Math.min(s.base, s.extent), Math.max(s.base, s.extent));
}

export function extentOf(s: EditSelection): TextPosition {
	if (s.base === s.extent) { return { offset: s.extent, affinity: s.affinity }; }
	return {
		offset: s.extent,
		affinity: s.base < s.extent ? TextAffinity.Upstream : TextAffinity.Downstream,
	};
}

function baseOf(s: EditSelection): TextPosition {
	if (s.base === s.extent) { return { offset: s.base, affinity: s.affinity }; }
	return {
		offset: s.base,
		affinity: s.base < s.extent ? TextAffinity.Downstream : TextAffinity.Upstream,
	};
}

export function editingValue(text: string): TextEditingValue {
	return {
		text,
		selection: caretAt(position(text.length)),
		composing: noRange(),
	};
}

export function withSelection(
	v: TextEditingValue,
	selection: EditSelection,
): TextEditingValue {
	return { text: v.text, selection, composing: v.composing };
}

// The selection an app asks for, kept inside the text (RN's selection prop).
export function clampedSelection(
	text: string,
	start: int32,
	end: int32,
): EditSelection {
	const last = text.length;
	const base = Math.min(Math.max(start, 0), last);
	return selected(base, Math.min(Math.max(end, base), last));
}

export function codePoint(s: string, at: int32): int32 {
	const high = s.charCodeAt(at);
	if (high < 0xd800 || high > 0xdbff || at + 1 >= s.length) { return high; }
	const low = s.charCodeAt(at + 1);
	return low >= 0xdc00 && low <= 0xdfff
		? 0x10000 + (high - 0xd800) * 0x400 + (low - 0xdc00)
		: high;
}

const LINE_FEED = 0x0a;

// Where the paragraph holding `at` begins; a break always falls there, so a scan can start from it.
export function paragraphStart(s: string, at: int32): int32 {
	let i = Math.min(at, s.length);
	while (i > 0 && s.charCodeAt(i - 1) !== LINE_FEED) { i -= 1; }
	return i;
}

// The character boundaries round `at`: the last one at or before it, and the first one after it.
function charactersRound(s: string, at: int32): TextRange {
	let cursor = startGraphemes();
	let start = paragraphStart(s, at);
	for (let i = start; i < s.length; ) {
		const c = codePoint(s, i);
		if (breaksBefore(cursor, c)) {
			if (i > at) { return textRange(start, i); }
			start = i;
		}
		i += c > 0xffff ? 2 : 1;
	}
	return at >= s.length
		? textRange(s.length, s.length)
		: textRange(start, s.length);
}

export function characterBeyond(s: string, from: int32, forward: boolean): int32 {
	if (forward) { return charactersRound(s, from).end; }
	return from <= 0 ? 0 : charactersRound(s, from - 1).start;
}

export function paragraphBeyond(s: string, from: int32, forward: boolean): int32 {
	if (!forward) { return from <= 0 ? 0 : paragraphStart(s, from - 1); }
	let i = from;
	while (i < s.length && s.charCodeAt(i) !== LINE_FEED) { i += 1; }
	return Math.min(i + 1, s.length);
}

// What only the host that draws the text knows: where its words and its rows end.
export interface DrawnText {
	wordBeyond: (text: string, from: int32, forward: boolean) => int32;
	rowEdge: (from: TextPosition, forward: boolean) => TextPosition;
	rowsAway: (from: TextPosition, forward: boolean, page: boolean) => TextPosition;
}

function beyond(
	text: string,
	unit: EditUnit,
	from: TextPosition,
	forward: boolean,
	drawn: DrawnText,
): TextPosition {
	return match (unit) {
		EditUnit.Character => position(characterBeyond(text, from.offset, forward)),
		EditUnit.Word => position(drawn.wordBeyond(text, from.offset, forward)),
		EditUnit.Paragraph => position(paragraphBeyond(text, from.offset, forward)),
		EditUnit.Document => position(forward ? text.length : 0),
		EditUnit.Row => drawn.rowEdge(from, forward),
		EditUnit.RowAway => drawn.rowsAway(from, forward, false),
		EditUnit.Page => drawn.rowsAway(from, forward, true),
	};
}

// Flutter's TextSelection.expandTo: the end nearer to `to` goes there, and a position inside changes nothing.
function expandedTo(s: EditSelection, to: TextPosition, fromFarEnd: boolean): EditSelection {
	const r = rangeOf(s);
	if (to.offset >= r.start && to.offset <= r.end) { return s; }
	const before = to.offset <= r.start;
	if (fromFarEnd) {
		return { base: before ? r.end : r.start, extent: to.offset, affinity: to.affinity };
	}
	const baseFirst = s.base <= s.extent;
	return before === baseFirst
		? { base: to.offset, extent: s.extent, affinity: s.affinity }
		: { base: s.base, extent: to.offset, affinity: s.affinity };
}

// Flutter's _UpdateTextSelectionAction (widgets/editable_text.dart:6669-6777 @f101991).
function moved(v: TextEditingValue, c: EditCommand, drawn: DrawnText): EditSelection {
	const s = v.selection;
	const r = rangeOf(s);
	const move = c.action === EditAction.Move;
	if (move && c.unit === EditUnit.Character && r.start !== r.end) {
		return caretAt(position(c.forward ? r.end : r.start));
	}
	const expand = c.action === EditAction.Expand;
	const fromBase = expand && (c.forward ? s.base > s.extent : s.base < s.extent);
	const to = beyond(v.text, c.unit, fromBase ? baseOf(s) : extentOf(s), c.forward, drawn);
	if (move || (!expand && to.offset === s.base)) { return caretAt(to); }
	if (expand) {
		return expandedTo(s, to, c.unit === EditUnit.Document || s.base === s.extent);
	}
	const crosses = (s.base - s.extent) * (s.base - to.offset) < 0;
	if (c.action === EditAction.ExtendToBase && crosses) { return caretAt(position(s.base)); }
	return { base: s.base, extent: to.offset, affinity: to.affinity };
}

function without(v: TextEditingValue, start: int32, end: int32): TextEditingValue {
	return commitText(
		{ text: v.text, selection: selected(start, end), composing: noRange() },
		"",
	);
}

// Flutter's _DeleteTextAction (widgets/editable_text.dart:6597-6667 @f101991): whole characters go, whatever the selection cut.
function deleted(v: TextEditingValue, c: EditCommand, drawn: DrawnText): TextEditingValue {
	const r = rangeOf(v.selection);
	if (r.start !== r.end) {
		return without(v, charactersRound(v.text, r.start).start, charactersRound(v.text, r.end - 1).end);
	}
	const to = beyond(v.text, c.unit, extentOf(v.selection), c.forward, drawn).offset;
	const near = c.forward
		? charactersRound(v.text, r.start).start
		: r.start <= 0 ? 0 : charactersRound(v.text, r.start - 1).end;
	return to === near ? v : without(v, Math.min(near, to), Math.max(near, to));
}

// What a key does to the text or the selection. Copying, pasting and undoing are the host's, and the input method owns the
// keys while it composes.
export function applyEdit(
	v: TextEditingValue,
	c: EditCommand,
	drawn: DrawnText,
): TextEditingValue {
	if (!isEmptyRange(v.composing)) { return v; }
	return match (c.action) {
		EditAction.Move | EditAction.Extend | EditAction.ExtendToBase | EditAction.Expand =>
			withSelection(v, moved(v, c, drawn)),
		EditAction.Delete => deleted(v, c, drawn),
		EditAction.SelectAll => withSelection(v, selected(0, v.text.length)),
		EditAction.Copy | EditAction.Cut | EditAction.Paste | EditAction.Undo | EditAction.Redo => v,
	};
}

function target(v: TextEditingValue): TextRange {
	return isEmptyRange(v.composing) ? rangeOf(v.selection) : v.composing;
}

function replaced(v: TextEditingValue, r: TextRange, s: string): string {
	return v.text.slice(0, r.start) + s + v.text.slice(r.end, v.text.length);
}

export function commitText(v: TextEditingValue, s: string): TextEditingValue {
	const r = target(v);
	return {
		text: replaced(v, r, s),
		selection: caretAt(position(r.start + s.length)),
		composing: noRange(),
	};
}

export function composeText(
	v: TextEditingValue,
	s: string,
	cursor: int32,
): TextEditingValue {
	const r = target(v);
	return {
		text: replaced(v, r, s),
		selection: caretAt(position(r.start + cursor)),
		composing: s.length === 0 ? noRange() : textRange(r.start, r.start + s.length),
	};
}

// The start of s that fits in room UTF-16 units, cut between whole characters.
function fitted(s: string, room: int32): string {
	return s.length <= room ? s : s.slice(0, charactersRound(s, room).start);
}

// Pasted lines in a field of one row, joined by spaces as UIKit's and Chrome's fields join them.
export function oneLine(s: string): string {
	return s.split("\r\n").join(" ").split("\n").join(" ").split("\r").join(" ");
}

// Pasted lines in a field of several, whichever system they come from.
export function lineFeeds(s: string): string {
	return s.split("\r\n").join("\n").split("\r").join("\n");
}

// RN's maxLength (RCTTextInputComponentView.mm:454-470 @693e9628e8c): what does not fit is cut, and text with no room at all changes nothing.
export function commitWithin(
	v: TextEditingValue,
	s: string,
	limit: int32,
): TextEditingValue {
	if (limit < 0 || s === "") { return commitText(v, s); }
	const r = target(v);
	const room = limit - (v.text.length - (r.end - r.start));
	const add = fitted(s, Math.max(0, room));
	return add === "" && isEmptyRange(v.composing) ? v : commitText(v, add);
}
