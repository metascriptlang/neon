import { NeonEvent } from "./event";
import { TargetPlatform } from "../scroll/platform";

export enum EditUnit {
	Character,
	Word,
	Row,
	RowAway,
	Page,
	Paragraph,
	Document,
}

export enum EditAction {
	Move,
	Extend,
	// Extends, but stops at the base instead of crossing it.
	ExtendToBase,
	// Moves whichever end lies that way, so the selection only grows.
	Expand,
	Delete,
	SelectAll,
	Copy,
	Cut,
	Paste,
	Undo,
	Redo,
}

export interface EditCommand {
	action: EditAction;
	unit: EditUnit;
	forward: boolean;
}

function edit(
	action: EditAction,
	unit: EditUnit,
	forward: boolean,
): EditCommand {
	return { action, unit, forward };
}

function whole(action: EditAction): EditCommand {
	return edit(action, EditUnit.Document, true);
}

interface Chord {
	key: string;
	shift: boolean;
	ctrl: boolean;
	alt: boolean;
	meta: boolean;
}

// The letter a chord names: what the key types, or its place on the board when the layout types no Latin letter.
function chordKey(e: NeonEvent): string {
	if (e.key.length !== 1) { return e.key; }
	const typed = e.key.toLowerCase();
	const latin = typed >= "a" && typed <= "z";
	return !latin && e.code.length === 4 && e.code.startsWith("Key")
		? e.code.slice(3, 4).toLowerCase()
		: typed;
}

function appleUnit(c: Chord): EditUnit {
	return c.meta ? EditUnit.Row : c.alt ? EditUnit.Word : EditUnit.Character;
}

function appleArrow(c: Chord, forward: boolean, along: boolean): EditCommand | null {
	if (c.ctrl || (c.alt && c.meta)) { return null; }
	if (along) {
		if (c.meta) {
			return edit(c.shift ? EditAction.Expand : EditAction.Move, EditUnit.Row, forward);
		}
		if (c.alt) {
			return edit(c.shift ? EditAction.ExtendToBase : EditAction.Move, EditUnit.Word, forward);
		}
		return edit(c.shift ? EditAction.Extend : EditAction.Move, EditUnit.Character, forward);
	}
	if (c.meta) {
		return edit(c.shift ? EditAction.Expand : EditAction.Move, EditUnit.Document, forward);
	}
	if (c.alt) {
		return c.shift
			? edit(EditAction.ExtendToBase, EditUnit.Paragraph, forward)
			: edit(EditAction.Move, EditUnit.Row, forward);
	}
	return edit(c.shift ? EditAction.Extend : EditAction.Move, EditUnit.RowAway, forward);
}

// Flutter's _macShortcuts (widgets/default_text_editing_shortcuts.dart:590-745 @f101991).
function appleCommand(c: Chord): EditCommand | null {
	const plain = !c.ctrl && !c.alt && !c.meta;
	const command = c.meta && !c.ctrl && !c.alt;
	const control = c.ctrl && !c.meta && !c.alt && !c.shift;
	return match (c.key) {
		"Backspace" when !c.ctrl && !(c.alt && c.meta) => edit(EditAction.Delete, appleUnit(c), false),
		"Delete" when !c.ctrl && !(c.alt && c.meta) => edit(EditAction.Delete, appleUnit(c), true),
		"ArrowLeft" => appleArrow(c, false, true),
		"ArrowRight" => appleArrow(c, true, true),
		"ArrowUp" => appleArrow(c, false, false),
		"ArrowDown" => appleArrow(c, true, false),
		"Home" when plain && c.shift => edit(EditAction.Expand, EditUnit.Document, false),
		"End" when plain && c.shift => edit(EditAction.Expand, EditUnit.Document, true),
		"PageUp" when plain && c.shift => edit(EditAction.Extend, EditUnit.Page, false),
		"PageDown" when plain && c.shift => edit(EditAction.Extend, EditUnit.Page, true),
		"x" when command && !c.shift => whole(EditAction.Cut),
		"c" when command && !c.shift => whole(EditAction.Copy),
		"v" when command && !c.shift => whole(EditAction.Paste),
		"a" when command && !c.shift => whole(EditAction.SelectAll),
		"z" when command => whole(c.shift ? EditAction.Redo : EditAction.Undo),
		"a" when control => edit(EditAction.Move, EditUnit.Row, false),
		"e" when control => edit(EditAction.Move, EditUnit.Row, true),
		"b" when control => edit(EditAction.Move, EditUnit.Character, false),
		"f" when control => edit(EditAction.Move, EditUnit.Character, true),
		"p" when control => edit(EditAction.Move, EditUnit.RowAway, false),
		"n" when control => edit(EditAction.Move, EditUnit.RowAway, true),
		"h" when control => edit(EditAction.Delete, EditUnit.Character, false),
		"d" when control => edit(EditAction.Delete, EditUnit.Character, true),
		_ => null,
	};
}

