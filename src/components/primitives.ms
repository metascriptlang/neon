// The universal component vocabulary (user decision 2026-09-03): users write
// View/Text/TextInput/Pressable — RN-shaped, mobile-first; div/span are HTML
// details no user should meet. Each is a tag the element macro writes out as
// its LOWERCASE wire tag (render/hostTag.ms), which every host translates in
// its own createElement (browser: htmlTagFor; terminal: box; void ignores
// tags; mock records as written). `class` is the RN-web escape hatch, honored
// by the browser host's CSS-class channel, ignored by native.

import { NeonEvent } from "../render/event";
import { Style, layerStyles } from "../render/style";
import { onCleanup } from "../core/cleanup";
import { Accessor, accessor, untrack } from "../core/signal";
import { NeonNode, VAttr, VEvent, RefFn, addEvents, hostElement, evt, dynAttr } from "../render/node";
import { Host, HostNode, VoidArea, TextSpan } from "../render/hostTypes";
import { paragraphChildren } from "../render/paragraph";
import { VoidAreaHandle } from "../render/voidAreaHandle";
import { applyRef, bindAttr, bindStyleAll } from "../render/bind";
import { HeldElement, HostElement, NoKids, Wire } from "../render/hostTag";
import { place } from "../render/reconcile";
import { ViewHandle, ViewRef, viewGrab, viewMount, viewRef } from "../render/viewHandle";
import { AccessibilityAction, AccessibilityLiveRegion, AccessibilityRole, AccessibilityState, AccessibilityValue, AndroidRipple, AutoCapitalize, EllipsizeMode, ImeRect, ImportantForAccessibility, KeyboardDismissMode, KeyboardShouldPersistTaps, KeyboardType, MaintainVisibleContentPosition, ReturnKeyType, Role, TextSelection, accessibilityActionsText, accessibilityStateTokens, accessibilityValueText, cellDigits, labelledByIds } from "./props";
export { ViewHandle, ViewRef, viewGrab, viewMount, viewRef } from "../render/viewHandle";
export { AccessibilityAction, AccessibilityLiveRegion, AccessibilityRole, AccessibilityState, AccessibilityValue, AndroidRipple, AutoCapitalize, EllipsizeMode, ImeRect, ImportantForAccessibility, KeyboardDismissMode, KeyboardShouldPersistTaps, KeyboardType, MaintainVisibleContentPosition, ReturnKeyType, Role, TextSelection, accessibilityActionsText, accessibilityStateTokens, accessibilityValueText, labelledByIds } from "./props";
import { VoidSpace, getVoidScopeContext, getVoidAreaContext } from "../render/voidScope";
import { ElementHandle } from "../render/measure";
export { ElementHandle, DOMRect, MeasureRect, MeasureError } from "../render/measure";
import {
	ResponderEntry,
	ResponderHandlers,
	ResponderParent,
	TouchPhase,
	parentResponder,
	responderTouch,
	responderScroll,
	responderUnmounted,
} from "../render/responder";
import { Pressability, PressRect } from "../render/pressability";
import { setAttr } from "../render/hostAttrs";
import { addEvent } from "../render/hostEvents";
import { addLayout } from "../render/hostLayout";
import { setStyle } from "../render/hostStyle";
import { focusOf } from "../render/hostFocus";
import { scrollToOf } from "../render/hostScroll";
import { multilineTag } from "../render/hostMultiline";

// Parked on ~/metascript/.inbox/compiler/2026-10-18-quoted-member-names-are-refused-outside-object-literals.md: React Native's aria-* aliases (aria-label, aria-busy, aria-checked, aria-disabled, aria-expanded, aria-selected, aria-hidden, aria-live, aria-modal, aria-valuemax/min/now/text, aria-labelledby) join these fields once a quoted interface field parses.
export interface AccessibilityProps {
	accessible?: Accessor<boolean> | null;
	accessibilityLabel?: Accessor<string> | null;
	accessibilityHint?: Accessor<string> | null;
	accessibilityRole?: Accessor<AccessibilityRole> | null;
	accessibilityState?: Accessor<AccessibilityState> | null;
	role?: Accessor<Role> | null;
	accessibilityValue?: Accessor<AccessibilityValue> | null;
	accessibilityLiveRegion?: Accessor<AccessibilityLiveRegion> | null;
	importantForAccessibility?: Accessor<ImportantForAccessibility> | null;
	accessibilityElementsHidden?: Accessor<boolean> | null;
	accessibilityViewIsModal?: Accessor<boolean> | null;
	accessibilityLabelledBy?: Accessor<string> | null;
	nativeID?: Accessor<string> | null;
	accessibilityActions?: Accessor<AccessibilityAction[]> | null;
	onAccessibilityAction?: ((e: NeonEvent) => void) | null;
	tabIndex?: Accessor<number> | null;
}

export interface HostProps extends AccessibilityProps {
	style?: Accessor<Style> | null;
	class?: Accessor<string> | null;
}

