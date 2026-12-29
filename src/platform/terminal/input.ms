import { flush } from "../../core/runtime";
import { int32From } from "../../render/int32From";
import { NeonEvent, neonEvent } from "../../render/event";
import { fireTerminalEventWith } from "./host";
import { EditAction, EditUnit } from "../../render/editKeys";
import {
	applyEdit, caretAt, characterBeyond, commitWithin, DrawnText, editingValue, lineFeeds, oneLine, paragraphStart, position,
	TextEditingValue, TextPosition, withSelection,
} from "../../render/textEditing";
import { wordBeyond } from "../../render/textWords";
import { terminalEdit } from "./editKeys";
import { TerminalInput } from "./keys";
import { cells } from "./paint";
import { TerminalNode, inputText, isFocusable, isTextInput, markDirty } from "./types";

const PRIMARY_BUTTON = 1;

function keyCode(key: string): string {
	if (key.length === 1) {
		const c = key.charCodeAt(0);
		if (c >= "a".code && c <= "z".code) { return "Key" + key.toUpperCase(); }
		if (c >= "A".code && c <= "Z".code) { return "Key" + key; }
		if (c >= "0".code && c <= "9".code) { return "Digit" + key; }
		if (c === " ".code) { return "Space"; }
		return "";
	}
	return key;
}

function lineEnd(s: string, at: int32): int32 {
	const end = s.indexOf("\n", at) as int32;
	return end < 0 ? s.length : end;
}

function maxLengthOf(node: TerminalNode): int32 {
	const limit = node.attrs.get("maxLength");
	if (limit === null) { return -1; }
	const n = int32From(limit);
	return n !== null && n >= 0 ? n : -1;
}

// The place in the row above or below that is nearest to a column of cells, or the text's end past its last row.
function rowAway(s: string, at: int32, column: int32, forward: boolean): int32 {
	const start = paragraphStart(s, at);
	const end = lineEnd(s, at);
	if (forward ? end === s.length : start === 0) { return forward ? s.length : 0; }
	const line = forward ? end + 1 : paragraphStart(s, start - 1);
	const stop = lineEnd(s, line);
	let found = line;
	while (found < stop) {
		const next = characterBeyond(s, found, true);
		if (cells(s.slice(line, next)) > column) { break; }
		found = next;
	}
	return found;
}

// Where keys, pastes and clicks land in the tree: focus traversal, a Pressable's press, a TextInput's edits. It
// follows the Nim Neon terminal platform (`~/projects/neon/src/platform/terminal/render.nim` handleClick, a
// press on the clickable under the cell) and delivers the same event names the other hosts do (onKeyDown,
// onKeyPress, onChangeText, onSelectionChange, onSubmitEditing, onFocus, onBlur, onPress).
export class InputRouter {
	focused: TerminalNode | null = null;
	hit: ((x: int32, y: int32) => TerminalNode | null) | null = null;
	private root: TerminalNode;
	private changed: () => void;
	private interrupt: () => void;
	private now: () => number;

	constructor(root: TerminalNode, changed: () => void, interrupt: () => void, now: () => number) {
		this.root = root;
		this.changed = changed;
		this.interrupt = interrupt;
		this.now = now;
	}

	focusNode(node: TerminalNode | null): void {
		const old = this.focused;
		if (old === node) { return; }
		this.focused = node;
		markDirty(old);
		markDirty(node);
		if (old !== null) {
			old.focused = false;
			if (isTextInput(old as TerminalNode) && !(old as TerminalNode).freed) { this.fire(old as TerminalNode, "onBlur", "blur"); }
		}
		if (node !== null) {
			node.focused = true;
			if (isTextInput(node)) { this.fire(node, "onFocus", "focus"); }
		}
		this.changed();
	}

	handle(input: TerminalInput): void {
		this.dropDetached();
		if (input.kind === "key") {
			if (input.ctrl && !input.alt && input.key === "c") {
				this.interrupt();
				return;
			}
			this.key(input);
		} else if (input.kind === "paste") {
			this.paste(input.text);
		} else if (input.kind === "mouse") {
			this.mouse(input);
		}
		flush();
	}

	private dropDetached(): void {
		const node = this.focused;
		if (node === null) { return; }
		let up: TerminalNode | null = node;
		while (up !== null && up !== this.root) { up = (up as TerminalNode).parent; }
		if (up === null || (node as TerminalNode).freed) {
			(node as TerminalNode).focused = false;
			this.focused = null;
		}
	}

	private fire(node: TerminalNode, name: string, type: string, value: string = ""): NeonEvent {
		const ev = neonEvent(type);
		ev.timeStamp = this.now();
		ev.value = value;
		fireTerminalEventWith(node, name, ev);
		return ev;
	}

	private keyEvent(type: string, input: TerminalInput): NeonEvent {
		const ev = neonEvent(type);
		ev.timeStamp = this.now();
		ev.key = input.key;
		ev.code = keyCode(input.key);
		ev.text = input.text;
		ev.ctrlKey = input.ctrl;
		ev.altKey = input.alt;
		ev.shiftKey = input.shift;
		return ev;
	}

	private focusables(): TerminalNode[] {
		const found: TerminalNode[] = [];
		const walk = (node: TerminalNode): void => {
			if (node.style.hidden) { return; }
			if (isFocusable(node)) { found.push(node); }
			for (const child of node.children) { walk(child); }
		};
		walk(this.root);
		return found;
	}

