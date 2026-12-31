// What each prop of a tag writes into the host attribute it names; the element macro calls these by the prop's own name.
import { Host, HostNode } from "../render/hostTypes";
import { NeonEvent } from "../render/event";
import { ViewHandle } from "../render/viewHandle";
import { applyRef } from "../render/bind";
import { onCleanup } from "../core/cleanup";
import { visibleContentAttr } from "../render/visibleContent";

export type AccessibilityRole = "none" | "button" | "link" | "search" | "image" | "text" | "header" | "switch" | "checkbox" | "adjustable" | "progressbar" | "summary" | "alert" | "radio" | "radiogroup" | "tab" | "tablist" | "togglebutton" | "combobox" | "menu" | "menuitem";

export type Role =
	| "alert"
	| "alertdialog"
	| "application"
	| "article"
	| "banner"
	| "button"
	| "cell"
	| "checkbox"
	| "columnheader"
	| "combobox"
	| "complementary"
	| "contentinfo"
	| "definition"
	| "dialog"
	| "directory"
	| "document"
	| "feed"
	| "figure"
	| "form"
	| "grid"
	| "group"
	| "heading"
	| "img"
	| "link"
	| "list"
	| "listitem"
	| "log"
	| "main"
	| "marquee"
	| "math"
	| "menu"
	| "menubar"
	| "menuitem"
	| "meter"
	| "navigation"
	| "none"
	| "note"
	| "option"
	| "presentation"
	| "progressbar"
	| "radio"
	| "radiogroup"
	| "region"
	| "row"
	| "rowgroup"
	| "rowheader"
	| "scrollbar"
	| "searchbox"
	| "separator"
	| "slider"
	| "spinbutton"
	| "status"
	| "summary"
	| "switch"
	| "tab"
	| "table"
	| "tablist"
	| "tabpanel"
	| "term"
	| "timer"
	| "toolbar"
	| "tooltip"
	| "tree"
	| "treegrid"
	| "treeitem";

export type AccessibilityLiveRegion = "none" | "polite" | "assertive";
export type ImportantForAccessibility = "auto" | "yes" | "no" | "no-hide-descendants";

export interface AccessibilityValue {
	min?: number | null;
	max?: number | null;
	now?: number | null;
	text?: string | null;
}

export interface AccessibilityAction {
	name: string;
	label?: string | null;
}

// Parked on ~/metascript/.inbox/compiler/2026-10-21-boolean-or-string-literal-union-compares-wrong-on-c.md: React Native's `checked?: boolean | "mixed"` joins these fields once that card is fixed.
export interface AccessibilityState {
	disabled?: boolean | null;
	selected?: boolean | null;
	busy?: boolean | null;
	expanded?: boolean | null;
}

// Where the IME candidate window goes, in the component's own layout points.
export interface ImeRect {
	x: number;
	y: number;
	width: number;
	height: number;
}

export type KeyboardType = "default" | "numeric" | "number-pad" | "decimal-pad" | "email-address" | "phone-pad" | "url";
export type ReturnKeyType = "done" | "go" | "next" | "search" | "send";
export type AutoCapitalize = "none" | "sentences" | "words" | "characters";

// RN TextInput selection: character offsets, end exclusive; start === end is a caret.
export interface TextSelection {
	start: number;
	end?: number | null;
}

// RN PressableAndroidRippleConfig; a no-op off Android.
export interface AndroidRipple {
	color?: string | null;
	borderless?: boolean | null;
	radius?: number | null;
	foreground?: boolean | null;
	attribute?: string | null;
}

export type EllipsizeMode = "head" | "middle" | "tail" | "clip";

export interface MaintainVisibleContentPosition {
	minIndexForVisible: number;
	autoscrollToTopThreshold?: number | null;
}

export type KeyboardDismissMode = "none" | "on-drag" | "interactive";
export type KeyboardShouldPersistTaps = "never" | "always" | "handled";

export interface ImageSource {
	uri: string;
}

export type ImageResizeMode = "cover" | "contain" | "stretch" | "center" | "repeat";

function stateToken(out: string, on: boolean | null, token: string): string {
	if (on !== true) { return out; }
	return out === "" ? token : out + "," + token;
}

export function accessibilityStateTokens(state: AccessibilityState): string {
	let out = stateToken("", state.selected, "selected");
	out = stateToken(out, state.disabled, "disabled");
	out = stateToken(out, state.busy, "busy");
	out = stateToken(out, state.expanded, "expanded");
	out = stateToken(out, state.expanded === false, "collapsed");
	return out;
}

function numberField(n: number | null): string {
	return n === null ? "" : Math.round(n as number).toString();
}

// "min,max,now,text": the numbers rounded and empty when absent, the text last so its commas stay its own.
export function accessibilityValueText(v: AccessibilityValue): string {
	return numberField(v.min) + "," + numberField(v.max) + "," + numberField(v.now) + "," + (v.text ?? "");
}

// RN View.js splits aria-labelledby on /\s*,\s*/ into the id list the host reads: ids joined by ",".
export function labelledByIds(ids: string): string {
	const out: string[] = [];
	for (const id of ids.split(",")) { out.push(id.trim()); }
	return out.join(",");
}

// One action per line, "name" or "name\tlabel"; a name or label holding either separator is refused.
export function accessibilityActionsText(actions: AccessibilityAction[]): string {
	const lines: string[] = [];
	for (const a of actions) {
		const label = a.label ?? "";
		if (a.name.includes("\n") || a.name.includes("\t") || label.includes("\n") || label.includes("\t")) {
			throw new Error(`accessibilityActions: name and label cannot hold a tab or a newline (${a.name})`);
		}
		lines.push(label === "" ? a.name : a.name + "\t" + label);
	}
	return lines.join("\n");
}