export function stringAttr(attrs: VAttr[], name: string, value: Accessor<string> | null): void {
	if (value === null) { return; }
	const read = value as () => string;
	attrs.push(dynAttr(name, (): string | null => read()));
}

export function flagAttr(attrs: VAttr[], name: string, value: Accessor<boolean> | null): void {
	if (value === null) { return; }
	const read = value as () => boolean;
	attrs.push(dynAttr(name, (): string | null => read() ? "true" : "false"));
}

function accessibilityStateAttr(state: Accessor<AccessibilityState> | null): Accessor<string> | null {
	if (state === null) { return null; }
	const read = state as Accessor<AccessibilityState>;
	return accessor((): string => accessibilityStateTokens(read()));
}

export function accessibilityAttrs(props: AccessibilityProps, attrs: VAttr[]): VAttr[] {
	flagAttr(attrs, "accessible", props.accessible);
	stringAttr(attrs, "accessibilityLabel", props.accessibilityLabel);
	stringAttr(attrs, "accessibilityHint", props.accessibilityHint);
	stringAttr(attrs, "nativeID", props.nativeID);
	const role = props.accessibilityRole;
	if (role !== null) {
		const read = role as Accessor<AccessibilityRole>;
		attrs.push(dynAttr("accessibilityRole", (): string | null => { const v: AccessibilityRole = read(); return v; }));
	}
	stringAttr(attrs, "accessibilityState", accessibilityStateAttr(props.accessibilityState));
	const roleProp = props.role;
	if (roleProp !== null) {
		const read = roleProp as Accessor<Role>;
		attrs.push(dynAttr("role", (): string | null => { const v: Role = read(); return v; }));
	}
	const value = props.accessibilityValue;
	if (value !== null) {
		const read = value as Accessor<AccessibilityValue>;
		attrs.push(dynAttr("accessibilityValue", (): string | null => accessibilityValueText(read())));
	}
	const live = props.accessibilityLiveRegion;
	if (live !== null) {
		const read = live as Accessor<AccessibilityLiveRegion>;
		attrs.push(dynAttr("accessibilityLiveRegion", (): string | null => { const v: AccessibilityLiveRegion = read(); return v; }));
	}
	const important = props.importantForAccessibility;
	if (important !== null) {
		const read = important as Accessor<ImportantForAccessibility>;
		attrs.push(dynAttr("importantForAccessibility", (): string | null => { const v: ImportantForAccessibility = read(); return v; }));
	}
	flagAttr(attrs, "accessibilityElementsHidden", props.accessibilityElementsHidden);
	flagAttr(attrs, "accessibilityViewIsModal", props.accessibilityViewIsModal);
	const labelledBy = props.accessibilityLabelledBy;
	if (labelledBy !== null) {
		const read = labelledBy as Accessor<string>;
		attrs.push(dynAttr("accessibilityLabelledBy", (): string | null => labelledByIds(read())));
	}
	const actions = props.accessibilityActions;
	if (actions !== null) {
		const read = actions as Accessor<AccessibilityAction[]>;
		attrs.push(dynAttr("accessibilityActions", (): string | null => accessibilityActionsText(read())));
	}
	const tab = props.tabIndex;
	if (tab !== null) {
		const read = tab as Accessor<number>;
		attrs.push(dynAttr("focusable", (): string | null => read() === 0 ? "true" : "false"));
	}
	return attrs;
}

function primitive(tag: string, props: HostProps, attrs: VAttr[], evts: VEvent[], kids: NeonNode | null, ref: RefFn | null = null): NeonNode {
	if (props.class !== null) {
		const cls = props.class as () => string;
		attrs.push(dynAttr("class", () => cls()));
	}
	accessibilityAttrs(props, attrs);
	let style: (() => Style) | null = null;
	if (props.style !== null) { style = props.style as () => Style; }
	return hostElement(tag, attrs, evts, kids, style, ref);
}

export interface InteractiveProps extends HostProps {
	focusable?: Accessor<boolean> | null;
	// Where the caret stands while this View holds the focus. null, or none given: a key comes as onKeyDown with its text and no
	// input method composes; on a phone the keyboard goes too.
	imeRect?: Accessor<ImeRect | null> | null;
	onTextInput?: ((e: NeonEvent) => void) | null;
	onPreedit?: ((e: NeonEvent) => void) | null;
	onPointerDown?: ((e: NeonEvent) => void) | null;
	onPointerMove?: ((e: NeonEvent) => void) | null;
	onPointerEnter?: ((e: NeonEvent) => void) | null;
	onPointerLeave?: ((e: NeonEvent) => void) | null;
	onPointerUp?: ((e: NeonEvent) => void) | null;
	onWheel?: ((e: NeonEvent) => void) | null;
	// The View took or lost the pointer its ref asked for; hasPointerLock() says which.
	onPointerLockChange?: ((e: NeonEvent) => void) | null;
	// Heard from the outside in before the content under the pointer; stopPropagation() keeps the event from the content,
	// its <Void> areas, scenes and scrolling included.
	onPointerDownCapture?: ((e: NeonEvent) => void) | null;
	onPointerMoveCapture?: ((e: NeonEvent) => void) | null;
	onPointerUpCapture?: ((e: NeonEvent) => void) | null;
	onWheelCapture?: ((e: NeonEvent) => void) | null;
	onDrop?: ((e: NeonEvent) => void) | null;
	onKeyDown?: ((e: NeonEvent) => void) | null;
	onKeyUp?: ((e: NeonEvent) => void) | null;
	onFocus?: ((e: NeonEvent) => void) | null;
	onBlur?: ((e: NeonEvent) => void) | null;
	onLayout?: ((e: NeonEvent) => void) | null;
}