	private move(step: int32): void {
		const all = this.focusables();
		if (all.length === 0) { return; }
		let at = -1;
		for (let i = 0; i < all.length; i += 1) {
			if (all[i] === this.focused) { at = i; }
		}
		const next = at < 0 ? (step > 0 ? 0 : all.length - 1) : (at + step + all.length) % all.length;
		this.focusNode(all[next]);
	}

	private key(input: TerminalInput): void {
		const target = this.focused;
		if (target !== null) {
			const down = this.keyEvent("keydown", input);
			fireTerminalEventWith(target as TerminalNode, "onKeyDown", down);
			if (down.propagationStopped || down.defaultPrevented) { return; }
			if (isTextInput(target as TerminalNode)) {
				const press = this.keyEvent("keypress", input);
				fireTerminalEventWith(target as TerminalNode, "onKeyPress", press);
				if (press.propagationStopped) { return; }
			}
		}
		if (input.key === "Tab" && !input.ctrl && !input.alt) {
			this.move(input.shift ? -1 : 1);
			return;
		}
		if (target === null) { return; }
		const node = target as TerminalNode;
		if (node.kind === "pressable") {
			if ((input.key === "Enter" || input.key === " ") && !input.ctrl && !input.alt) { this.press(node); }
			return;
		}
		this.edit(node, input);
	}

	private press(node: TerminalNode): void {
		this.fire(node, "onPress", "click");
	}

	private mouse(input: TerminalInput): void {
		if (input.button !== PRIMARY_BUTTON || !input.pressed) { return; }
		const hit = this.hit;
		if (hit === null) { return; }
		const node = (hit as (x: int32, y: int32) => TerminalNode | null)(input.x, input.y);
		if (node === null) { return; }
		this.focusNode(node);
		if ((node as TerminalNode).kind === "pressable") { this.press(node as TerminalNode); }
	}

	private paste(text: string): void {
		const node = this.focused;
		if (node === null || !isTextInput(node as TerminalNode)) { return; }
		this.insert(node as TerminalNode, text);
	}

	private caretOf(node: TerminalNode, text: string): int32 {
		return node.caret < 0 || node.caret > text.length ? text.length : node.caret;
	}

	private valueOf(node: TerminalNode): TextEditingValue {
		const text = inputText(node);
		return withSelection(editingValue(text), caretAt(position(this.caretOf(node, text))));
	}

	private insert(node: TerminalNode, typed: string): void {
		if (node.attrs.get("editable") === "false") { return; }
		node.goalColumn = -1;
		const next = commitWithin(this.valueOf(node), node.kind === "multilinetextinput" ? lineFeeds(typed) : oneLine(typed), maxLengthOf(node));
		this.apply(node, next.text, next.selection.extent);
	}

	private drawnOf(node: TerminalNode, text: string): DrawnText {
		const rows = node.kind === "multilinetextinput";
		return {
			wordBeyond: node.attrs.get("secureTextEntry") === "true"
				? (s: string, from: int32, forward: boolean): int32 => (forward ? s.length : 0)
				: wordBeyond,
			rowEdge: (from: TextPosition, forward: boolean): TextPosition => {
				if (!rows) { return position(forward ? text.length : 0); }
				return position(forward ? lineEnd(text, from.offset) : paragraphStart(text, from.offset));
			},
			rowsAway: (from: TextPosition, forward: boolean, page: boolean): TextPosition => {
				if (node.goalColumn < 0) { node.goalColumn = cells(text.slice(paragraphStart(text, from.offset), from.offset)); }
				return position(rowAway(text, from.offset, node.goalColumn, forward));
			},
		};
	}

	private apply(node: TerminalNode, text: string, caret: int32): void {
		const before = inputText(node);
		const moved = caret !== this.caretOf(node, before);
		node.caret = caret;
		markDirty(node);
		if (text !== before) {
			if (node.propValue === null) { node.typed = text; }
			this.changed();
			this.fire(node, "onChangeText", "changetext", text);
		} else if (moved) {
			this.changed();
		}
		if (text !== before || moved) {
			const selection = neonEvent("selectionchange");
			selection.timeStamp = this.now();
			selection.value = `${caret},${caret}`;
			fireTerminalEventWith(node, "onSelectionChange", selection);
		}
	}

	private edit(node: TerminalNode, input: TerminalInput): void {
		const rows = node.kind === "multilinetextinput";
		const command = terminalEdit(input, rows);
		if (command !== null) {
			if (command.action === EditAction.Delete && node.attrs.get("editable") === "false") { return; }
			if (command.unit !== EditUnit.RowAway) { node.goalColumn = -1; }
			const v = this.valueOf(node);
			const next = applyEdit(v, command, this.drawnOf(node, v.text));
			this.apply(node, next.text, next.selection.extent);
			return;
		}
		if (input.alt || input.ctrl) { return; }
		if (input.key !== "Enter") {
			if (input.text !== "") { this.insert(node, input.text); }
			return;
		}
		if (rows) {
			this.insert(node, "\n");
			return;
		}
		this.fire(node, "onSubmitEditing", "submitediting", inputText(node));
		if (node.attrs.get("blurOnSubmit") === "true") { this.focusNode(null); }
	}
}