export function cellDigits(widths: uint8[]): string {
	const digits: string[] = [];
	for (const w of widths) {
		if (w > 2) { throw new Error(`cellWidths: a grid cell is 1 or 2 wide and 0 after its first byte, not ${w}`); }
		digits.push(w.toString());
	}
	return digits.join("");
}

function flag(on: boolean): string { return on ? "true" : "false"; }

export function accessible(on: boolean): string { return flag(on); }
export function accessibilityLabel(sink text: string): string { return text; }
export function accessibilityHint(sink text: string): string { return text; }
export function nativeID(sink id: string): string { return id; }
export function accessibilityRole(sink role: AccessibilityRole): string { return role; }
export function role(sink of: Role): string { return of; }
export function accessibilityState(state: AccessibilityState): string { return accessibilityStateTokens(state); }
export function accessibilityValue(v: AccessibilityValue): string { return accessibilityValueText(v); }
export function accessibilityLiveRegion(sink region: AccessibilityLiveRegion): string { return region; }
export function importantForAccessibility(sink how: ImportantForAccessibility): string { return how; }
export function accessibilityElementsHidden(on: boolean): string { return flag(on); }
export function accessibilityViewIsModal(on: boolean): string { return flag(on); }
export function accessibilityLabelledBy(ids: string): string { return labelledByIds(ids); }
export function accessibilityActions(actions: AccessibilityAction[]): string { return accessibilityActionsText(actions); }
export function tabIndex(at: number): string { return flag(at === 0); }
export function className(sink names: string): string { return names; }
export function focusable(on: boolean): string { return flag(on); }
export function imeRect(r: ImeRect | null): string | null { return r === null ? null : `${r.x},${r.y},${r.width},${r.height}`; }
export function numberOfLines(n: number): string { return Math.max(0, Math.round(n)).toString(); }
export function ellipsizeMode(sink mode: EllipsizeMode): string { return mode; }
export function selectable(on: boolean): string { return flag(on); }
export function shapingBreaks(at: int32[]): string { return at.join(","); }
export function android_ripple(ripple: AndroidRipple): string {
	const { color = "", borderless = false, radius = -1, foreground = false, attribute = "" } = ripple;
	if (attribute === "" && ripple.color === null && ripple.borderless === null && ripple.radius === null) { return ""; }
	return `${color},${flag(borderless)},${radius >= 0 ? radius.toString() : ""},${flag(foreground)},${attribute}`;
}
export function value(sink text: string): string { return text; }
export function defaultValue(sink text: string): string { return text; }
export function placeholder(sink text: string): string { return text; }
export function placeholderTextColor(sink color: string): string { return color; }
export function editable(on: boolean): string { return flag(on); }
export function autoFocus(on: boolean): string { return flag(on); }
export function autoCorrect(on: boolean): string { return flag(on); }
export function blurOnSubmit(on: boolean): string { return flag(on); }
export function autoCapitalize(sink how: AutoCapitalize): string { return how; }
export function maxLength(n: number): string { return Math.round(n).toString(); }
export function keyboardType(sink of: KeyboardType): string { return of; }
export function returnKeyType(sink of: ReturnKeyType): string { return of; }
export function inputAccessoryViewID(sink id: string): string { return id; }
export function selection(at: TextSelection): string {
	const start = Math.max(0, Math.round(at.start));
	return `${start},${at.end === null ? start : Math.max(start, Math.round(at.end as number))}`;
}

// A handler that takes something else than the event.
export function onChangeText(tell: (text: string) => void): (e: NeonEvent) => void { return (e: NeonEvent): void => { tell(e.value); }; }
export function onSelectionChange(tell: (at: TextSelection) => void): (e: NeonEvent) => void {
	return (e: NeonEvent): void => {
		const parts = e.value.split(",");
		const start: number = parts.length > 0 ? parseFloat(parts[0]) : 0;
		tell({ start, end: parts.length > 1 ? parseFloat(parts[1]) : start });
	};
}

export function scrollEnabled(on: boolean): string { return flag(on); }
export function showsHorizontalScrollIndicator(on: boolean): string { return flag(on); }
export function showsVerticalScrollIndicator(on: boolean): string { return flag(on); }
export function pagingEnabled(on: boolean): string { return flag(on); }
export function keyboardDismissMode(sink mode: KeyboardDismissMode): string { return mode; }
export function keyboardShouldPersistTaps(sink when: KeyboardShouldPersistTaps): string { return when; }
export function maintainVisibleContentPosition(at: MaintainVisibleContentPosition): string { return visibleContentAttr(at.minIndexForVisible, at.autoscrollToTopThreshold); }
export function source(of: ImageSource): string { return of.uri; }
export function resizeMode(sink mode: ImageResizeMode): string { return mode; }
export function blurRadius(radius: number): string { return Math.max(0, radius).toString(); }
export function switch_value(on: boolean): string { return flag(on); }
export function disabled(on: boolean): string { return flag(on); }
export function thumbColor(sink color: string): string { return color; }
export function trackColorOn(sink color: string): string { return color; }
export function trackColorOff(sink color: string): string { return color; }
export function animating(on: boolean): string { return flag(on); }
export function hidesWhenStopped(on: boolean): string { return flag(on); }
export function color(sink of: string): string { return of; }

export function ref(host: Host, node: HostNode, take: (handle: ViewHandle) => void): void {
	applyRef(node, (n: HostNode): void => {
		let mounted = true;
		onCleanup((): void => { mounted = false; });
		take(new ViewHandle(host, n, (): boolean => mounted));
	});
}

export function refOrNone(host: Host, node: HostNode, take: ((handle: ViewHandle) => void) | null): void {
	if (take !== null) { ref(host, node, take as (handle: ViewHandle) => void); }
}
