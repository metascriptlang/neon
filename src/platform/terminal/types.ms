import { NeonEvent } from "../../render/event";

export interface TerminalStyle {
	color: string;
	bg: string;
	bold: boolean;
	dim: boolean;
	italic: boolean;
	underline: boolean;
	hidden: boolean;
}

export interface TerminalEvent {
	name: string;
	handler: (e: NeonEvent) => void;
}

export function makeStyle(): TerminalStyle {
	return { color: "", bg: "", bold: false, dim: false, italic: false, underline: false, hidden: false };
}

export class PaintCache {
	width: int32;
	lines: string[];

	constructor(width: int32, lines: string[]) {
		this.width = width;
		this.lines = lines;
	}
}

export class TerminalNode {
	tag: string;
	text: string = "";
	isText: boolean = false;
	children: TerminalNode[] = [];
	attrs: Map<string, string>;
	events: TerminalEvent[] = [];
	parent: TerminalNode | null = null;
	freed: boolean = false;
	style: TerminalStyle;
	kind: string = "";
	focused: boolean = false;
	caret: int32 = -1;
	// The column Up and Down keep across a shorter row, -1 while neither is moving.
	goalColumn: int32 = -1;
	propValue: string | null = null;
	typed: string | null = null;
	dirty: boolean = true;
	cache: PaintCache | null = null;

	constructor(tag: string) {
		this.tag = tag;
		this.attrs = new Map<string, string>();
		this.style = makeStyle();
	}
}

export function createTerminalNode(tag: string): TerminalNode {
	return new TerminalNode(tag);
}

export function createTerminalTextNode(s: string): TerminalNode {
	const n = new TerminalNode("");
	n.text = s;
	n.isText = true;
	return n;
}

export function isTextInput(n: TerminalNode): boolean {
	return n.kind === "textinput" || n.kind === "multilinetextinput";
}

export function inputText(n: TerminalNode): string {
	if (n.propValue !== null) { return n.propValue as string; }
	if (n.typed !== null) { return n.typed as string; }
	const initial = n.attrs.get("defaultValue");
	return initial === null ? "" : initial;
}

export function isFocusable(n: TerminalNode): boolean {
	if (n.style.hidden || n.attrs.get("focusable") === "false") { return false; }
	if (n.kind === "pressable") { return true; }
	return isTextInput(n) && n.attrs.get("editable") !== "false";
}

export function markDirty(n: TerminalNode | null): void {
	let up = n;
	while (up !== null) {
		(up as TerminalNode).dirty = true;
		up = (up as TerminalNode).parent;
	}
}
