import { Style, StyleValue } from "./style";
import { NeonEvent } from "./event";
import { AreaHub } from "./voidAreaHandle";
import { PointerLockHost } from "./pointerLock";
import { Accessor } from "../core/signal";

export type HostNode = unknown;

export type RefFn = (node: HostNode) => void;

export struct MeasureRect {
	x: float64;
	y: float64;
	width: float64;
	height: float64;
}

export enum MeasureError {
	NotMounted,
	NotLaidOut,
	NotAncestor,
	Unsupported,
}

// What a JSX expression becomes on every target: a function that puts the nodes
// it owns into `parent`, in front of `before`.
export type NeonNode = (host: Host, parent: HostNode, before: HostNode | null) => void;

// A run of text and the style it lays over its Text's: the data form of a nested <Text>.
export interface TextSpan {
	text: string;
	style?: Style | null;
	onPress?: ((e: NeonEvent) => void) | null;
	// RN virtual text: the run's own touches by host event name ("onTouchStart"…), so a pressable run
	// holds the touch as a responder before the Text and views around it.
	onTouch?: ((name: string, e: NeonEvent) => void) | null;
}

export interface TextMeasure {
	width: number;
	height: number;
	ascender: number;
	descender: number;
}

export interface VoidArea {
	host: Host;
	root: HostNode;
	hub: AreaHub;
	release: () => void;
}

// What a host does beside its structure. A program reaches each through a function of its own (setStyle, setAttr,
// addEvent, scrollToOf and the others in the host*.ms files), so a page carries only the ones it names. On the page's
// host they are all null and `page` is set: there the function calls the browser's own (src/platform/browser/dom*.jms).
// A program that lays its own over the page's host closes a feature by giving a function that does nothing, not `null`;
// one that takes over setStyle is given every style write, the partial and the class ones too.
when (js && !server) { export type Needed<F> = F | null; } else { export type Needed<F> = F; }

// One domHost(). A node remembers the page that made it, so a render frees its own nodes and no other's.
export class PageHost {}

export interface HostFeatures {
	page?: PageHost | null;
	setAttr: Needed<(node: HostNode, name: string, value: string) => void>;
	removeAttr: Needed<(node: HostNode, name: string) => void>;
	setStyle: Needed<(node: HostNode, style: Style) => void>;
	// Optional capability, like `cloneNode`: a host that can write ONE style
	// property without touching the rest advertises it here (docs/STYLE.md §6).
	// `null` means "no partial write" and src/render/bind.ms folds the field into
	// the node's own Style and re-applies — same result, coarser.
	setStyleProp: ((node: HostNode, name: string, value: StyleValue) => void) | null;
	// Optional capability: a host with a stylesheet takes a shared style as a
	// named rule plus a class instead of writing every field onto the node.
	// `null` means "no stylesheet" (every native host) and src/render/bind.ms
	// applies the fields through setStyle — same pixels, more writes. A node
	// holds one sheet class: a new id replaces the last, and "" removes it.
	setStyleClass: ((node: HostNode, id: string, css: string) => void) | null;
	addEvent: Needed<(node: HostNode, name: string, handler: (e: NeonEvent) => void) => void>;
	addEventPhases?: ((node: HostNode, name: string, lifecycle: (e: NeonEvent) => void,
		listener: (e: NeonEvent) => void) => void) | null;
	voidArea: ((node: HostNode) => VoidArea) | null;
	scrollTo: ((node: HostNode, x: number, y: number, animated: boolean) => void) | null;
	measureText: ((text: string, style: Style) => TextMeasure) | null;
	focus?: ((node: HostNode, focused: boolean) => void) | null;
	accessibilityFocus?: ((node: HostNode) => void) | null;
	pointerLock?: PointerLockHost | null;
	measureInWindow?: ((node: HostNode) => Result<MeasureRect, MeasureError>) | null;
	measureLayout?: ((node: HostNode, ancestor: HostNode) => Result<MeasureRect, MeasureError>) | null;
	// Optional capability: the host's top layer, where a Portal that names no
	// mount node puts its content (the DOM body, the native root). `node` is
	// where the Portal sits in the tree.
	overlayRoot?: ((node: HostNode) => HostNode) | null;
	setResponder?: ((node: HostNode | null, blockNativeResponder: boolean) => void) | null;
	claim?: ((parent: HostNode, after: HostNode | null, tag: string) => HostNode | null) | null;
	headRoot?: ((node: HostNode) => HostNode) | null;
	// Optional capability: a host that draws a Text as one paragraph mounts a Text's children or spans
	// itself, and they never reach it as nodes; it calls `spanParagraph` from src/render/spanHost.ms,
	// which hands its `deliver` the flattened spans. `null` means the host lays nested Texts out
	// itself, and `spans` become nested Texts — the same text, a node per span.
	paragraph?: ((host: Host, node: HostNode, before: HostNode | null, kids: NeonNode | null, spans: Accessor<TextSpan[]> | null) => void) | null;
}

export function lacks(feature: string): Error { return new Error(`this host has no ${feature}, and it is not the page's: give it one in \`features\``); }

export interface Host {
	createElement: (tag: string) => HostNode;
	createText: (s: string) => HostNode;
	setText: (node: HostNode, s: string) => void;
	append: (parent: HostNode, child: HostNode) => void;
	insertBefore: (parent: HostNode, node: HostNode, ref: HostNode | null) => void;
	removeChild: (parent: HostNode, node: HostNode) => void;
	parentOf: (node: HostNode) => HostNode | null;
	release: (node: HostNode) => void;
	nextSibling: (node: HostNode) => HostNode | null;
	firstChild: (node: HostNode) => HostNode | null;
	// Optional capability: a host that can duplicate a built subtree cheaply
	// (DOM cloneNode) advertises it here. `null` means "no cheap clone" and
	// src/render/template.ms transparently rebuilds instead — same result,
	// slower, so a host is never forced to implement it.
	cloneNode: ((node: HostNode) => HostNode) | null;
	features: HostFeatures;
}