export interface ViewHeldProps {
	onTouchStart?: ((e: NeonEvent) => void) | null;
	onTouchMove?: ((e: NeonEvent) => void) | null;
	onTouchEnd?: ((e: NeonEvent) => void) | null;
	onTouchCancel?: ((e: NeonEvent) => void) | null;
	onStartShouldSetResponder?: ((e: NeonEvent) => boolean) | null;
	onStartShouldSetResponderCapture?: ((e: NeonEvent) => boolean) | null;
	onMoveShouldSetResponder?: ((e: NeonEvent) => boolean) | null;
	onMoveShouldSetResponderCapture?: ((e: NeonEvent) => boolean) | null;
	onResponderGrant?: ((e: NeonEvent) => boolean) | null;
	onResponderReject?: ((e: NeonEvent) => void) | null;
	onResponderStart?: ((e: NeonEvent) => void) | null;
	onResponderMove?: ((e: NeonEvent) => void) | null;
	onResponderEnd?: ((e: NeonEvent) => void) | null;
	onResponderRelease?: ((e: NeonEvent) => void) | null;
	onResponderTerminate?: ((e: NeonEvent) => void) | null;
	onResponderTerminationRequest?: ((e: NeonEvent) => boolean) | null;
}

export interface ViewProps extends InteractiveProps, ViewHeldProps {
	ref?: ((handle: ViewHandle) => void) | null;
	children?: NeonNode | null;
}

function responderHandlers(props: ViewHeldProps): ResponderHandlers | null {
	const handlers: ResponderHandlers = {
		onStartShouldSetResponder: props.onStartShouldSetResponder,
		onStartShouldSetResponderCapture: props.onStartShouldSetResponderCapture,
		onMoveShouldSetResponder: props.onMoveShouldSetResponder,
		onMoveShouldSetResponderCapture: props.onMoveShouldSetResponderCapture,
		onResponderGrant: props.onResponderGrant,
		onResponderReject: props.onResponderReject,
		onResponderStart: props.onResponderStart,
		onResponderMove: props.onResponderMove,
		onResponderEnd: props.onResponderEnd,
		onResponderRelease: props.onResponderRelease,
		onResponderTerminate: props.onResponderTerminate,
		onResponderTerminationRequest: props.onResponderTerminationRequest,
	};
	const negotiates = handlers.onStartShouldSetResponder !== null || handlers.onStartShouldSetResponderCapture !== null ||
		handlers.onMoveShouldSetResponder !== null || handlers.onMoveShouldSetResponderCapture !== null;
	return negotiates ? handlers : null;
}

function touchEvent(name: string, user: ((e: NeonEvent) => void) | null, entry: ResponderEntry | null, phase: TouchPhase): VEvent | null {
	if (user === null && entry === null) { return null; }
	if (entry === null) { return evt(name, user as (e: NeonEvent) => void); }
	return {
		name,
		lifecycle: (e: NeonEvent): void => { responderTouch(entry as ResponderEntry, phase, e); },
		handler: user === null ? (e: NeonEvent): void => {} : user as (e: NeonEvent) => void,
	};
}

function spanTouch(entry: ResponderEntry): (name: string, e: NeonEvent) => void {
	return (name: string, e: NeonEvent): void => {
		match (name) {
			"onTouchStart" => { responderTouch(entry, TouchPhase.Start, e); },
			"onTouchMove" => { responderTouch(entry, TouchPhase.Move, e); },
			"onTouchEnd" => { responderTouch(entry, TouchPhase.End, e); },
			"onTouchCancel" => { responderTouch(entry, TouchPhase.Cancel, e); },
			_ => { throw new Error(`${name} is no touch a span takes`); },
		}
	};
}

