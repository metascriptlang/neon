import { frameDriverChosen, installFrameDriver, wallClockWake, nextNativeFrameAt } from "../../animation/frame";
import { settleMotion } from "../../motion/settle";
import {
	Host, HostNode, NeonNode, TextSpan, TextMeasure, MeasureRect, MeasureError, VoidArea,
} from "../../render/hostTypes";
import {
	AreaHub, AreaKeyEvent, AreaPointerEvent, AreaPreedit, Unsubscribe, createAreaHub,
} from "../../render/voidAreaHandle";
import { Vec3 } from "../../../../void/src/math/math3d";
import { Ray } from "../../../../void/src/void3d/ray";
import { Uv } from "../../../../void/src/void3d/meshData";
import { spanParagraph } from "../../render/spanHost";
import { overlayLayer } from "../../render/overlayLayer";
import { hostElement } from "../../render/node";
import { Style } from "../../render/style";
import { NeonEvent } from "../../render/event";
import { PointerLockHost, PointerLockOptions } from "../../render/pointerLock";
import { Accessor, accessor, createSignal } from "../../core/signal";
import { createRoot } from "../../core/owner";
import { flush, getOwner } from "../../core/runtime";
import { createContext, useContext } from "../../render/context";
import { FaceRequest } from "../../render/fontFace";
import { Dispose } from "../../core/types";
import {
	NO_NODE, NO_HANDLER, REGION, REGION_END, GENERATIONS, MEASURE_ERRORS,
	CAN_PARAGRAPH, CAN_FOCUS, CAN_SCROLL_TO, CAN_MEASURE_TEXT, CAN_MEASURE_IN_WINDOW, CAN_MEASURE_LAYOUT, CAN_VOID_AREA, CAN_POINTER_LOCK,
	PropKind, can, handleAt, handleIndex, handleGeneration,
	AREA_RESIZE, AREA_FOCUS, AREA_POINTER, AREA_KEY, AREA_TEXT, AREA_PREEDIT,
	areaResizeOf, areaPointerOf, areaKeyOf,
	GuestWindow, windowOf,
} from "./wire";
import {
	WindowDimensions, publishWindow, publishRootWindow, publishColorScheme, publishKeyboard, publishSafeArea, useMainWindowDimensions,
} from "../../render/environment";
import { publishScale } from "../../api/dimensions";

