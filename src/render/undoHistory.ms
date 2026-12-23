import { TextEditingValue } from "./textEditing";

const STEP_MS = 500.0;

// Flutter's UndoHistory (widgets/undo_history.dart:92-240 @f101991): whole values, and what changes within half a second of
// a step's first change belongs to that step. A step undone is always there to redo, and its caret goes back to where the
// change began.
export class UndoHistory {
	private values: TextEditingValue[];
	private at: int32 = 0;
	private openedAt: number | null = null;

	constructor(first: TextEditingValue) { this.values = [first]; }

	record(before: TextEditingValue, after: TextEditingValue, now: number): void {
		if (this.openedAt !== null && now - (this.openedAt as number) < STEP_MS) {
			this.values[this.at] = after;
			return;
		}
		this.values.splice(this.at, this.values.length - this.at);
		this.values.push(before);
		this.values.push(after);
		this.at += 1;
		this.openedAt = now;
	}

	canUndo(): boolean { return this.at > 0; }
	canRedo(): boolean { return this.at < this.values.length - 1; }
	undo(): TextEditingValue | null { return this.step(-1); }
	redo(): TextEditingValue | null { return this.step(1); }

	private step(by: int32): TextEditingValue | null {
		const to = this.at + by;
		if (to < 0 || to >= this.values.length) { return null; }
		this.at = to;
		this.openedAt = null;
		return this.values[to];
	}
}