// A data span with onPress is a Pressability responder of its own, as the nested Text it stands for is.
function dataSpans(read: Accessor<TextSpan[]>): NeonNode {
	return (host: Host, node: HostNode, before: HostNode | null): void => {
		const parent = parentResponder();
		const entries: ResponderEntry[] = [];
		const machines: Pressability[] = [];
		const routed: TextSpan[] = [];
		let latest: TextSpan[] = [];
		onCleanup((): void => {
			for (let i = 0; i < entries.length; i += 1) {
				responderUnmounted(entries[i]);
				machines[i].reset();
			}
		});
		const route = (at: int32): TextSpan => {
			while (routed.length <= at) {
				const index = routed.length;
				const pressability = new Pressability({
					cancelable: null, hitSlop: null, delayLongPress: null,
					onPress: (e: NeonEvent): void => {
						const press = index < latest.length ? latest[index].onPress : null;
						if (press !== null) { (press as (e: NeonEvent) => void)(e); }
					},
					onPressIn: null, onPressOut: null, onLongPress: null, onHoverIn: null, onHoverOut: null,
				});
				const entry = new ResponderEntry(pressability.responderHandlers(), parent);
				entry.host = host;
				entry.node = node;
				pressability.attach(host, node);
				entries.push(entry);
				machines.push(pressability);
				routed.push({ text: "", onPress: (e: NeonEvent): void => { pressability.click(e); }, onTouch: spanTouch(entry) });
			}
			return routed[at];
		};
		const spans = accessor((): TextSpan[] => {
			latest = read();
			const out: TextSpan[] = [];
			for (let i = 0; i < latest.length; i += 1) {
				const s = latest[i];
				if (s.onPress === null) {
					out.push(s);
					continue;
				}
				const r = route(i as int32);
				out.push({ text: s.text, style: s.style, onPress: r.onPress, onTouch: r.onTouch });
			}
			return out;
		});
		paragraphChildren(null, spans)(host, node, before);
	};
}

export function respondingView(tag: string, props: ViewHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	const handlers = responderHandlers(props);
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const entry = handlers === null ? null : responderEntry(host, handlers as ResponderHandlers);
		const node = host.createElement(tag);
		wire(host, node);
		addPhase(host, node, touchEvent("onTouchStart", props.onTouchStart, entry, TouchPhase.Start));
		addPhase(host, node, touchEvent("onTouchMove", props.onTouchMove, entry, TouchPhase.Move));
		addPhase(host, node, touchEvent("onTouchEnd", props.onTouchEnd, entry, TouchPhase.End));
		addPhase(host, node, touchEvent("onTouchCancel", props.onTouchCancel, entry, TouchPhase.Cancel));
		if (kids !== null) { insideResponder(entry, kids as NeonNode)(host, node, null); }
		if (entry !== null) { (entry as ResponderEntry).node = node; }
		if (take !== null) { (take as Wire)(host, node); }
		place(host, parent, node, before);
	};
}

export function responderEntry(host: Host, handlers: ResponderHandlers): ResponderEntry {
	const entry = new ResponderEntry(handlers, parentResponder());
	entry.host = host;
	onCleanup((): void => { responderUnmounted(entry); });
	return entry;
}

function addPhase(host: Host, node: HostNode, touch: VEvent | null): void {
	if (touch !== null) { addEvents(host, node, [touch as VEvent]); }
}

function insideResponder(entry: ResponderEntry | null, kids: NeonNode): NeonNode {
	return entry === null ? kids : ResponderParent.provider({ value: accessor((): ResponderEntry | null => entry), children: kids });
}

export function View(props: ViewProps): HostElement<"view", ViewHeldProps> { return { tag: "view", held: respondingView }; }

export interface TextHeldProps {
	// Neon's own, for terminals and editors: every grapheme takes this many points, on the Void host only.
	cellWidth?: Accessor<number> | null;
	// The grid's widths beside cellWidth: one entry per UTF-8 byte of the text, 1 or 2 where a cell starts and 0 for its other bytes.
	cellWidths?: Accessor<uint8[]> | null;
	// The data form of nested Texts, for content that already is data (terminal and editor lines).
	spans?: Accessor<TextSpan[]> | null;
	onPress?: ((e: NeonEvent) => void) | null;
}

export interface TextProps extends HostProps, TextHeldProps {
	ref?: ((handle: ViewHandle) => void) | null;
	numberOfLines?: Accessor<number> | null;
	ellipsizeMode?: Accessor<EllipsizeMode> | null;
	selectable?: Accessor<boolean> | null;
	children?: NeonNode | null;
}

export function heldText(tag: string, props: TextHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const { onPress: press, cellWidth: cell, cellWidths: widths, spans } = props;
		if (spans !== null && kids !== null) { throw new Error("<Text> takes spans or children, not both"); }
		if (widths !== null && cell === null) { throw new Error("<Text> cellWidths needs cellWidth"); }
		const pressability = press === null ? null : new Pressability({
			cancelable: null, hitSlop: null, delayLongPress: null,
			onPress: press, onPressIn: null, onPressOut: null, onLongPress: null, onHoverIn: null, onHoverOut: null,
		});
		const entry = pressability === null ? null : pressEntry(host, pressability as Pressability);
		const node = host.createElement(tag);
		if (cell !== null) {
			const read = cell as Accessor<number>;
			bindAttr(host, node, "cellWidth", (): string | null => read().toString());
		}
		if (widths !== null) {
			const read = widths as Accessor<uint8[]>;
			bindAttr(host, node, "cellWidths", (): string | null => cellDigits(read()));
		}
		wire(host, node);
		if (entry !== null) { addEvents(host, node, pressEvents(entry as ResponderEntry, pressability as Pressability)); }
		const words = spans === null ? paragraphChildren(kids, null) : dataSpans(spans as Accessor<TextSpan[]>);
		insideResponder(entry, words)(host, node, null);
		if (entry !== null) {
			(entry as ResponderEntry).node = node;
			(pressability as Pressability).attach(host, node);
		}
		if (take !== null) { (take as Wire)(host, node); }
		place(host, parent, node, before);
	};
}