extern function uiCapabilities(root: int32): int32 from "ui.capabilities";
extern function uiCreateElement(root: int32, tag: string): int32 from "ui.createElement";
extern function clockFrameHeld(): boolean from "clock.frameHeld";
extern function clockHostMotionEnd(): number from "clock.hostMotionEnd";
extern function uiDeclareFaces(root: int32, parent: int32, families: string[], weights: int32[], italics: boolean[], srcs: string[]): int32 from "ui.declareFaces";
extern function uiCreateScoped(root: int32, tag: string, scope: int32): int32 from "ui.createScoped";
extern function uiCreateText(root: int32, s: string): int32 from "ui.createText";
extern function uiSetText(root: int32, node: int32, s: string): void from "ui.setText";
extern function uiSetAttr(root: int32, node: int32, name: string, value: string): void from "ui.setAttr";
extern function uiRemoveAttr(root: int32, node: int32, name: string): void from "ui.removeAttr";
extern function uiSetStyle(root: int32, node: int32, style: Style): void from "ui.setStyle";
extern function uiAddEvent(root: int32, node: int32, name: string, handler: int32): void from "ui.addEvent";
extern function uiAppend(root: int32, parent: int32, child: int32): void from "ui.append";
extern function uiInsertBefore(root: int32, parent: int32, node: int32, before: int32): void from "ui.insertBefore";
extern function uiRemoveChild(root: int32, parent: int32, node: int32): int32[] from "ui.removeChild";
extern function uiRelease(root: int32, node: int32): int32[] from "ui.release";
extern function uiParentOf(root: int32, node: int32): int32 from "ui.parentOf";
extern function uiNextSibling(root: int32, node: int32): int32 from "ui.nextSibling";
extern function uiFirstChild(root: int32, node: int32): int32 from "ui.firstChild";
extern function uiSetSpans(
	root: int32, node: int32, texts: string[], styles: (Style | null)[], presses: int32[], touches: int32[],
): void from "ui.setSpans";
extern function uiFocus(root: int32, node: int32, focused: boolean): void from "ui.focus";
extern function uiScrollTo(root: int32, node: int32, x: number, y: number, animated: boolean): void from "ui.scrollTo";
extern function uiRequestPointerLock(root: int32, node: int32, unadjusted: boolean, handler: int32): void from "ui.requestPointerLock";
extern function uiExitPointerLock(root: int32, node: int32): void from "ui.exitPointerLock";
extern function uiHoldsPointerLock(root: int32, node: int32): boolean from "ui.holdsPointerLock";
extern function uiPreventDefault(): void from "ui.preventDefault";
extern function uiMeasureText(root: int32, text: string, style: Style): number[] from "ui.measureText";
extern function uiMeasure(root: int32, node: int32, ancestor: int32): number[] from "ui.measure";
extern function uiPlace(root: int32, node: int32, name: string): void from "ui.place";
extern function uiWindow(root: int32): number[] from "ui.window";
extern function uiWindowListen(root: int32, handler: int32): void from "ui.windowListen";
extern function uiVoidArea(root: int32, node: int32): number[] from "ui.voidArea";
extern function uiAreaFrame(root: int32): void from "ui.areaFrame";
extern function uiAreaListen(root: int32, kind: string, handler: int32): void from "ui.areaListen";
extern function uiAreaUnlisten(root: int32, kind: string): void from "ui.areaUnlisten";
extern function uiAreaImeRect(root: int32, x: int32, y: int32, width: int32, height: int32): void from "ui.areaImeRect";
extern function uiCloseRoot(root: int32): void from "ui.closeRoot";
extern function uiOpenScene(root: int32): int32 from "ui.openScene";
extern function uiMountScene(root: int32, scene: int32, marker: int32): void from "ui.mountScene";
extern function uiProp(root: int32, node: int32, name: string, kind: int32, values: number[]): void from "ui.prop";
extern function uiPropText(root: int32, node: int32, name: string, text: string): void from "ui.propText";
extern function uiPropMesh(
	root: int32, node: int32, name: string, vertices: number[], indices: number[], flags: int32, bounds: number[],
): void from "ui.propMesh";

export interface Pointer3DEvent extends NeonEvent {
	point: Vec3;
	distance: float32;
	ray: Ray;
	uv: Uv | null;
}

type Handler = (name: string, e: Pointer3DEvent) => void;

class Remote {
	key: int32;
	handle: int32;

	constructor(key: int32, handle: int32) {
		this.key = key;
		this.handle = handle;
	}
}

class GuestRoot {
	key: int32;
	remotes: (Remote | null)[] = [];
	handlers: (Handler | null)[] = [];
	handlerGenerations: int32[] = [];
	idleHandlers: int32[] = [];
	nodeHandlers: Map<int32, int32[]> = new Map<int32, int32[]>();
	spanHandlers: Map<int32, int32[]> = new Map<int32, int32[]>();
	dispose: Dispose | null = null;

	constructor(key: int32) {
		this.key = key;
	}
}

const roots = new Map<int32, GuestRoot>();

function rootAt(key: int32): GuestRoot {
	const r = roots.get(key);
	if (r === undefined) { throw new Error(`no guest root ${key} is mounted in this program`); }
	return r;
}

function remote(r: GuestRoot, handle: int32): HostNode | null {
	if (handle === NO_NODE) { return null; }
	const at = handleIndex(handle);
	while (r.remotes.length <= at) { r.remotes.push(null); }
	const known = r.remotes[at];
	if (known !== null && known.handle === handle) { return known as unknown as HostNode; }
	const made = new Remote(r.key, handle);
	r.remotes[at] = made;
	return made as unknown as HostNode;
}

function handleOf(node: HostNode | null): int32 {
	return node === null ? NO_NODE : (node as unknown as Remote).handle;
}

function keep(r: GuestRoot, owned: int32[], handler: Handler): int32 {
	let at = r.handlers.length as int32;
	if (r.idleHandlers.length > 0) {
		at = r.idleHandlers.pop() as int32;
		r.handlers[at] = handler;
	} else {
		r.handlers.push(handler);
		r.handlerGenerations.push(0);
	}
	const id = handleAt(at, r.handlerGenerations[at]);
	owned.push(id);
	return id;
}

function dropHandlers(r: GuestRoot, table: Map<int32, int32[]>, handle: int32): void {
	const ids = table.get(handle);
	if (ids === undefined) { return; }
	dropIds(r, ids);
	table.delete(handle);
}

