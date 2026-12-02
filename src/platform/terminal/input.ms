import { flush } from "../../core/runtime";
import { NeonEvent, neonEvent } from "../../render/event";
import { fireTerminalEventWith } from "./host";
import { TerminalInput } from "./keys";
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

function isLowSurrogate(unit: int32): boolean {
	return unit >= 0xdc00 && unit <= 0xdfff;
}

function previousBoundary(s: string, at: int32): int32 {
	if (at <= 0) { return 0; }
	return at >= 2 && isLowSurrogate(s.charCodeAt(at - 1)) ? at - 2 : at - 1;
}

function nextBoundary(s: string, at: int32): int32 {
	if (at >= s.length) { return s.length; }
	const unit = s.charCodeAt(at);
	return unit >= 0xd800 && unit <= 0xdbff && at + 1 < s.length ? at + 2 : at + 1;
}

function lineStart(s: string, at: int32): int32 {
	let i = at;
	while (i > 0 && s.charCodeAt(i - 1) !== "\n".code) { i -= 1; }
	return i;
}

function lineEnd(s: string, at: int32): int32 {
	let i = at;
	while (i < s.length && s.charCodeAt(i) !== "\n".code) { i += 1; }
	return i;
}

function withoutNewlines(s: string): string {
	return s.split("\r\n").join(" ").split("\n").join(" ").split("\r").join(" ");
}

function maxLengthOf(node: TerminalNode): int32 {
	const limit = node.attrs.get("maxLength");
	if (limit === null) { return -1; }
	const n = parseInt(limit) as int32;
	return n >= 0 ? n : -1;
}

function fit(s: string, room: int32): string {
	if (room < 0 || s.length <= room) { return s; }
	let end = 0;
	while (end < s.length) {
		const next = nextBoundary(s, end);
		if (next > room) { break; }
		end = next;
	}
	return s.slice(0, end);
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
			if (down.propagationStopped) { return; }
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

	private insert(node: TerminalNode, typed: string): void {
		const text = inputText(node);
		const caret = this.caretOf(node, text);
		const room = maxLengthOf(node) < 0 ? -1 : Math.max(maxLengthOf(node) - text.length, 0) as int32;
		const add = fit(node.kind === "multilinetextinput" ? typed : withoutNewlines(typed), room);
		if (add === "") { return; }
		this.apply(node, text.slice(0, caret) + add + text.slice(caret, text.length), caret + add.length);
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
		const text = inputText(node);
		const caret = this.caretOf(node, text);
		const multiline = node.kind === "multilinetextinput";
		if (input.alt) { return; }
		if (input.ctrl) {
			if (input.key === "a") { this.apply(node, text, multiline ? lineStart(text, caret) : 0); }
			else if (input.key === "e") { this.apply(node, text, multiline ? lineEnd(text, caret) : text.length); }
			else if (input.key === "u") {
				const from = multiline ? lineStart(text, caret) : 0;
				this.apply(node, text.slice(0, from) + text.slice(caret, text.length), from);
			} else if (input.key === "k") {
				const to = multiline ? lineEnd(text, caret) : text.length;
				this.apply(node, text.slice(0, caret) + text.slice(to, text.length), caret);
			}
			return;
		}
		match (input.key) {
			"Enter" => {
				if (multiline) {
					this.insert(node, "\n");
					return;
				}
				this.fire(node, "onSubmitEditing", "submitediting", text);
				if (node.attrs.get("blurOnSubmit") === "true") { this.focusNode(null); }
			},
			"Backspace" => {
				const from = previousBoundary(text, caret);
				if (from < caret) { this.apply(node, text.slice(0, from) + text.slice(caret, text.length), from); }
			},
			"Delete" => {
				const to = nextBoundary(text, caret);
				if (to > caret) { this.apply(node, text.slice(0, caret) + text.slice(to, text.length), caret); }
			},
			"ArrowLeft" => { this.apply(node, text, previousBoundary(text, caret)); },
			"ArrowRight" => { this.apply(node, text, nextBoundary(text, caret)); },
			"Home" => { this.apply(node, text, multiline ? lineStart(text, caret) : 0); },
			"End" => { this.apply(node, text, multiline ? lineEnd(text, caret) : text.length); },
			_ => {
				if (input.text !== "") { this.insert(node, input.text); }
			},
		};
	}
}