export function Text(props: TextProps): HostElement<"text", TextHeldProps> { return { tag: "text", held: heldText }; }

function pressEntry(host: Host, pressability: Pressability): ResponderEntry {
	const entry = new ResponderEntry(pressability.responderHandlers(), parentResponder());
	entry.host = host;
	onCleanup((): void => {
		responderUnmounted(entry);
		pressability.reset();
	});
	return entry;
}

function pressEvents(entry: ResponderEntry, pressability: Pressability): VEvent[] {
	const evts = touchEvents(entry);
	evts.push(evt("onPress", (e: NeonEvent): void => { pressability.click(e); }));
	return evts;
}

// RN usePressability: the press machine joins the responder system through the element's own touches.
export function touchEvents(entry: ResponderEntry): VEvent[] {
	return [
		touchEvent("onTouchStart", null, entry, TouchPhase.Start) as VEvent,
		touchEvent("onTouchMove", null, entry, TouchPhase.Move) as VEvent,
		touchEvent("onTouchEnd", null, entry, TouchPhase.End) as VEvent,
		touchEvent("onTouchCancel", null, entry, TouchPhase.Cancel) as VEvent,
	];
}

// RN Insets: how far each edge of a touch target reaches past the view.
export interface Insets {
	top?: number | null;
	left?: number | null;
	bottom?: number | null;
	right?: number | null;
}

function insetsRect(slop: number | Insets): PressRect {
	if (typeof slop === "number") {
		const all = Math.max(0, slop as number);
		return { top: all, left: all, bottom: all, right: all };
	}
	const { top = 0, left = 0, bottom = 0, right = 0 } = slop as Insets;
	return { top: Math.max(0, top), left: Math.max(0, left), bottom: Math.max(0, bottom), right: Math.max(0, right) };
}

function insetsAttr(slop: number | Insets): string {
	const r = insetsRect(slop);
	return `${r.top},${r.left},${r.bottom},${r.right}`;
}

export interface PressableHeldProps {
	accessible?: Accessor<boolean> | null;
	hitSlop?: Accessor<number | Insets> | null;
	onPress?: ((e: NeonEvent) => void) | null;
	onPressIn?: ((e: NeonEvent) => void) | null;
	onPressOut?: ((e: NeonEvent) => void) | null;
	onLongPress?: ((e: NeonEvent) => void) | null;
	onHoverIn?: ((e: NeonEvent) => void) | null;
	onHoverOut?: ((e: NeonEvent) => void) | null;
	delayLongPress?: Accessor<number> | null;
	cancelable?: Accessor<boolean> | null;
}

export interface PressableProps extends HostProps {
	ref?: ((handle: ViewHandle) => void) | null;
	hitSlop?: Accessor<number | Insets> | null;
	android_ripple?: Accessor<AndroidRipple> | null;
	onPress?: ((e: NeonEvent) => void) | null;
	onPressIn?: ((e: NeonEvent) => void) | null;
	onPressOut?: ((e: NeonEvent) => void) | null;
	onLongPress?: ((e: NeonEvent) => void) | null;
	onHoverIn?: ((e: NeonEvent) => void) | null;
	onHoverOut?: ((e: NeonEvent) => void) | null;
	onLayout?: ((e: NeonEvent) => void) | null;
	delayLongPress?: Accessor<number> | null;
	cancelable?: Accessor<boolean> | null;
	children?: NeonNode | null;
}