function dropIds(r: GuestRoot, ids: int32[]): void {
	for (const id of ids) {
		const at = handleIndex(id);
		r.handlers[at] = null;
		r.handlerGenerations[at] = (r.handlerGenerations[at] + 1) % GENERATIONS;
		r.idleHandlers.push(at);
	}
}

function bridgeLock(r: GuestRoot): PointerLockHost {
	return {
		request: (node: unknown, options: PointerLockOptions): Promise<void> => new Promise<void>((resolve, reject): void => {
			const owned: int32[] = [];
			const answer = keep(r, owned, (name: string, e: Pointer3DEvent): void => {
				dropIds(r, owned);
				if (e.text === "") { resolve(); } else { reject(new Error(e.text)); }
			});
			uiRequestPointerLock(r.key, handleOf(node as HostNode), options.unadjustedMovement ?? false, answer);
		}),
		exit: (node: unknown): void => { uiExitPointerLock(r.key, handleOf(node as HostNode)); },
		holds: (node: unknown): boolean => uiHoldsPointerLock(r.key, handleOf(node as HostNode)),
	};
}

function dropFreed(r: GuestRoot, freed: int32[]): void {
	for (const handle of freed) {
		const at = handleIndex(handle);
		if (at < r.remotes.length) { r.remotes[at] = null; }
		dropHandlers(r, r.nodeHandlers, handle);
		dropHandlers(r, r.spanHandlers, handle);
	}
}

function eventHandler(handler: (e: NeonEvent) => void): Handler {
	return (name: string, e: Pointer3DEvent): void => { handler(e); };
}

function touchHandler(touch: (name: string, e: NeonEvent) => void): Handler {
	return (name: string, e: Pointer3DEvent): void => { touch(name, e); };
}

function addHandler(r: GuestRoot, node: HostNode, name: string, handler: (e: NeonEvent) => void): void {
	const handle = handleOf(node);
	let owned = r.nodeHandlers.get(handle);
	if (owned === undefined) {
		owned = [];
		r.nodeHandlers.set(handle, owned);
	}
	uiAddEvent(r.key, handle, name, keep(r, owned, eventHandler(handler)));
}

function deliver(r: GuestRoot, node: HostNode, spans: TextSpan[]): void {
	const handle = handleOf(node);
	dropHandlers(r, r.spanHandlers, handle);
	const owned: int32[] = [];
	const texts: string[] = [];
	const styles: (Style | null)[] = [];
	const presses: int32[] = [];
	const touches: int32[] = [];
	for (const span of spans) {
		texts.push(span.text);
		styles.push(span.style ?? null);
		const press = span.onPress ?? null;
		presses.push(press === null ? NO_HANDLER : keep(r, owned, eventHandler(press)));
		const touch = span.onTouch ?? null;
		touches.push(touch === null ? NO_HANDLER : keep(r, owned, touchHandler(touch as (name: string, e: NeonEvent) => void)));
	}
	if (owned.length > 0) { r.spanHandlers.set(handle, owned); }
	uiSetSpans(r.key, handle, texts, styles, presses, touches);
}

function measured(m: number[]): Result<MeasureRect, MeasureError> {
	if (m[0] >= 0) { return Result.err(MEASURE_ERRORS[m[0] as int32]); }
	return Result.ok({ x: m[1], y: m[2], width: m[3], height: m[4] });
}

