import { EditAction, EditCommand, EditUnit } from "../../src/render/editKeys";
import {
	applyEdit, clampedSelection, commitText, commitWithin, composeText,
	DrawnText, editingValue, position, selected, TextEditingValue,
	TextPosition, withSelection,
} from "../../src/render/textEditing";

// One row, with words between single spaces.
function drawn(): DrawnText {
	const edge = (from: TextPosition, forward: boolean): TextPosition => position(forward ? 99 : 0);
	return {
		wordBeyond: (text: string, from: int32, forward: boolean): int32 => {
			let i = from;
			if (forward) {
				while (i < text.length && text.charAt(i) === " ") { i += 1; }
				while (i < text.length && text.charAt(i) !== " ") { i += 1; }
				return i;
			}
			while (i > 0 && text.charAt(i - 1) === " ") { i -= 1; }
			while (i > 0 && text.charAt(i - 1) !== " ") { i -= 1; }
			return i;
		},
		rowEdge: edge,
		rowsAway: (from: TextPosition, forward: boolean, page: boolean): TextPosition => edge(from, forward),
	};
}

// "ab[cd>ef" is a selection of cd whose moving end is the later one, "ab<cd]ef" the earlier one, "ab|cd" a caret.
function parse(s: string): TextEditingValue {
	const bar = s.indexOf("|");
	if (bar >= 0) {
		return withSelection(editingValue(s.split("|").join("")), selected(bar, bar));
	}
	const later = s.indexOf("[");
	const first = later >= 0 ? later : s.indexOf("<");
	const second = s.indexOf(later >= 0 ? ">" : "]") - 1;
	const text = s.split("[").join("").split("<").join("").split(">").join("").split("]").join("");
	return withSelection(editingValue(text), later >= 0 ? selected(first, second) : selected(second, first));
}

function show(v: TextEditingValue): string {
	const { base, extent } = v.selection;
	const t = v.text;
	if (base === extent) { return t.slice(0, base) + "|" + t.slice(base, t.length); }
	const start = Math.min(base, extent);
	const end = Math.max(base, extent);
	return t.slice(0, start) + (base < extent ? "[" : "<") + t.slice(start, end) + (base < extent ? ">" : "]") + t.slice(end, t.length);
}

function after(s: string, action: EditAction, unit: EditUnit, forward: boolean): string {
	const c: EditCommand = { action, unit, forward };
	return show(applyEdit(parse(s), c, drawn()));
}

test "a caret moves and deletes by whole characters" {
	const family = "👨‍👩‍👧";
	assert after(`a${family}|b`, EditAction.Move, EditUnit.Character, false) === `a|${family}b`, "over a joined emoji, back";
	assert after(`a|${family}b`, EditAction.Move, EditUnit.Character, true) === `a${family}|b`, "and on";
	assert after(`a${family}|b`, EditAction.Delete, EditUnit.Character, false) === "a|b", "Backspace takes all of it";
	assert after("é|x", EditAction.Delete, EditUnit.Character, false) === "|x", "a letter with its mark is one character";
	assert after("|ab", EditAction.Delete, EditUnit.Character, false) === "|ab", "nothing before the start";
	assert after("ab|", EditAction.Delete, EditUnit.Character, true) === "ab|", "nothing after the end";
}

test "a move by character out of a selection stops at its edge, and a move by word goes on from its moving end" {
	assert after("a[bc>d", EditAction.Move, EditUnit.Character, false) === "a|bcd", "back to its start";
	assert after("a<bc]d", EditAction.Move, EditUnit.Character, true) === "abc|d", "on to its end";
	assert after("[one> two", EditAction.Move, EditUnit.Word, true) === "one two|", "from the moving end";
}

test "extending moves one end, turns round at the base and collapses on it" {
	assert after("ab|cd", EditAction.Extend, EditUnit.Character, true) === "ab[c>d", "begins at the caret";
	assert after("ab[c>d", EditAction.Extend, EditUnit.Character, false) === "ab|cd", "back to nothing";
	assert after("ab|cd", EditAction.Extend, EditUnit.Character, false) === "a<b]cd", "and past the base";
	assert after("one [two> x", EditAction.Extend, EditUnit.Document, false) === "<one ]two x", "to the start of the text";
}