export function pressing(tag: string, props: PressableHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const { accessible, hitSlop, onHoverIn, onHoverOut, cancelable, delayLongPress, onPress, onPressIn, onPressOut, onLongPress } = props;
		const pressability = new Pressability({
			hitSlop: hitSlop === null ? null : (): PressRect => insetsRect((hitSlop as Accessor<number | Insets>)()),
			cancelable, delayLongPress, onPress, onPressIn, onPressOut, onLongPress, onHoverIn, onHoverOut,
		});
		const entry = pressEntry(host, pressability);
		const node = host.createElement(tag);
		if (hitSlop !== null) {
			const read = hitSlop as Accessor<number | Insets>;
			bindAttr(host, node, "hitSlop", (): string | null => insetsAttr(read()));
		}
		// RN Pressable.js: `accessible: accessible !== false`, so a Pressable is one
		// accessibility element whose label the host composes from its texts.
		if (accessible === null) { setAttr(host, node, "accessible", "true"); }
		else {
			const read = accessible as Accessor<boolean>;
			bindAttr(host, node, "accessible", (): string | null => read() ? "true" : "false");
		}
		wire(host, node);
		if (onHoverIn !== null || onHoverOut !== null) { addEvent(host, node, "onPointerEnter", (e: NeonEvent): void => { pressability.pointerEnter(e); }); }
		if (onHoverOut !== null) { addEvent(host, node, "onPointerLeave", (e: NeonEvent): void => { pressability.pointerLeave(e); }); }
		addEvents(host, node, pressEvents(entry, pressability));
		if (kids !== null) { insideResponder(entry, kids as NeonNode)(host, node, null); }
		entry.node = node;
		pressability.attach(host, node);
		if (take !== null) { (take as Wire)(host, node); }
		place(host, parent, node, before);
	};
}

export function Pressable(props: PressableProps): HeldElement<"pressable", PressableHeldProps> { return { tag: "pressable", held: pressing }; }

export interface ScrollToOptions {
	x?: number | null;
	y?: number | null;
	animated?: boolean | null;
}

export class ScrollViewHandle extends ElementHandle {
	private host: Host;
	private mounted: () => boolean;

	constructor(host: Host, node: HostNode, mounted: () => boolean) {
		super(host, node, mounted);
		this.host = host;
		this.mounted = mounted;
	}

	scrollTo(options: ScrollToOptions): void {
		if (!this.mounted()) { throw "ScrollView.scrollTo was called after the ScrollView unmounted"; }
		const hostScrollTo = scrollToOf(this.host);
		if (hostScrollTo === null) { throw "ScrollView.scrollTo needs a host with the scrollTo capability, and this host has none"; }
		const { x = 0, y = 0, animated = true } = options;
		(hostScrollTo as (n: HostNode, x: number, y: number, animated: boolean) => void)(this.node, x, y, animated);
	}
}

export interface ScrollViewHeldProps {
	style?: Accessor<Style> | null;
	contentContainerStyle?: Accessor<Style> | null;
	horizontal?: Accessor<boolean> | null;
	ref?: ((handle: ScrollViewHandle) => void) | null;
	onScroll?: ((e: NeonEvent) => void) | null;
	scrollEventThrottle?: Accessor<number> | null;
	onContentSizeChange?: ((width: number, height: number) => void) | null;
	onRefresh?: (() => void) | null;
	refreshing?: Accessor<boolean> | null;
	refreshControl?: NeonNode | null;
}

export interface ScrollViewProps extends ScrollViewHeldProps {
	children?: NeonNode | null;
	nativeID?: Accessor<string> | null;
	class?: Accessor<string> | null;
	onLayout?: ((e: NeonEvent) => void) | null;
	scrollEnabled?: Accessor<boolean> | null;
	showsHorizontalScrollIndicator?: Accessor<boolean> | null;
	showsVerticalScrollIndicator?: Accessor<boolean> | null;
	pagingEnabled?: Accessor<boolean> | null;
	keyboardDismissMode?: Accessor<KeyboardDismissMode> | null;
	keyboardShouldPersistTaps?: Accessor<KeyboardShouldPersistTaps> | null;
	onScrollBeginDrag?: ((e: NeonEvent) => void) | null;
	onScrollEndDrag?: ((e: NeonEvent) => void) | null;
	onMomentumScrollBegin?: ((e: NeonEvent) => void) | null;
	onMomentumScrollEnd?: ((e: NeonEvent) => void) | null;
	maintainVisibleContentPosition?: Accessor<MaintainVisibleContentPosition> | null;
}

// RN scrollEventThrottle: up to 16 ms means every event on iOS and Android
// (RCTScrollViewComponentView.mm:375-387, ReactScrollViewHelper.kt:116-124).
const EVERY_FRAME_MS = 16;

// RN ScrollView.js styles.baseVertical and baseHorizontal, composed under the author's style.
function frameBase(sideways: boolean): Style { return { display: "flex", flexGrow: 1, flexShrink: 1, flexDirection: sideways ? "row" : "column", overflow: "scroll" }; }
function contentBase(sideways: boolean): Style { return { display: "flex", flexShrink: 0, flexDirection: sideways ? "row" : "column" }; }

function setAxisStyle(host: Host, node: HostNode, horizontal: Accessor<boolean> | null, base: (sideways: boolean) => Style, user: Accessor<Style> | null): void {
	if (horizontal === null && user === null) { setStyle(host, node, base(false)); return; }
	bindStyleAll(host, node, (): Style => {
		const own = base(horizontal !== null && horizontal());
		return user === null ? own : layerStyles([own, user()]);
	});
}

