import { EditAction, EditCommand, EditUnit } from "../../render/editKeys";
import { TerminalInput } from "./keys";

function going(unit: EditUnit, forward: boolean): EditCommand {
	return { action: EditAction.Move, unit, forward };
}

function erase(unit: EditUnit, forward: boolean): EditCommand {
	return { action: EditAction.Delete, unit, forward };
}

// readline's keys as Codex's prompt takes them (codex-rs/tui/src/bottom_pane/textarea.rs:221-420 @8b1e39721). Up and Down of
// a one-line field are the app's.
export function terminalEdit(input: TerminalInput, rows: boolean): EditCommand | null {
	const { ctrl, alt } = input;
	const control = ctrl && !alt;
	const meta = alt && !ctrl;
	const step = ctrl || alt ? EditUnit.Word : EditUnit.Character;
	return match (input.key) {
		"ArrowLeft" => going(step, false),
		"ArrowRight" => going(step, true),
		"ArrowUp" when rows => going(EditUnit.RowAway, false),
		"ArrowDown" when rows => going(EditUnit.RowAway, true),
		"Home" => going(EditUnit.Row, false),
		"End" => going(EditUnit.Row, true),
		"Backspace" => erase(step, false),
		"Delete" => erase(step, true),
		"b" when meta => going(EditUnit.Word, false),
		"f" when meta => going(EditUnit.Word, true),
		"b" when control => going(EditUnit.Character, false),
		"f" when control => going(EditUnit.Character, true),
		"a" when control => going(EditUnit.Row, false),
		"e" when control => going(EditUnit.Row, true),
		"d" when control => erase(EditUnit.Character, true),
		"w" when control => erase(EditUnit.Word, false),
		"u" when control => erase(EditUnit.Row, false),
		"k" when control => erase(EditUnit.Row, true),
		_ => null,
	};
}