test "macOS keeps a word selection from crossing its base, and only grows a line selection" {
	assert after("one [tw>o", EditAction.ExtendToBase, EditUnit.Word, false) === "one |two", "Shift+Option stops at the base";
	assert after("ab[cd>ef", EditAction.Expand, EditUnit.Document, false) === "<abcd]ef", "to the start, from the far end";
	assert after("ab[cd>ef", EditAction.Expand, EditUnit.Row, false) === "[abcd>ef", "Shift+Command moves the end on that side";
}

test "deleting a selection, a word and the rest of the row" {
	assert after("a[bc>d", EditAction.Delete, EditUnit.Word, true) === "a|d", "a selection goes, whatever the unit";
	assert after("one two|", EditAction.Delete, EditUnit.Word, false) === "one |", "a word back";
	assert after("one| two", EditAction.Delete, EditUnit.Word, true) === "one|", "a word on";
	assert after("one| two", EditAction.Delete, EditUnit.Row, false) === "| two", "to the row's start";
}

test "a paragraph ends at its line feed" {
	assert after("ab\nc|d\ne", EditAction.Move, EditUnit.Paragraph, false) === "ab\n|cd\ne", "back to its start";
	assert after("ab\n|cd\ne", EditAction.Move, EditUnit.Paragraph, false) === "|ab\ncd\ne", "then to the one before";
	assert after("ab\nc|d\ne", EditAction.Move, EditUnit.Paragraph, true) === "ab\ncd\n|e", "on to the next";
	assert after("ab|\ncd", EditAction.Move, EditUnit.Character, true) === "ab\n|cd", "a line feed is one character";
}

test "select all takes the text, and the input method keeps the keys while it composes" {
	assert after("a|b", EditAction.SelectAll, EditUnit.Document, true) === "[ab>", "all of it";
	const composing = composeText(parse("x|"), "ni", 2);
	const back: EditCommand = { action: EditAction.Delete, unit: EditUnit.Character, forward: false };
	assert applyEdit(composing, back, drawn()).text === "xni", "Backspace is not the field's";
}

test "typing replaces the selection, whichever end moves" {
	assert show(commitText(parse("a[bc>d"), "X")) === "aX|d", "selected forward";
	assert show(commitText(parse("a<bc]d"), "X")) === "aX|d", "selected backward";
	assert show(composeText(parse("<hello]"), "g", 1)) === "g|", "a composition replaces it too";
}

test "a Telex word composes in place and commits once" {
	let v = editingValue("chào ");
	for (const step of ["v", "vi", "vie", "viê", "viêt", "việt"]) { v = composeText(v, step, step.length); }
	assert show(v) === "chào việt|" && v.composing.start === 5 && v.composing.end === 9, show(v);
	assert show(commitText(v, "việt")) === "chào việt|", "a commit replaces the composition";
	assert show(composeText(editingValue("x"), "abc", 1)) === "xa|bc", "the preedit's own caret";
}

test "a limit counts what is replaced, and cuts between whole characters" {
	assert show(commitWithin(parse("ab|"), "cdé", 4)) === "abcd|", "cut";
	assert show(commitWithin(parse("abc|"), "👍", 4)) === "abc|", "an emoji that does not fit whole";
	assert show(commitWithin(parse("[abcd>"), "wxyz", 4)) === "wxyz|", "the selection makes room";
	assert show(commitWithin(parse("a[b>cd"), "👍", 4)) === "a[b>cd", "no room, so nothing changes";
}

test "an app's selection is kept inside the text" {
	const s = clampedSelection("abc", -2, 9);
	assert s.base === 0 && s.extent === 3, "both ends";
	const t = clampedSelection("abc", 2, 1);
	assert t.base === 2 && t.extent === 2, "an end before its start is a caret";
}