function bridgeHost(r: GuestRoot): Host {
	const key = r.key;
	const capabilities = uiCapabilities(key);
	const host: Host = {
		createElement: (tag: string): HostNode => {
			const scope = (tag === "text" || tag === "label3d") && getOwner() !== null ? useContext(guestFaceScope) : 0;
			return remote(r, scope === 0 ? uiCreateElement(key, tag) : uiCreateScoped(key, tag, scope)) as HostNode;
		},
		createText: (s: string): HostNode => remote(r, uiCreateText(key, s)) as HostNode,
		setText: (node: HostNode, s: string): void => { uiSetText(key, handleOf(node), s); },
		setAttr: (node: HostNode, name: string, value: string): void => { uiSetAttr(key, handleOf(node), name, value); },
		removeAttr: (node: HostNode, name: string): void => { uiRemoveAttr(key, handleOf(node), name); },
		setStyle: (node: HostNode, style: Style): void => { uiSetStyle(key, handleOf(node), style); },
		setStyleProp: null,
		setStyleClass: null,
		addEvent: (node: HostNode, name: string, handler: (e: NeonEvent) => void): void => {
			addHandler(r, node, name, handler);
		},
		append: (parent: HostNode, child: HostNode): void => { uiAppend(key, handleOf(parent), handleOf(child)); },
		insertBefore: (parent: HostNode, node: HostNode, before: HostNode | null): void => {
			uiInsertBefore(key, handleOf(parent), handleOf(node), handleOf(before));
		},
		removeChild: (parent: HostNode, node: HostNode): void => {
			dropFreed(r, uiRemoveChild(key, handleOf(parent), handleOf(node)));
		},
		parentOf: (node: HostNode): HostNode | null => remote(r, uiParentOf(key, handleOf(node))),
		release: (node: HostNode): void => { dropFreed(r, uiRelease(key, handleOf(node))); },
		nextSibling: (node: HostNode): HostNode | null => remote(r, uiNextSibling(key, handleOf(node))),
		firstChild: (node: HostNode): HostNode | null => remote(r, uiFirstChild(key, handleOf(node))),
		cloneNode: null,
		voidArea: can(capabilities, CAN_VOID_AREA) ? (node: HostNode): VoidArea => openArea(r, node) : null,
		scrollTo: can(capabilities, CAN_SCROLL_TO) ? (node: HostNode, x: number, y: number, animated: boolean): void => {
			uiScrollTo(key, handleOf(node), x, y, animated);
		} : null,
		measureText: can(capabilities, CAN_MEASURE_TEXT) ? (text: string, style: Style): TextMeasure => {
			const m = uiMeasureText(key, text, style);
			return { width: m[0], height: m[1], ascender: m[2], descender: m[3] };
		} : null,
		focus: can(capabilities, CAN_FOCUS) ? (node: HostNode, focused: boolean): void => {
			uiFocus(key, handleOf(node), focused);
		} : null,
		pointerLock: can(capabilities, CAN_POINTER_LOCK) ? bridgeLock(r) : null,
		measureInWindow: can(capabilities, CAN_MEASURE_IN_WINDOW) ? (node: HostNode): Result<MeasureRect, MeasureError> =>
			measured(uiMeasure(key, handleOf(node), NO_NODE)) : null,
		measureLayout: can(capabilities, CAN_MEASURE_LAYOUT) ? (node: HostNode, ancestor: HostNode): Result<MeasureRect, MeasureError> =>
			measured(uiMeasure(key, handleOf(node), handleOf(ancestor))) : null,
		paragraph: can(capabilities, CAN_PARAGRAPH) ? (host: Host, node: HostNode, before: HostNode | null, kids: NeonNode | null, spans: Accessor<TextSpan[]> | null): void => {
			spanParagraph((target: HostNode, delivered: TextSpan[]): void => { deliver(r, target, delivered); }, node, kids, spans);
		} : null,
	};
	host.overlayRoot = overlayLayer(host, remote(r, REGION) as HostNode);
	return host;
}

function subRoot(key: int32): GuestRoot {
	if (roots.has(key)) { throw new Error(`guest root ${key} is already open`); }
	const sub = new GuestRoot(key);
	roots.set(key, sub);
	return sub;
}

function closeSub(sub: GuestRoot): void {
	if (roots.get(sub.key) !== sub) { return; }
	roots.delete(sub.key);
	uiCloseRoot(sub.key);
}