function throttled(every: Accessor<number> | null, heard: (e: NeonEvent) => void): (e: NeonEvent) => void {
	if (every === null) { return heard; }
	let last = -1.0;
	return (e: NeonEvent): void => {
		const wait = every();
		if (wait > EVERY_FRAME_MS) {
			const now = performance.now();
			if (last >= 0 && now - last < wait) { return; }
			last = now;
		}
		heard(e);
	};
}

export function scrollingView(tag: string, props: ScrollViewHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const { horizontal, refreshing, onRefresh: refresh, onScroll: scrolled, onContentSizeChange: sized, refreshControl, ref: grab } = props;
		if (refresh !== null && refreshing === null) { throw "ScrollView: refreshing must be provided with onRefresh"; }
		let observedScroll = false;
		const entry = responderEntry(host, {
			onStartShouldSetResponder: null, onStartShouldSetResponderCapture: null,
			onMoveShouldSetResponder: null, onMoveShouldSetResponderCapture: null,
			onResponderGrant: (e: NeonEvent): boolean => { observedScroll = false; return false; },
			onResponderReject: null, onResponderStart: null, onResponderMove: null, onResponderEnd: null,
			onResponderRelease: null, onResponderTerminate: null,
			onResponderTerminationRequest: (e: NeonEvent): boolean => !observedScroll,
		});
		const node = host.createElement(tag);
		entry.node = node;
		if (horizontal !== null) { bindAttr(host, node, "horizontal", (): string | null => horizontal() ? "true" : "false"); }
		wire(host, node);
		if (refreshing !== null) { bindAttr(host, node, "refreshing", (): string | null => refreshing() ? "true" : "false"); }
		if (refresh !== null) {
			setAttr(host, node, "refreshEnabled", "true");
			addEvent(host, node, "onRefresh", (e: NeonEvent): void => { refresh(); });
		}
		setAxisStyle(host, node, horizontal, frameBase, props.style);
		addEvents(host, node, touchEvents(entry));
		const heard = scrolled === null ? null : throttled(props.scrollEventThrottle, scrolled as (e: NeonEvent) => void);
		addEvent(host, node, "onScroll", (e: NeonEvent): void => {
			if (!entry.mounted) { return; }
			if (responderScroll(entry, e)) { observedScroll = true; }
			if (entry.mounted && heard !== null) { heard(e); }
		});
		const content = host.createElement("view");
		setAxisStyle(host, content, horizontal, contentBase, props.contentContainerStyle);
		if (sized !== null) { addLayout(host, content, (e: NeonEvent): void => { sized(e.width, e.height); }); }
		insideResponder(entry, (h: Host, within: HostNode, at: HostNode | null): void => {
			if (kids !== null) { kids(h, content, null); }
			h.append(within, content);
			if (refreshControl !== null) { refreshControl(h, within, null); }
			if (grab !== null) {
				let mounted = true;
				onCleanup((): void => { mounted = false; });
				grab(new ScrollViewHandle(h, within, (): boolean => mounted));
			}
		})(host, node, null);
		place(host, parent, node, before);
	};
}

export function ScrollView(props: ScrollViewProps): HeldElement<"scrollview", ScrollViewHeldProps> { return { tag: "scrollview", held: scrollingView }; }

export class TextInputHandle extends ElementHandle {
	private host: Host;
	private focused: () => boolean;
	private mounted: () => boolean;

	constructor(host: Host, node: HostNode, focused: () => boolean, mounted: () => boolean) {
		super(host, node, mounted);
		this.host = host;
		this.focused = focused;
		this.mounted = mounted;
	}

	focus(): void { this.setFocused(true); }
	blur(): void { this.setFocused(false); }
	isFocused(): boolean { return this.focused(); }

	clear(): void {
		if (!this.mounted()) { throw "TextInput.clear was called after the TextInput unmounted"; }
		setAttr(this.host, this.node, "value", "");
	}

	private setFocused(focused: boolean): void {
		if (!this.mounted()) { throw "TextInput focus was changed after the TextInput unmounted"; }
		const hostFocus = focusOf(this.host);
		if (hostFocus === null) { throw "TextInput.focus needs a host with the focus capability, and this host has none"; }
		(hostFocus as (n: HostNode, f: boolean) => void)(this.node, focused);
	}
}

export interface TextInputHeldProps {
	ref?: ((handle: TextInputHandle) => void) | null;
	onFocus?: ((e: NeonEvent) => void) | null;
	onBlur?: ((e: NeonEvent) => void) | null;
	secureTextEntry?: Accessor<boolean> | null;
	multiline?: Accessor<boolean> | null;
}

