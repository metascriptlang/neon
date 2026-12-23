import { caretAt, commitText, editingValue, position, TextEditingValue, withSelection } from "../../src/render/textEditing";
import { UndoHistory } from "../../src/render/undoHistory";

function show(v: TextEditingValue | null): string {
	return v === null ? "-" : `${(v as TextEditingValue).text}@${(v as TextEditingValue).selection.extent}`;
}

// Types each text at its time and gives the last value.
function type(h: UndoHistory, from: TextEditingValue, texts: string[], times: number[]): TextEditingValue {
	let v = from;
	for (let i = 0; i < texts.length; i += 1) {
		const next = commitText(v, texts[i]);
		h.record(v, next, times[i]);
		v = next;
	}
	return v;
}

test "typing within half a second is one step, and a pause begins another" {
	const h = new UndoHistory(editingValue(""));
	const _typed = type(h, editingValue(""), ["a", "b", "c", "d"], [0.0, 100.0, 499.0, 501.0]);
	assert show(h.undo()) === "abc@3", "the step after the pause goes first";
	assert show(h.undo()) === "@0", "then the first three together";
	assert show(h.undo()) === "-", "nothing before the first value";
	assert show(h.redo()) === "abc@3" && show(h.redo()) === "abcd@4", "and both come back";
	assert show(h.redo()) === "-", "nothing after the last";
}

test "an undo right after typing can be redone" {
	const h = new UndoHistory(editingValue("x"));
	const _typed = type(h, editingValue("x"), ["y"], [0.0]);
	assert show(h.undo()) === "x@1" && show(h.redo()) === "xy@2", "the last letters are not lost";
}

test "a change after an undo drops what was undone" {
	const h = new UndoHistory(editingValue(""));
	const v = type(h, editingValue(""), ["a", "b"], [0.0, 1000.0]);
	assert show(v) === "ab@2" && show(h.undo()) === "a@1", "one step back";
	const _typed = type(h, editingValue("a"), ["c"], [1100.0]);
	assert show(h.redo()) === "-", "b is gone";
	assert show(h.undo()) === "a@1", "and the new step undoes to where it began";
}

test "an undo puts the caret where the change began" {
	const h = new UndoHistory(editingValue("abc"));
	const start = withSelection(editingValue("abc"), caretAt(position(0)));
	const _typed = type(h, start, ["X"], [0.0]);
	assert show(h.undo()) === "abc@0", "at the start, where X was typed";
}