function openArea(r: GuestRoot, node: HostNode): VoidArea {
	const opened = uiVoidArea(r.key, handleOf(node));
	const area = subRoot(opened[0] as int32);
	const key = area.key;
	const hub = createAreaHub({
		pointerLock: can(uiCapabilities(r.key), CAN_POINTER_LOCK) ? { host: bridgeLock(r), node } : null,
		initialPixelWidth: opened[1] as int32,
		initialPixelHeight: opened[2] as int32,
		requestFrame: (): void => { uiAreaFrame(key); },
		setImeRect: (x: int32, y: int32, width: int32, height: int32): void => { uiAreaImeRect(key, x, y, width, height); },
	});
	const owned: int32[] = [];
	const id = keep(area, owned, (name: string, e: Pointer3DEvent): void => { deliverArea(hub, name, e); });
	uiAreaListen(key, AREA_RESIZE, id);
	uiAreaListen(key, AREA_FOCUS, id);
	addHandler(r, node, "onPointerLockChange", (e: NeonEvent): void => { hub.pointerLockChanged(); });
	hub.resize({ pixelWidth: opened[1] as int32, pixelHeight: opened[2] as int32, scale: opened[3] as float32 });
	const pointers = new AreaFeed(key, AREA_POINTER, id);
	const keys = new AreaFeed(key, AREA_KEY, id);
	const texts = new AreaFeed(key, AREA_TEXT, id);
	const preedits = new AreaFeed(key, AREA_PREEDIT, id);
	const inner = hub.handle;
	const fed: AreaHub = {
		...hub,
		handle: {
			...inner,
			onPointer: (fn: (e: AreaPointerEvent) => void): Unsubscribe => pointers.hold(inner.onPointer(fn)),
			onKey: (fn: (e: AreaKeyEvent) => void): Unsubscribe => keys.hold(inner.onKey(fn)),
			onText: (fn: (text: string) => void): Unsubscribe => texts.hold(inner.onText(fn)),
			onPreedit: (fn: (e: AreaPreedit) => void): Unsubscribe => preedits.hold(inner.onPreedit(fn)),
		},
	};
	return {
		host: bridgeHost(area),
		root: remote(area, REGION) as HostNode,
		hub: fed,
		release: (): void => { closeSub(area); },
	};
}

class AreaFeed {
	key: int32;
	kind: string;
	handler: int32;
	held: int32 = 0;

	constructor(key: int32, kind: string, handler: int32) {
		this.key = key;
		this.kind = kind;
		this.handler = handler;
	}
}

function hold(this feed: AreaFeed, off: Unsubscribe): Unsubscribe {
	if (feed.held === 0) { uiAreaListen(feed.key, feed.kind, feed.handler); }
	feed.held += 1;
	let live = true;
	return (): void => {
		if (!live) { return; }
		live = false;
		off();
		feed.held -= 1;
		if (feed.held === 0 && roots.has(feed.key)) { uiAreaUnlisten(feed.key, feed.kind); }
	};
}

function deliverArea(hub: AreaHub, name: string, e: Pointer3DEvent): void {
	if (name === AREA_RESIZE) { hub.resize(areaResizeOf(e)); return; }
	if (name === AREA_FOCUS) { hub.focus(e.pressed); return; }
	if (name === AREA_POINTER) { hub.pointer(areaPointerOf(e)); return; }
	if (name === AREA_KEY) { hub.key(areaKeyOf(e)); return; }
	if (name === AREA_TEXT) { hub.text(e.text); return; }
	if (name === AREA_PREEDIT) { hub.preedit({ text: e.text, cursor: e.cursor as int32 }); return; }
	throw new Error(`a guest Void area heard ${name}, which is no area event`);
}

export class GuestScene {
	root: GuestRoot;
	host: Host;
	region: HostNode;

	constructor(root: GuestRoot) {
		this.root = root;
		this.host = bridgeHost(root);
		this.region = remote(root, REGION) as HostNode;
	}
}

export function openScene(marker: HostNode): GuestScene {
	return new GuestScene(subRoot(uiOpenScene((marker as unknown as Remote).key)));
}

export function mountScene(scene: GuestScene, marker: HostNode): void {
	const at = marker as unknown as Remote;
	uiMountScene(at.key, scene.root.key, at.handle);
}

export function closeScene(scene: GuestScene): void {
	closeSub(scene.root);
}

export function sendProp(node: HostNode, name: string, kind: PropKind, values: number[]): void {
	const at = node as unknown as Remote;
	uiProp(at.key, at.handle, name, kind as int32, values);
}

export function sendText(node: HostNode, name: string, text: string): void {
	const at = node as unknown as Remote;
	uiPropText(at.key, at.handle, name, text);
}

export function sendMesh(node: HostNode, name: string, vertices: number[], indices: number[], flags: int32, bounds: number[]): void {
	const at = node as unknown as Remote;
	uiPropMesh(at.key, at.handle, name, vertices, indices, flags, bounds);
}

export const guestFaceScope = createContext<int32>(0);

