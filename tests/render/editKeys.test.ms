import { neonEvent } from "../../src/render/event";
import { TargetPlatform } from "../../src/scroll/platform";
import { editCommand, EditAction } from "../../src/render/editKeys";

const KINDS = [EditAction.SelectAll, EditAction.Copy, EditAction.Cut, EditAction.Paste, EditAction.Undo, EditAction.Redo];

function says(platform: TargetPlatform, chord: string): string {
	const parts = chord.split("+");
	const e = neonEvent("keydown");
	e.key = parts[parts.length - 1];
	e.shiftKey = parts.indexOf("shift") >= 0;
	e.ctrlKey = parts.indexOf("ctrl") >= 0;
	e.altKey = parts.indexOf("alt") >= 0;
	e.metaKey = parts.indexOf("cmd") >= 0;
	const c = editCommand(platform, e);
	if (c === null) { return "-"; }
	if (KINDS.indexOf(c.action) >= 0) { return c.action.toString(); }
	return `${c.action.toString()} ${c.unit.toString()} ${c.forward ? "on" : "back"}`;
}

function wrongIn(platform: TargetPlatform, table: string[]): string {
	const wrong: string[] = [];
	for (const row of table) {
		const at = row.indexOf(":");
		const got = says(platform, row.slice(0, at).trim());
		const want = row.slice(at + 1).trim();
		if (got !== want) { wrong.push(`${row.slice(0, at).trim()} is ${got}, not ${want}`); }
	}
	return wrong.join("; ");
}

const EVERYWHERE = [
	"ArrowLeft: Move Character back",
	"shift+ArrowRight: Extend Character on",
	"ArrowUp: Move RowAway back",
	"shift+ArrowDown: Extend RowAway on",
	"Backspace: Delete Character back",
	"shift+Backspace: Delete Character back",
	"Delete: Delete Character on",
	"Enter: -",
	"q: -",
	"shift+Q: -",
];

test "macOS moves by word with Option and by line with Command" {
	assert wrongIn(TargetPlatform.MacOS, EVERYWHERE) === "", wrongIn(TargetPlatform.MacOS, EVERYWHERE);
	const wrong = wrongIn(TargetPlatform.MacOS, [
		"alt+ArrowLeft: Move Word back",
		"shift+alt+ArrowRight: ExtendToBase Word on",
		"cmd+ArrowLeft: Move Row back",
		"shift+cmd+ArrowRight: Expand Row on",
		"cmd+ArrowUp: Move Document back",
		"shift+cmd+ArrowDown: Expand Document on",
		"alt+ArrowUp: Move Row back",
		"shift+alt+ArrowDown: ExtendToBase Paragraph on",
		"alt+Backspace: Delete Word back",
		"cmd+Backspace: Delete Row back",
		"alt+Delete: Delete Word on",
		"shift+Delete: Delete Character on",
		"shift+Home: Expand Document back",
		"Home: -",
		"ctrl+ArrowLeft: -",
	]);
	assert wrong === "", wrong;
}

test "macOS edits with Command, and keeps Control for its own line keys" {
	const wrong = wrongIn(TargetPlatform.MacOS, [
		"cmd+a: SelectAll",
		"cmd+c: Copy",
		"cmd+x: Cut",
		"cmd+v: Paste",
		"cmd+z: Undo",
		"shift+cmd+Z: Redo",
		"cmd+y: -",
		"ctrl+c: -",
		"ctrl+z: -",
		"ctrl+a: Move Row back",
		"ctrl+e: Move Row on",
		"ctrl+f: Move Character on",
		"ctrl+n: Move RowAway on",
		"ctrl+d: Delete Character on",
	]);
	assert wrong === "", wrong;
}

test "Windows and Linux move by word with Control and by line with Home and End" {
	for (const platform of [TargetPlatform.Windows, TargetPlatform.Linux]) {
		assert wrongIn(platform, EVERYWHERE) === "", wrongIn(platform, EVERYWHERE);
		const wrong = wrongIn(platform, [
			"ctrl+ArrowLeft: Move Word back",
			"shift+ctrl+ArrowRight: Extend Word on",
			"ctrl+ArrowDown: Move Paragraph on",
			"Home: Move Row back",
			"shift+End: Extend Row on",
			"ctrl+Home: Move Document back",
			"shift+ctrl+End: Extend Document on",
			"PageDown: Move Page on",
			"shift+PageUp: Extend Page back",
			"ctrl+Backspace: Delete Word back",
			"ctrl+Delete: Delete Word on",
		]);
		assert wrong === "", wrong;
	}
}

test "Windows and Linux edit with Control and with the older Insert and Delete keys" {
	for (const platform of [TargetPlatform.Windows, TargetPlatform.Linux]) {
		const wrong = wrongIn(platform, [
			"ctrl+a: SelectAll",
			"ctrl+c: Copy",
			"ctrl+x: Cut",
			"ctrl+v: Paste",
			"ctrl+z: Undo",
			"shift+ctrl+Z: Redo",
			"ctrl+y: Redo",
			"ctrl+Insert: Copy",
			"shift+Insert: Paste",
			"shift+Delete: Cut",
			"cmd+c: -",
			"alt+ctrl+a: -",
			"ctrl+k: -",
		]);
		assert wrong === "", wrong;
	}
}

test "a layout with no Latin letters edits with the same places on the board" {
	const e = neonEvent("keydown");
	e.key = "я";
	e.code = "KeyZ";
	e.ctrlKey = true;
	const c = editCommand(TargetPlatform.Windows, e);
	assert c !== null && c.action === EditAction.Undo, "Ctrl and the key at Z on a Russian board undoes";
	e.key = "w";
	e.code = "KeyZ";
	assert editCommand(TargetPlatform.Windows, e) === null, "a Latin layout goes by its own letter, not by place";
}