export interface TextInputProps extends HostProps {
	ref?: ((handle: TextInputHandle) => void) | null;
	value?: Accessor<string> | null;
	defaultValue?: Accessor<string> | null;
	placeholder?: Accessor<string> | null;
	placeholderTextColor?: Accessor<string> | null;
	editable?: Accessor<boolean> | null;
	secureTextEntry?: Accessor<boolean> | null;
	multiline?: Accessor<boolean> | null;
	autoFocus?: Accessor<boolean> | null;
	autoCorrect?: Accessor<boolean> | null;
	autoCapitalize?: Accessor<AutoCapitalize> | null;
	blurOnSubmit?: Accessor<boolean> | null;
	maxLength?: Accessor<number> | null;
	keyboardType?: Accessor<KeyboardType> | null;
	returnKeyType?: Accessor<ReturnKeyType> | null;
	inputAccessoryViewID?: Accessor<string> | null;
	selection?: Accessor<TextSelection> | null;
	onSelectionChange?: ((selection: TextSelection) => void) | null;
	onChangeText?: ((t: string) => void) | null;
	onKeyPress?: ((e: NeonEvent) => void) | null;
	onSubmitEditing?: ((e: NeonEvent) => void) | null;
	onKeyDown?: ((e: NeonEvent) => void) | null;
	onKeyUp?: ((e: NeonEvent) => void) | null;
	onFocus?: ((e: NeonEvent) => void) | null;
	onBlur?: ((e: NeonEvent) => void) | null;
	onLayout?: ((e: NeonEvent) => void) | null;
}

export function heldInput(tag: string, props: TextInputHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const { ref, onFocus, onBlur, secureTextEntry, multiline } = props;
		// RN renders a different native view for a multiline input, chosen once.
		const tall = multiline !== null && untrack((): boolean => (multiline as Accessor<boolean>)());
		const node = host.createElement(tall ? multilineTag() : tag);
		const refuseSecureLines = (): void => {
			if (secureTextEntry !== null && (secureTextEntry as Accessor<boolean>)()
				&& (tall || (multiline !== null && (multiline as Accessor<boolean>)()))) {
				throw new Error("TextInput secureTextEntry is unsupported with multiline");
			}
		};
		const bindFlag = (name: string, on: Accessor<boolean>): void => {
			bindAttr(host, node, name, (): string | null => {
				refuseSecureLines();
				return on() ? "true" : "false";
			});
		};
		// Before the value, which a field that cannot hide it must never be given.
		if (secureTextEntry !== null) { bindFlag("secureTextEntry", secureTextEntry as Accessor<boolean>); }
		if (multiline !== null) { bindFlag("multiline", multiline as Accessor<boolean>); }
		wire(host, node);
		let focused = false;
		if (onFocus !== null || ref !== null) {
			addEvent(host, node, "onFocus", (e: NeonEvent): void => {
				focused = true;
				if (onFocus !== null) { (onFocus as (e: NeonEvent) => void)(e); }
			});
		}
		if (onBlur !== null || ref !== null) {
			addEvent(host, node, "onBlur", (e: NeonEvent): void => {
				focused = false;
				if (onBlur !== null) { (onBlur as (e: NeonEvent) => void)(e); }
			});
		}
		if (ref !== null) {
			let mounted = true;
			onCleanup((): void => { mounted = false; });
			applyRef(new TextInputHandle(host, node, (): boolean => focused, (): boolean => mounted), ref as (handle: TextInputHandle) => void);
		}
		place(host, parent, node, before);
	};
}

export function TextInput(props: TextInputProps): HostElement<"textinput", TextInputHeldProps, NoKids> { return { tag: "textinput", held: heldInput }; }

interface VoidProps extends AccessibilityProps {
	style?: Accessor<Style> | null;
	class?: Accessor<string> | null;
	ref?: ((handle: VoidAreaHandle) => void) | null;
	fallback?: NeonNode | null;
	children?: NeonNode | null;
}

export function Void(props: VoidProps): NeonNode {
	const kids = props.children;
	const userRef = props.ref;
	const area: NeonNode = (host: Host, node: HostNode, before: HostNode | null): void => {
		const open = host.features.voidArea;
		if (open === null) {
			const fallback = props.fallback;
			if (fallback === null) { throw new Error("Void: this host has no Void area (its voidArea is null); give <Void> a fallback to mount where none exists"); }
			(fallback as NeonNode)(host, node, before);
			return;
		}
		const a = (open as (n: HostNode) => VoidArea)(node);
		onCleanup((): void => {
			a.hub.close();
			a.release();
		});
		if (kids !== null) {
			const scoped = getVoidScopeContext().provider({
				value: accessor((): VoidSpace => VoidSpace.Area),
				children: getVoidAreaContext().provider({ value: accessor((): VoidArea | null => a), children: kids as NeonNode }),
			});
			a.hub.enter((): void => { scoped(a.host, a.root, null); });
		}
		if (userRef !== null) { applyRef(a.hub.handle, userRef as (handle: VoidAreaHandle) => void); }
	};
	return primitive("void", { style: props.style, class: props.class, accessible: props.accessible, accessibilityLabel: props.accessibilityLabel, accessibilityHint: props.accessibilityHint, accessibilityRole: props.accessibilityRole, accessibilityState: props.accessibilityState }, [], [], area, null);
}