export function declareGuestFaces(parent: HostNode, requests: FaceRequest[], outer: int32): int32 {
	const at = parent as unknown as Remote;
	const families: string[] = [];
	const weights: int32[] = [];
	const italics: boolean[] = [];
	const srcs: string[] = [];
	for (const request of requests) {
		families.push(request.family);
		weights.push(request.weight);
		italics.push(request.italic);
		srcs.push(request.src);
	}
	return uiDeclareFaces(at.key, outer, families, weights, italics, srcs);
}

let heldFrame: ((target: number) => void) | null = null;

if (!frameDriverChosen()) {
	installFrameDriver({
		now: (): number => performance.now(),
		schedule: (fire: (target: number) => void): void => {
			if (clockFrameHeld()) {
				heldFrame = fire;
				return;
			}
			const now = performance.now();
			setTimeout((): void => { fire(performance.now()); }, nextNativeFrameAt(now) - now);
		},
		wakeAt: wallClockWake,
	});
}

// A fling the host runs on this program's nodes, on this program's clock.
settleMotion((): float64 | null => {
	const end = clockHostMotionEnd();
	return end < 0 ? null : end;
});

export function raiserFrame(time: number): void {
	const fire = heldFrame;
	heldFrame = null;
	if (fire !== null) { (fire as (target: number) => void)(time); }
}

function publishEnvironment(w: GuestWindow): void {
	publishWindow(w.main.width, w.main.height);
	publishScale(w.pixelRatio, w.fontScale);
	publishColorScheme(w.dark ? "dark" : "light");
	publishKeyboard(w.keyboard);
	publishSafeArea(w.insets.top, w.insets.right, w.insets.bottom, w.insets.left);
}

export function mountGuest(key: int32, view: () => NeonNode): void {
	if (roots.has(key)) { throw new Error(`guest root ${key} is already mounted`); }
	const r = new GuestRoot(key);
	const host = bridgeHost(r);
	roots.set(key, r);
	const known = windowOf(uiWindow(key));
	publishEnvironment(known);
	const [slot, setSlot] = createSignal<WindowDimensions | null>(known.slot);
	const main = useMainWindowDimensions();
	const owned: int32[] = [];
	uiWindowListen(key, keep(r, owned, (name: string, e: Pointer3DEvent): void => {
		const now = windowOf(uiWindow(key));
		publishEnvironment(now);
		setSlot(now.slot);
	}));
	try {
		r.dispose = createRoot((dispose: Dispose): Dispose => {
			try {
				publishRootWindow(accessor((): WindowDimensions => slot() ?? main()));
				view()(host, remote(r, REGION) as HostNode, remote(r, REGION_END));
				return dispose;
			} catch (error) {
				dispose();
				throw error;
			}
		});
		flush();
	} catch (error) {
		raiserDispose(key);
		throw error;
	}
}

export function addEvent3D(node: HostNode, name: string, handler: (e: Pointer3DEvent) => void): void {
	const at = node as unknown as Remote;
	const r = rootAt(at.key);
	let owned = r.nodeHandlers.get(at.handle);
	if (owned === undefined) {
		owned = [];
		r.nodeHandlers.set(at.handle, owned);
	}
	uiAddEvent(r.key, at.handle, name, keep(r, owned, (n: string, e: Pointer3DEvent): void => { handler(e); }));
}

export function raiserDispatch(key: int32, handler: int32, name: string, e: Pointer3DEvent): boolean {
	const r = rootAt(key);
	const at = handleIndex(handler);
	if (handler < 0 || at >= r.handlers.length) { throw new Error(`guest root ${key} never made the handler ${handler} for ${name}`); }
	const droppedWhileTheEventWaited = r.handlerGenerations[at] !== handleGeneration(handler);
	if (droppedWhileTheEventWaited) { return false; }
	(r.handlers[at] as Handler)(name, e);
	if (e.defaultPrevented) { uiPreventDefault(); }
	flush();
	return e.propagationStopped;
}

export function raiserDispose(key: int32): void {
	const r = rootAt(key);
	roots.delete(key);
	const dispose = r.dispose;
	r.dispose = null;
	if (dispose !== null) { dispose(); }
}

export interface HostPlaceProps {
	name: string;
	style?: Accessor<Style> | null;
}

export function HostPlace(props: HostPlaceProps): NeonNode {
	const style = props.style;
	return hostElement("view", [], [], null, style === null ? null : style as () => Style, (node: HostNode): void => {
		const at = node as unknown as Remote;
		uiPlace(at.key, at.handle, props.name);
	});
}