function otherUnit(c: Chord): EditUnit {
	return c.ctrl ? EditUnit.Word : c.alt ? EditUnit.Row : EditUnit.Character;
}

function otherMove(c: Chord, unit: EditUnit, forward: boolean): EditCommand {
	return edit(c.shift ? EditAction.Extend : EditAction.Move, unit, forward);
}

function otherVertical(c: Chord, forward: boolean): EditCommand {
	return otherMove(
		c,
		c.ctrl ? EditUnit.Paragraph : c.alt ? EditUnit.Document : EditUnit.RowAway,
		forward,
	);
}

// Flutter's _commonShortcuts, _clipboardShortcuts and _windowsShortcuts (default_text_editing_shortcuts.dart:172-356,775-842
// @f101991), with Ctrl+Y for redo and Ctrl+Up and Ctrl+Down for a paragraph, which Windows' own text fields and GTK's take.
function otherCommand(c: Chord): EditCommand | null {
	if (c.meta || (c.ctrl && c.alt)) { return null; }
	const plain = !c.ctrl && !c.alt;
	const control = c.ctrl && !c.shift;
	return match (c.key) {
		"Backspace" => edit(EditAction.Delete, otherUnit(c), false),
		"Delete" when plain && c.shift => whole(EditAction.Cut),
		"Delete" => edit(EditAction.Delete, otherUnit(c), true),
		"Insert" when control => whole(EditAction.Copy),
		"Insert" when plain && c.shift => whole(EditAction.Paste),
		"ArrowLeft" => otherMove(c, otherUnit(c), false),
		"ArrowRight" => otherMove(c, otherUnit(c), true),
		"ArrowUp" => otherVertical(c, false),
		"ArrowDown" => otherVertical(c, true),
		"Home" when !c.alt => otherMove(c, c.ctrl ? EditUnit.Document : EditUnit.Row, false),
		"End" when !c.alt => otherMove(c, c.ctrl ? EditUnit.Document : EditUnit.Row, true),
		"PageUp" when plain => otherMove(c, EditUnit.Page, false),
		"PageDown" when plain => otherMove(c, EditUnit.Page, true),
		"x" when control => whole(EditAction.Cut),
		"c" when control => whole(EditAction.Copy),
		"v" when control => whole(EditAction.Paste),
		"a" when control => whole(EditAction.SelectAll),
		"y" when control => whole(EditAction.Redo),
		"z" when c.ctrl => whole(c.shift ? EditAction.Redo : EditAction.Undo),
		_ => null,
	};
}

// What a key asks of a text field on this platform; null when the field leaves it alone.
export function editCommand(
	platform: TargetPlatform,
	e: NeonEvent,
): EditCommand | null {
	const c: Chord = {
		key: chordKey(e),
		shift: e.shiftKey,
		ctrl: e.ctrlKey,
		alt: e.altKey,
		meta: e.metaKey,
	};
	return match (platform) {
		TargetPlatform.MacOS | TargetPlatform.IOS => appleCommand(c),
		TargetPlatform.Windows | TargetPlatform.Linux | TargetPlatform.Android => otherCommand(c),
	};
}
