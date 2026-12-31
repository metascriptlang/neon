import { Host, HostNode, VoidArea } from "../../render/host";
import { NeonEvent, neonEvent, DOM_DELTA_PIXEL, DOM_DELTA_LINE } from "../../render/event";
import {
	AreaHub,
	AreaLayer,
	AreaKeyAction,
	AreaKeyEvent,
	AreaKeyMod,
	AreaPointerDevice,
	AreaPointerEvent,
	AreaPointerKind,
	AreaPreedit,
	LayerAnchor,
	createAreaHub,
	setEventMods,
	Unsubscribe,
} from "../../render/voidAreaHandle";
import { Style, Cursor } from "../../render/style";
import { publishScale } from "../../api/dimensions";
import { DESKTOP_BACK_BUTTON, dispatchHardwareBackPress } from "../../api/backHandler";
import { publishWindow } from "../../render/environment";
import { layOutLoadsWith } from "../../render/imageLoads";
import { settleLoads } from "../../../../void/src/loader/load";
import { FontId } from "../../../../void/src/void2d/font";
import { Scene2D, NodeRef, localToGlobal, globalToLocal, scroll } from "../../../../void/src/void2d/node";
import { hitTest } from "../../../../void/src/void2d/render";
import { SPAN_HOST } from "../../render/spanHost";
import { create, close, prepare, beginScreen, drawScreen, drawScreenUntil, paintedSlots, isClosed } from "../../../../void/src/void2d/scene";
when (voidProfiler) {
	import { profilerPrepare, profilerDraw, profilerOverlaySetMode } from "../../../../void/src/void2d/profilerOverlay";
	import { OverlayMode } from "../../../../void/src/void2d/profiler";

	// The overlay an app opens with, chosen in its build as Godot's debug settings are: -d:voidProfilerFull or
	// -d:voidProfilerMinimal; without either it starts Hidden and a key cycles it.
	when (voidProfilerFull) {
		profilerOverlaySetMode(OverlayMode.Full);
	} else when (voidProfilerMinimal) {
		profilerOverlaySetMode(OverlayMode.Minimal);
	}
}
import { fbWidth, fbHeight, dpiScale } from "../../../../void/src/host/gpu";
import { endPass, commit } from "../../../../void/src/gpu/door";
import { doorReadScreenRect } from "../../../../void/src/gpu/doorGpu.ms";
import { Color, rgba, vec2 } from "../../../../void/src/void2d/types";
import { EditAction } from "../../render/editKeys";
import { TouchPhase } from "../../render/responder";
import { StatusBarLook, TextClipboard, VoidHost, VoidNode, createVoidHostWith, asFlexStyle, parseColor } from "./host";
import { registerDevArea, EdgeStop, AreaFrame, AreaCapture, AreaReadRefusal, CaptureKind, captureInput, takePointer, endHover, TouchStep } from "../../devtools/scope";
when (hcr || testBuild) {
	import { DevNode, setDevDriver } from "../../devtools/driver";
}
import { accessor } from "../../core/signal";
import { createOwner, flush, isParked } from "../../core/runtime";
import { Computation } from "../../core/types";
import { requestInputFrame, cancelFrame } from "../../animation/frame";
import { ImageMaker, getAreaImageContext } from "./areaScope";
import { WindowPointerLock } from "./pointerLock";
import { PointerLockHost, exitLock } from "../../render/pointerLock";
import { AreaFace, getAreaFaceContext } from "./areaFace";
import { AreaImage } from "./areaImage";
import { addEvent } from "../../render/hostEvents";

export interface WindowArea {
	vh: VoidHost;
	hub: AreaHub;
	onKey: ((e: NeonEvent) => void) | null;
	width: int32;
	height: int32;
	scale: float32;
	held: int32;
	composing: boolean;
	textInput: boolean;
	statusBar: StatusBarLook | null;
	painted: NodeRef[];
	queued: AreaPointerEvent[];
	inputFrame: int32;
	drawn: int32;
	captures: AreaCapture[];
	capturing: boolean;
	subs: SubArea[];
}

// Listens on the enclosing area only while the sub-area has listeners of its own, so a sub-area nobody listens to adds
// no listener to its parent (dev scopes read a parent's listener count).
class Relay<T> {
	count: int32 = 0;
	stop: Unsubscribe | null = null;
	add: (fn: (e: T) => void) => Unsubscribe;
	subscribe: () => Unsubscribe;

	constructor(add: (fn: (e: T) => void) => Unsubscribe, subscribe: () => Unsubscribe) {
		this.add = add;
		this.subscribe = subscribe;
	}
}

function listen<T>(r: Relay<T>, fn: (e: T) => void): Unsubscribe {
	const off = r.add(fn);
	r.count += 1;
	if (r.count === 1) { r.stop = r.subscribe(); }
	let live = true;
	return (): void => {
		if (!live) { return; }
		live = false;
		off();
		r.count -= 1;
		if (r.count === 0) { drop(r); }
	};
}

function drop<T>(r: Relay<T>): void {
	const stop = r.stop;
	r.stop = null;
	if (stop !== null) { (stop as Unsubscribe)(); }
}

// A <Void> inside this area: its content draws in the area's scene and tree, its scenes as images there, and its handle reports its own box.
class SubArea {
	node: VoidNode;
	hub: AreaHub;
	holds: boolean = false;
	layerHolds: boolean = false;
	overScreen: boolean = false;
	images: AreaImage[] = [];
	// Whether it listens on the window's area for the listeners it has of its own.
	relays: () => boolean = (): boolean => false;

	constructor(node: VoidNode, hub: AreaHub) {
		this.node = node;
		this.hub = hub;
	}
}


export interface AreaWindow {
	name: string;
	font: FontId;
	family: string | null;
	pixelWidth: () => int32;
	pixelHeight: () => int32;
	requestFrame: () => void;
	dirty: () => void;
	setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32) => void;
	setCursor: ((cursor: Cursor) => void) | null;
	pointerLock: WindowPointerLock | null;
	clipboard: TextClipboard | null;
	// Hears what the focused text field can do, for a window whose menu has an Edit menu.
	setEditCommands: ((commands: EditAction[]) => void) | null;
	// Hears each key before the content, focused or not, as a capture listener of a page's window does; one it stops goes no further.
	onKey: ((e: NeonEvent) => void) | null;
	opened: (area: WindowArea) => void;
	released: (area: WindowArea) => void;
}

class WindowNode {
	tag: string;
	parent: WindowNode | null = null;
	children: WindowNode[] = [];
	freed: boolean = false;

	constructor(tag: string) {
		this.tag = tag;
	}
}

export function windowNode(tag: string): HostNode {
	return new WindowNode(tag) as unknown as HostNode;
}

function asWindowNode(node: HostNode): WindowNode {
	return node as unknown as WindowNode;
}

function detach(n: WindowNode): void {
	if (n.parent === null) { return; }
	const siblings = (n.parent as WindowNode).children;
	const at = siblings.indexOf(n);
	if (at >= 0) { siblings.splice(at, 1); }
	n.parent = null;
}

function insertChild(parent: HostNode, node: HostNode, ref: HostNode | null): void {
	const p = asWindowNode(parent);
	const n = asWindowNode(node);
	detach(n);
	const at = ref === null ? -1 : p.children.indexOf(asWindowNode(ref as HostNode));
	if (at < 0) { p.children.push(n); } else { p.children.splice(at, 0, n); }
	n.parent = p;
}

function applyAreaStyle(vh: VoidHost, style: Style): void {
	(vh.root as VoidNode).flex = asFlexStyle(style);
	if (style.backgroundColor !== null) {
		const c = parseColor(style.backgroundColor as string);
		if (c !== null) { vh.scene.clear = c as Color; }
	}
}

function areaLock(vh: VoidHost, node: HostNode): { host: PointerLockHost, node: unknown } | null {
	const host = vh.host.features.pointerLock;
	return host === null ? null : { host: host as PointerLockHost, node };
}

export function openWindowArea(w: AreaWindow): VoidArea {
	const vh = createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), w.font, w.family);
	if (w.pointerLock !== null) { vh.lockPointerThrough(w.pointerLock as WindowPointerLock); }
	const hub = createAreaHub({
		pointerLock: areaLock(vh, vh.root),
		initialPixelWidth: w.pixelWidth(),
		initialPixelHeight: w.pixelHeight(),
		requestFrame: w.requestFrame,
		setImeRect: w.setImeRect,
		enter: (mount: () => void): void => {
			const face: AreaFace = { font: w.font, family: w.family, declaredBy: null };
			getAreaFaceContext().provider({
				value: accessor((): AreaFace | null => face),
				children: (host: Host, parent: HostNode, before: HostNode | null): void => { mount(); },
			})(vh.host, vh.root, null);
		},
	});
	const area: WindowArea = {
		vh,
		hub,
		onKey: w.onKey,
		width: 0 as int32,
		height: 0 as int32,
		scale: 1.0,
		held: 0 as int32,
		composing: false,
		textInput: false,
		statusBar: null,
		painted: [],
		queued: [],
		inputFrame: 0 as int32,
		drawn: 0 as int32,
		captures: [],
		capturing: false,
		subs: [],
	};
	vh.host.features.voidArea = (node: HostNode): VoidArea => openSubArea(area, node);
	addEvent(vh.host, vh.root, "onPointerLockChange", (e: NeonEvent): void => { hub.pointerLockChanged(); });
	w.opened(area);
	const leaveWaits = layOutLoadsWith((): void => {
		const _awaited = settleLoads();
		if (vh.layoutPending()) { vh.layout(area.logicalWidth(), area.logicalHeight(), area.scale); }
	});
	const unregister = registerDevArea({
		vh,
		pointer: (x: float32, y: float32, pressed: boolean, button: int32, mods: BitSet<AreaKeyMod>): EdgeStop | null => {
			if (area.queued.length > 0) { return { busy: true, detail: "physical input arrived during the operation and waits for its frame; it is left queued" }; }
			if (listensItself(area)) { return { busy: false, detail: AREA_LISTENS }; }
			deliverFramePointer(area, { kind: AreaPointerKind.Button, pixelX: (x * area.scale) as float64, pixelY: (y * area.scale) as float64, button, pressed, dx: 0.0, dy: 0.0, mods });
			w.requestFrame();
			return null;
		},
		move: (x: float32, y: float32, button: int32, mods: BitSet<AreaKeyMod>): EdgeStop | null => {
			if (area.queued.length > 0) { return { busy: true, detail: "physical input arrived during the operation and waits for its frame; it is left queued" }; }
			if (listensItself(area)) { return { busy: false, detail: AREA_LISTENS }; }
			deliverFramePointer(area, { kind: AreaPointerKind.Motion, pixelX: (x * area.scale) as float64, pixelY: (y * area.scale) as float64, button, pressed: true, dx: 0.0, dy: 0.0, mods });
			w.requestFrame();
			return null;
		},
		touch: (phase: TouchStep, x: float32, y: float32, at: float64 | null, mods: BitSet<AreaKeyMod>): EdgeStop | null => {
			if (area.queued.length > 0) { return { busy: true, detail: "physical input arrived during the operation and waits for its frame; it is left queued" }; }
			if (listensItself(area)) { return { busy: false, detail: AREA_LISTENS }; }
			const deliver = scriptedTouchOf(area);
			if (deliver === null) { return { busy: false, detail: "this area takes no touches: its window has no touch gesture" }; }
			(deliver as ScriptedTouchDelivery)(phase, x, y, at, mods);
			w.requestFrame();
			return null;
		},
		wheel: (x: float32, y: float32, dx: float32, dy: float32, mods: BitSet<AreaKeyMod>): EdgeStop | null => {
			if (area.queued.length > 0) { return { busy: true, detail: "physical input arrived during the operation and waits for its frame; it is left queued" }; }
			if (listensItself(area)) { return { busy: false, detail: AREA_LISTENS }; }
			deliverFramePointer(area, {
				kind: AreaPointerKind.Wheel, pixelX: (x * area.scale) as float64, pixelY: (y * area.scale) as float64, button: 0 as int32, pressed: false,
				dx: (dx * area.scale) as float64, dy: (dy * area.scale) as float64, deltaMode: DOM_DELTA_PIXEL, mods,
			});
			w.requestFrame();
			return null;
		},
		hover: (x: float32, y: float32): EdgeStop | null => {
			if (area.queued.length > 0) { return { busy: true, detail: "physical input arrived during the operation and waits for its frame; it is left queued" }; }
			if (listensItself(area)) { return { busy: false, detail: AREA_LISTENS }; }
			deliverFramePointer(area, { kind: AreaPointerKind.Motion, pixelX: (x * area.scale) as float64, pixelY: (y * area.scale) as float64, button: 0 as int32, pressed: false, dx: 0.0, dy: 0.0 });
			w.requestFrame();
			return null;
		},
		key: (e: AreaKeyEvent, code: string): EdgeStop | null => {
			if (area.queued.length > 0) { return { busy: true, detail: "physical input waits for its frame; it is left queued" }; }
			if (area.hub.textListeners() > 0) { return { busy: false, detail: "the area has text or key listeners of its own, outside any scope" }; }
			flush((): void => { dispatchKey(area, e, areaKeyEvent(e, code, area.composing), false); });
			w.requestFrame();
			return null;
		},
		text: (text: string): EdgeStop | null => {
			if (area.queued.length > 0) { return { busy: true, detail: "physical input waits for its frame; it is left queued" }; }
			if (area.hub.textListeners() > 0) { return { busy: false, detail: "the area has text or key listeners of its own, outside any scope" }; }
			deliverText(area, text);
			w.requestFrame();
			return null;
		},
		clearHeld: (): void => {
			area.held = 0 as int32;
			w.requestFrame();
		},
		busy: (): boolean => area.held !== (0 as int32) || vh.inGesture(),
		drainMotion: (): void => { drainInput(area); },
		unproven: (typing: boolean): string | null => {
			if (typing) { return area.hub.textListeners() > 0 ? "the area has text or key listeners of its own, outside any scope" : null; }
			return listensItself(area) ? AREA_LISTENS : null;
		},
		foreignAt: (top: VoidNode, x: float32, y: float32): string | null => {
			const layer = hub.layers().concat(nestedLayers(area)).some((l: AreaLayer): boolean =>
				l.hit !== null && vh.layerShown(l.anchor) && vh.foreignOver(l, top, x, y));
			if (layer) { return "a layer outside the scope takes the pointer at this point"; }
			const listens = area.subs.some((s: SubArea): boolean => s.relays() && !insideNode(vh, s.node, top) && s.node.ref.hitTest(vec2(x, y)));
			return listens ? "a <Void> outside the scope listens to the pointer at this point" : null;
		},
		capture: (capture: AreaCapture): void => { captureNextFrame(area, capture, w.requestFrame); },
		read: (x: int32, y: int32, width: int32, height: int32, out: Span<uint8>): AreaReadRefusal | null => readDrawnRect(area, x, y, width, height, out),
	});
	vh.onDirty(w.dirty);
	if (w.setCursor !== null) { vh.onCursor(w.setCursor as (cursor: Cursor) => void); }
	if (w.clipboard !== null) { vh.useClipboard(w.clipboard as TextClipboard); }
	if (w.setEditCommands !== null) { vh.onEditCommands(w.setEditCommands as (commands: EditAction[]) => void); }
	vh.setLayers((): AreaLayer[] => {
		const order: AreaLayer[] = [];
		for (const d of layersInPaintOrder(vh, hub.layers(), area.painted)) { order.push(d.layer); }
		for (const layer of nestedLayers(area)) {
			if (!vh.layerShown(layer.anchor)) { continue; }
			let at = order.length;
			while (at > 0 && vh.layerAfter(order[at - 1], layer)) { at -= 1; }
			order.splice(at, 0, layer);
		}
		return order;
	});
	return {
		host: vh.host,
		root: vh.root as unknown as HostNode,
		hub,
		release: (): void => {
			unregister();
			leaveWaits();
			dropCaptures(area, "the area was released before its next frame was drawn");
			dropQueuedInput(area);
			hub.handle.exitPointerLock();
			scriptedTouches = scriptedTouches.filter((entry: ScriptedTouch): boolean => entry.area !== area);
			vh.close();
			w.released(area);
		},
	};
}

const AREA_LISTENS = "the area has pointer listeners of its own, outside any scope";

// Listeners on the window's area itself, not those its nested <Void>s pass on.
function listensItself(a: WindowArea): boolean {
	const relayed = a.subs.filter((s: SubArea): boolean => s.relays()).length;
	return a.hub.pointerListeners() > (relayed as int32);
}

function insideNode(vh: VoidHost, node: VoidNode, top: VoidNode): boolean {
	let at: VoidNode | null = node;
	while (at !== null && at !== top) { at = vh.tree.parentOf(at as VoidNode); }
	return at !== null;
}

function openSubArea(a: WindowArea, node: HostNode): VoidArea {
	const n = node as VoidNode;
	const parent = a.hub;
	let sub: SubArea | null = null;
	const own = createAreaHub({
		pointerLock: areaLock(a.vh, node),
		initialPixelWidth: 0 as int32,
		initialPixelHeight: 0 as int32,
		requestFrame: parent.handle.requestFrame,
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {
			const at = n.ref.localToGlobal(vec2((pixelX as float32) / a.scale, (pixelY as float32) / a.scale));
			parent.handle.setImeRect(Math.round(at.x * a.scale) as int32, Math.round(at.y * a.scale) as int32, pixelW, pixelH);
		},
		enter: (mount: () => void): void => {
			parent.enter((): void => {
				getAreaImageContext().provider({
					value: accessor((): ImageMaker | null => (anchor: LayerAnchor): AreaImage => {
						const at = sub as SubArea;
						const image = new AreaImage(a.vh, n, anchor, (): boolean => at.overScreen);
						at.images.push(image);
						return image;
					}),
					children: (host: Host, parent: HostNode, before: HostNode | null): void => { mount(); },
				})(a.vh.host, node, null);
			});
		},
	});
	const s = new SubArea(n, own);
	sub = s;
	const pointers = new Relay<AreaPointerEvent>(own.handle.onPointer, (): Unsubscribe => parent.handle.onPointer((e: AreaPointerEvent): void => {
		if (!a.vh.hearsScripted(n)) { return; }
		const at = n.ref.globalToLocal(vec2((e.pixelX as float32) / a.scale, (e.pixelY as float32) / a.scale));
		const x = (at.x * a.scale) as float64;
		const y = (at.y * a.scale) as float64;
		const inside = x >= 0.0 && y >= 0.0 && x < (own.handle.pixelWidth() as float64) && y < (own.handle.pixelHeight() as float64);
		const press = e.kind === AreaPointerKind.Button;
		const holder = a.vh.pointerLock();
		const takes = holder !== null ? holder === n : inside && a.vh.takesPointer(n);
		if (press && e.pressed && takes) { s.holds = true; }
		if (takes || s.holds) { own.pointer({ ...e, pixelX: x, pixelY: y }); }
		if ((press && !e.pressed) || (e.kind === AreaPointerKind.Leave && !dragOutlives(e))) { s.holds = false; }
	}));
	s.relays = (): boolean => pointers.count > 0;
	const keys = new Relay<AreaKeyEvent>(own.handle.onKey, (): Unsubscribe => parent.handle.onKey(own.key));
	const texts = new Relay<string>(own.handle.onText, (): Unsubscribe => parent.handle.onText(own.text));
	const preedits = new Relay<AreaPreedit>(own.handle.onPreedit, (): Unsubscribe => parent.handle.onPreedit(own.preedit));
	const focuses = new Relay<boolean>(own.handle.onFocus, (): Unsubscribe => parent.handle.onFocus(own.focus));
	const hub: AreaHub = {
		handle: {
			pixelWidth: own.handle.pixelWidth,
			pixelHeight: own.handle.pixelHeight,
			scale: own.handle.scale,
			onResize: own.handle.onResize,
			requestFrame: own.handle.requestFrame,
			onKey: (fn: (e: AreaKeyEvent) => void): Unsubscribe => listen<AreaKeyEvent>(keys, fn),
			onText: (fn: (e: string) => void): Unsubscribe => listen<string>(texts, fn),
			onPreedit: (fn: (e: AreaPreedit) => void): Unsubscribe => listen<AreaPreedit>(preedits, fn),
			onPointer: (fn: (e: AreaPointerEvent) => void): Unsubscribe => listen<AreaPointerEvent>(pointers, fn),
			onFocus: (fn: (e: boolean) => void): Unsubscribe => listen<boolean>(focuses, fn),
			setImeRect: own.handle.setImeRect,
			requestPointerLock: own.handle.requestPointerLock,
			exitPointerLock: own.handle.exitPointerLock,
			hasPointerLock: own.handle.hasPointerLock,
			onPointerLockChange: own.handle.onPointerLockChange,
		},
		enter: own.enter,
		addLayer: (layer: AreaLayer): Unsubscribe => own.addLayer(layer.hit === null ? layer : {
			...layer,
			hit: (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent): boolean => {
				const press = kind === AreaPointerKind.Button;
				const inside = n.ref.hitTest(vec2(x, y));
				if (!inside && !s.layerHolds && kind !== AreaPointerKind.Leave) { return false; }
				if (press) { s.layerHolds = e.pressed; }
				const at = n.ref.globalToLocal(vec2(x, y));
				return (layer.hit as (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent) => boolean)(at.x, at.y, kind, e);
			},
			keepsFinger: (x: float32, y: float32): boolean => {
				const keeps = layer.keepsFinger;
				if (keeps === null || !n.ref.hitTest(vec2(x, y))) { return false; }
				const at = n.ref.globalToLocal(vec2(x, y));
				return (keeps as (x: float32, y: float32) => boolean)(at.x, at.y);
			},
		}),
		layers: own.layers,
		framesAsked: own.framesAsked,
		layoutLayers: own.layoutLayers,
		prepareLayers: own.prepareLayers,
		drawLayers: own.drawLayers,
		key: own.key,
		text: own.text,
		preedit: own.preedit,
		pointer: own.pointer,
		pointerListeners: own.pointerListeners,
		textListeners: own.textListeners,
		focus: own.focus,
		resize: own.resize,
		pointerLockChanged: own.pointerLockChanged,
		close: own.close,
	};
	const measure = (): void => {
		if (n.disposed) { return; }
		const box = a.vh.describe(n);
		const width = Math.round(box.w * a.scale) as int32;
		const height = Math.round(box.h * a.scale) as int32;
		const handle = own.handle;
		if (width !== handle.pixelWidth() || height !== handle.pixelHeight() || a.scale !== handle.scale()) {
			own.resize({ pixelWidth: width, pixelHeight: height, scale: a.scale });
		}
	};
	addEvent(a.vh.host, node, "onLayout", (e: NeonEvent): void => { measure(); });
	addEvent(a.vh.host, node, "onPointerLockChange", (e: NeonEvent): void => { own.pointerLockChanged(); });
	a.subs.push(s);
	return {
		host: a.vh.host,
		root: node,
		hub,
		release: (): void => {
			drop<AreaPointerEvent>(pointers);
			drop<AreaKeyEvent>(keys);
			drop<string>(texts);
			drop<AreaPreedit>(preedits);
			drop<boolean>(focuses);
			const at = a.subs.indexOf(s);
			if (at >= 0) { a.subs.splice(at, 1); }
		},
	};
}

export function windowHost(w: AreaWindow): Host {
	let current: WindowArea | null = null;
	let openedBy: Computation | null = null;
	let pendingStyle: Style | null = null;

	const refuse = (what: string): void => {
		throw new Error(`${w.name} host: ${what}; the window holds exactly one <Void>`);
	};

	const placeChild = (parent: HostNode, child: HostNode, ref: HostNode | null): void => {
		const tag = asWindowNode(child).tag;
		if (asWindowNode(parent).tag === "window" && tag !== "void" && tag !== "") { refuse(`<${tag}> cannot be a child of the window`); }
		insertChild(parent, child, ref);
	};

	const openArea = (node: HostNode): VoidArea => {
		if (current !== null && (openedBy === null || !isParked(openedBy))) { refuse("a second <Void> was mounted"); }
		openedBy = createOwner();
		return openWindowArea({
			...w,
			opened: (area: WindowArea): void => {
				current = area;
				w.opened(area);
				when (hcr || testBuild) {
					setDevDriver({
						host: w.name,
						tree: (): DevNode => area.vh.snapshot(),
						pressAt: (x: float32, y: float32): void => {
							const px = (x * area.scale) as float64;
							const py = (y * area.scale) as float64;
							deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: px, pixelY: py, button: 1 as int32, pressed: true, dx: 0.0, dy: 0.0 });
							deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: px, pixelY: py, button: 1 as int32, pressed: false, dx: 0.0, dy: 0.0 });
							w.requestFrame();
						},
						type: (text: string): void => {
							deliverText(area, text);
							w.requestFrame();
						},
					});
				}
				if (pendingStyle !== null) {
					applyAreaStyle(area.vh, pendingStyle as Style);
					w.requestFrame();
				}
			},
			released: (area: WindowArea): void => {
				if (current === area) {
					current = null;
					when (hcr || testBuild) {
						setDevDriver(null);
					}
				}
				w.released(area);
			},
		});
	};

	return {
		createElement: (tag: string): HostNode => windowNode(tag),
		createText: (s: string): HostNode => {
			if (s !== "") { refuse(`text "${s}" cannot be a child of the window`); }
			return windowNode("");
		},
		setText: (node: HostNode, s: string): void => {
			if (s !== "") { refuse(`text "${s}" cannot be set on the window`); }
		},
		features: {
			setAttr: (node: HostNode, name: string, value: string): void => {},
			removeAttr: (node: HostNode, name: string): void => {},
			setStyle: (node: HostNode, style: Style): void => {
				pendingStyle = style;
				if (current !== null) {
					applyAreaStyle((current as WindowArea).vh, style);
					w.requestFrame();
				}
			},
			setStyleProp: null,
			setStyleClass: null,
			addEvent: (node: HostNode, name: string, handler: (e: NeonEvent) => void): void => {
				refuse(`${name} on the window element`);
			},
			voidArea: openArea,
			scrollTo: null,
			measureText: null,
		},
		append: (parent: HostNode, child: HostNode): void => { placeChild(parent, child, null); },
		insertBefore: placeChild,
		removeChild: (parent: HostNode, node: HostNode): void => {
			const n = asWindowNode(node);
			detach(n);
			n.freed = true;
		},
		parentOf: (node: HostNode): HostNode | null => {
			const p = asWindowNode(node).parent;
			return p === null ? null : p as unknown as HostNode;
		},
		release: (node: HostNode): void => {
			const n = asWindowNode(node);
			if (n.freed) { throw new Error("release: the node was removed, and removeChild already freed it"); }
			if (n.parent !== null) { throw new Error("release: the node still has a parent, and removeChild frees an attached node"); }
			n.freed = true;
		},
		nextSibling: (node: HostNode): HostNode | null => {
			const n = asWindowNode(node);
			if (n.parent === null) { return null; }
			const siblings = (n.parent as WindowNode).children;
			const at = siblings.indexOf(n);
			return at + 1 < siblings.length ? siblings[at + 1] as unknown as HostNode : null;
		},
		firstChild: (node: HostNode): HostNode | null => {
			const n = asWindowNode(node);
			return n.children.length > 0 ? n.children[0] as unknown as HostNode : null;
		},
		cloneNode: null,
	};
}

export function printable(text: string): boolean {
	if (text.length === 0) { return false; }
	const c = text.charCodeAt(0);
	return c >= 32 && c !== 127;
}

export function areaKeyEvent(e: AreaKeyEvent, code: string, composing: boolean): NeonEvent {
	const ev = neonEvent(e.action === AreaKeyAction.Release ? "keyup" : "keydown");
	ev.code = code;
	setEventMods(ev, e.mods);
	ev.repeat = e.action === AreaKeyAction.Repeat;
	ev.isComposing = composing;
	ev.scancode = e.scancode;
	ev.consumedMods = (e.consumedMods as uint16) as number;
	ev.unshifted = e.unshifted;
	ev.text = e.text;
	ev.imeHandled = e.imeHandled;
	if (printable(e.text)) { ev.key = e.text; }
	else if (e.unshifted >= (32 as int32) && e.unshifted !== (127 as int32)) { ev.key = String.fromCharCode(e.unshifted); }
	else { ev.key = code; }
	return ev;
}

function chordBack(e: AreaKeyEvent, code: string): boolean {
	const mods = e.mods;
	if (mods.has(AreaKeyMod.Ctrl) || mods.has(AreaKeyMod.Shift)) { return false; }
	when (macos) {
		return code === "BracketLeft" && mods.has(AreaKeyMod.Super) && !mods.has(AreaKeyMod.Alt);
	}
	return code === "ArrowLeft" && mods.has(AreaKeyMod.Alt) && !mods.has(AreaKeyMod.Super);
}

// W3C asks for a way out that the app cannot take away, and names Esc. As in Chromium (exclusive_access_manager.cc), it
// takes no modifier and the content does not hear it.
function leavesLock(a: WindowArea, e: AreaKeyEvent, code: string): boolean {
	const held = [AreaKeyMod.Shift, AreaKeyMod.Ctrl, AreaKeyMod.Alt, AreaKeyMod.Super];
	return code === "Escape" && e.action === AreaKeyAction.Press && !held.some((m: AreaKeyMod): boolean => e.mods.has(m)) && a.vh.pointerLock() !== null;
}

export function deliverKey(a: WindowArea, e: AreaKeyEvent, code: string): NeonEvent {
	if (leavesLock(a, e, code)) {
		drainInput(a);
		flush((): void => { exitLock(a.vh.host.features.pointerLock, a.vh.pointerLock()); });
		return areaKeyEvent(e, code, a.composing);
	}
	const ev = areaKeyEvent(e, code, a.composing);
	const first = a.onKey;
	if (first !== null) {
		drainInput(a);
		flush((): void => { first(ev); });
		if (ev.propagationStopped) { return ev; }
	}
	a.hub.key(e);
	drainInput(a);
	flush((): void => { dispatchKey(a, e, ev, true); });
	return ev;
}

// Option and AltGr that choose the letter are not chords: the window says they went into the text.
function typesText(e: AreaKeyEvent): boolean {
	const held = e.mods.difference(e.consumedMods);
	return !held.has(AreaKeyMod.Ctrl) && !held.has(AreaKeyMod.Alt) && !held.has(AreaKeyMod.Super);
}

function dispatchKey(a: WindowArea, e: AreaKeyEvent, ev: NeonEvent, goesBack: boolean): void {
	if (e.action === AreaKeyAction.Release) {
		a.vh.keyUp(ev);
		return;
	}
	a.vh.keyDown(ev);
	if (ev.defaultPrevented) { return; }
	if (goesBack && e.action === AreaKeyAction.Press && !ev.propagationStopped && chordBack(e, ev.code)) {
		dispatchHardwareBackPress();
		return;
	}
	if (printable(e.text) && typesText(e)) { a.vh.commitText(e.text); }
}

function captureKind(e: AreaPointerEvent): CaptureKind | null {
	if (e.kind === AreaPointerKind.Motion) { return CaptureKind.Move; }
	if (e.kind === AreaPointerKind.Wheel) { return CaptureKind.Wheel; }
	if (e.kind === AreaPointerKind.Button && e.button !== DESKTOP_BACK_BUTTON) { return e.pressed ? CaptureKind.Down : CaptureKind.Up; }
	if (e.kind === AreaPointerKind.Leave) { return CaptureKind.Leave; }
	return null;
}

type ScriptedTouchDelivery = (phase: TouchStep, x: float32, y: float32, at: float64 | null, mods: BitSet<AreaKeyMod>) => void;

interface ScriptedTouch {
	area: WindowArea;
	deliver: ScriptedTouchDelivery;
}

let scriptedTouches: ScriptedTouch[] = [];

// An area's touch gesture (sokol touch.ms) says how a scripted touch reaches it, so a dev scope can drive one.
export function setScriptedTouch(a: WindowArea, deliver: ScriptedTouchDelivery): void {
	scriptedTouches = scriptedTouches.filter((entry: ScriptedTouch): boolean => entry.area !== a);
	scriptedTouches.push({ area: a, deliver });
}

function scriptedTouchOf(a: WindowArea): ScriptedTouchDelivery | null {
	for (const entry of scriptedTouches) {
		if (entry.area === a) { return entry.deliver; }
	}
	return null;
}

export function deliverPointer(a: WindowArea, e: AreaPointerEvent): void {
	if (e.kind !== AreaPointerKind.Leave) { takePointer(a.vh); }
	const kind = captureKind(e);
	if (kind !== null && captureInput(a.vh, kind as CaptureKind, (e.pixelX as float32) / a.scale, (e.pixelY as float32) / a.scale, e.button)) { return; }
	endHover(a.vh, "pointer");
	if (e.kind === AreaPointerKind.Motion || e.kind === AreaPointerKind.Wheel) {
		if (keptFromContent(a, e)) { return; }
		a.hub.pointer(e);
		queueContinuous(a, e);
		return;
	}
	deliverFramePointer(a, e);
}

export function deliverFramePointer(a: WindowArea, e: AreaPointerEvent): void {
	if (keptFromContent(a, e)) { return; }
	a.hub.pointer(e);
	hearPointer(a, e);
}

function firstName(e: AreaPointerEvent): string | null {
	if (e.kind === AreaPointerKind.Motion) { return "onPointerMoveCapture"; }
	if (e.kind === AreaPointerKind.Wheel) { return "onWheelCapture"; }
	if (e.kind !== AreaPointerKind.Button || e.button === DESKTOP_BACK_BUTTON) { return null; }
	return e.pressed ? "onPointerDownCapture" : "onPointerUpCapture";
}

// Whether a capture handler kept the event from the content, before the listeners of a <Void> area hear it.
function keptFromContent(a: WindowArea, e: AreaPointerEvent): boolean {
	const name = firstName(e);
	if (name === null || !a.vh.hearsFirst(name as string)) { return false; }
	if (e.kind === AreaPointerKind.Button) { drainInput(a); }
	const motion = e.kind === AreaPointerKind.Motion;
	const wheel = e.kind === AreaPointerKind.Wheel;
	const per = motion || e.deltaMode === DOM_DELTA_PIXEL ? a.scale : 1.0 as float32;
	const kept = flush((): boolean => a.vh.pointerFirst(name as string, {
		type: motion ? "pointermove" : wheel ? "wheel" : e.pressed ? "pointerdown" : "pointerup",
		x: (e.pixelX as float32) / a.scale, y: (e.pixelY as float32) / a.scale,
		button: motion ? a.held : wheel ? 0 as int32 : e.button,
		pressed: motion ? a.held > (0 as int32) : e.pressed && !wheel,
		mods: (e.mods as uint16) as number,
		dx: wheel || motion ? (e.dx as float32) / per : 0.0, dy: wheel || motion ? (e.dy as float32) / per : 0.0, deltaMode: e.deltaMode, by: pointerTypeOf(e),
	}));
	if (kept && !motion && !wheel) { holdButton(a, e); }
	return kept;
}

function holdButton(a: WindowArea, e: AreaPointerEvent): void {
	if (e.pressed) { a.held = e.button; } else if (a.held === e.button) { a.held = 0 as int32; }
}

// A touch reaches the area's own listeners raw, as Flutter's Listener hears each pointer event before the gesture arena
// does (gestures/binding.dart:477-546 @f101991), and the nodes under it as React Native's touch events; the presses,
// focus and scrolls it makes come from the gestures touch.ms recognizes.
export function deliverRawPointer(a: WindowArea, e: AreaPointerEvent): void {
	flush((): void => { a.hub.pointer(e); });
}

export function deliverFingerTouch(a: WindowArea, phase: TouchPhase, pixelX: float64, pixelY: float64, mods: BitSet<AreaKeyMod>): void {
	drainInput(a);
	flush((): void => { a.vh.fingerTouch(phase, (pixelX as float32) / a.scale, (pixelY as float32) / a.scale, (mods as uint16) as number); });
}

export function deliverGesturePointer(a: WindowArea, e: AreaPointerEvent): void {
	if (!keptFromContent(a, e)) { hearPointer(a, e); }
}

function hearPointer(a: WindowArea, e: AreaPointerEvent): void {
	drainInput(a);
	flush((): void => { dispatchPointer(a, e); });
}

export function deliverDrop(a: WindowArea, pixelX: float64, pixelY: float64, files: string[], text: string): void {
	drainInput(a);
	flush((): void => { a.vh.drop((pixelX as float32) / a.scale, (pixelY as float32) / a.scale, files, text); });
}

function sameMods(x: AreaPointerEvent, y: AreaPointerEvent): boolean {
	return (x.mods as uint16) === (y.mods as uint16);
}

function queueContinuous(a: WindowArea, e: AreaPointerEvent): void {
	const n = a.queued.length;
	if (n > 0) {
		const last = a.queued[n - 1];
		if (e.kind === AreaPointerKind.Motion && last.kind === AreaPointerKind.Motion && sameMods(last, e)) {
			a.queued[n - 1] = { ...e, dx: last.dx + e.dx, dy: last.dy + e.dy };
			return;
		}
		if (e.kind === AreaPointerKind.Wheel && last.kind === AreaPointerKind.Wheel && last.deltaMode === e.deltaMode && sameMods(last, e)) {
			a.queued[n - 1] = { ...e, dx: last.dx + e.dx, dy: last.dy + e.dy };
			return;
		}
	}
	a.queued.push(e);
	if (n === 0) { a.inputFrame = requestInputFrame((time: number): void => { drainInput(a); }); }
}

export function drainInput(a: WindowArea): void {
	if (a.queued.length === 0) { return; }
	const due = a.queued;
	dropQueuedInput(a);
	flush((): void => {
		for (const e of due) { dispatchPointer(a, e); }
	});
}

function dropQueuedInput(a: WindowArea): void {
	a.queued = [];
	cancelFrame(a.inputFrame);
}

// A touch's leave is its cancel.
function dragOutlives(leave: AreaPointerEvent): boolean {
	return leave.device !== AreaPointerDevice.Touch;
}

function pointerTypeOf(e: AreaPointerEvent): string {
	return e.device === AreaPointerDevice.Touch ? "touch" : "mouse";
}

function dispatchPointer(a: WindowArea, e: AreaPointerEvent): void {
	if (e.kind === AreaPointerKind.Button && e.button === DESKTOP_BACK_BUTTON) {
		if (!e.pressed) { dispatchHardwareBackPress(); }
		return;
	}
	const x = (e.pixelX as float32) / a.scale;
	const y = (e.pixelY as float32) / a.scale;
	const mods = (e.mods as uint16) as number;
	const by = pointerTypeOf(e);
	if (e.kind === AreaPointerKind.Motion) {
		a.vh.pointerMove(x, y, a.held, a.held > (0 as int32), mods, (e.dx as float32) / a.scale, (e.dy as float32) / a.scale, by);
	} else if (e.kind === AreaPointerKind.Wheel) {
		if (e.deltaMode === DOM_DELTA_PIXEL) {
			a.vh.wheel(x, y, (e.dx as float32) / a.scale, (e.dy as float32) / a.scale, DOM_DELTA_PIXEL, mods);
		} else if (e.deltaMode === DOM_DELTA_LINE) {
			a.vh.wheel(x, y, e.dx as float32, e.dy as float32, DOM_DELTA_LINE, mods);
		} else {
			throw new Error(`a wheel event reached the area with deltaMode ${e.deltaMode}, which is neither pixels nor lines`);
		}
	} else if (e.kind === AreaPointerKind.Button && e.pressed) {
		a.held = e.button;
		a.vh.pointerDown(x, y, e.button, mods, by);
	} else if (e.kind === AreaPointerKind.Button) {
		if (a.held === e.button) { a.held = 0 as int32; }
		a.vh.pointerUp(x, y, e.button, mods, by);
	} else if (e.kind === AreaPointerKind.Leave && a.held !== (0 as int32) && dragOutlives(e)) {
		a.vh.pointerLeave();
	} else if (e.kind === AreaPointerKind.Leave) {
		a.held = 0 as int32;
		a.vh.pointerCancel();
	}
}

export function deliverText(a: WindowArea, text: string): void {
	a.hub.text(text);
	drainInput(a);
	flush((): void => { a.vh.textInput(text); });
}

export function deliverPaste(a: WindowArea, text: string): void {
	drainInput(a);
	flush((): void => { a.vh.pasteText(text); });
}

export function deliverEditCommand(a: WindowArea, action: EditAction): void {
	drainInput(a);
	flush((): void => { a.vh.editCommand(action); });
}

export function deliverPreedit(a: WindowArea, text: string, cursor: int32): void {
	a.hub.preedit({ text, cursor });
	drainInput(a);
	a.composing = text.length > 0;
	flush((): void => { a.vh.composeText(text, cursor); });
}

function sizeArea(a: WindowArea, width: int32, height: int32, scale: float64): void {
	drainInput(a);
	a.width = width;
	a.height = height;
	a.scale = scale as float32;
}

export function deliverResize(a: WindowArea, width: int32, height: int32, scale: float64): void {
	sizeArea(a, width, height, scale);
	publishScale(scale, 1);
	publishWindow(a.logicalWidth(), a.logicalHeight());
	a.hub.resize({ pixelWidth: width, pixelHeight: height, scale: a.scale });
}

export function deliverAreaResize(a: WindowArea, width: int32, height: int32, scale: float64): void {
	sizeArea(a, width, height, scale);
	a.hub.resize({ pixelWidth: width, pixelHeight: height, scale: a.scale });
}

export function logicalWidth(this a: WindowArea): float32 { return (a.width as float32) / a.scale; }
export function logicalHeight(this a: WindowArea): float32 { return (a.height as float32) / a.scale; }

// With a keyboard on the screen, text input is that keyboard and stays away until a field takes the focus. With a real one it
// is the input method alone, which an area without a focused View keeps for its own onText.
export function syncTextInput(a: WindowArea, set: (on: boolean) => void, softKeyboard: boolean = true): void {
	const wants = a.vh.imeRect() !== null || (!softKeyboard && a.vh.focused() === null);
	if (wants === a.textInput) { return; }
	a.textInput = wants;
	set(wants);
}

export function syncStatusBar(a: WindowArea, set: (hidden: boolean, barStyle: string) => void): void {
	const wants = a.vh.statusBar();
	if (wants === null) { return; }
	const { hidden, barStyle } = wants as StatusBarLook;
	const told = a.statusBar;
	if (told !== null && (told as StatusBarLook).hidden === hidden && (told as StatusBarLook).barStyle === barStyle) { return; }
	a.statusBar = wants;
	set(hidden, barStyle);
}

export function deliverFocus(a: WindowArea, focused: boolean): void {
	a.hub.focus(focused);
	drainInput(a);
	flush((): void => {
		a.vh.setWindowFocus(focused);
		a.vh.pointerLock();
	});
}

export struct DueLayer {
	layer: AreaLayer;
	slot: NodeRef;
	rank: int32;
}

function rankOf(painted: NodeRef[], slot: NodeRef): int32 {
	for (let i = 0; i < painted.length; i += 1) {
		const p = painted[i];
		if (p.id.index === slot.id.index && p.id.generation === slot.id.generation) { return i as int32; }
	}
	return -1 as int32;
}

function spanPath(node: HostNode): int32[] {
	const path: int32[] = [];
	let at: HostNode = node;
	let up = SPAN_HOST.parentOf(at);
	while (up !== null) {
		let i: int32 = 0;
		let c = SPAN_HOST.firstChild(up as HostNode);
		while (c !== null && c !== at) {
			i += 1;
			c = SPAN_HOST.nextSibling(c as HostNode);
		}
		path.push(i);
		at = up as HostNode;
		up = SPAN_HOST.parentOf(at);
	}
	path.reverse();
	return path;
}

function spanOrder(a: HostNode, b: HostNode): number {
	const x = spanPath(a);
	const y = spanPath(b);
	for (let i = 0; i < x.length && i < y.length; i += 1) {
		if (x[i] !== y[i]) { return x[i] - y[i]; }
	}
	return x.length - y.length;
}

export function layersInPaintOrder(vh: VoidHost, layers: AreaLayer[], painted: NodeRef[]): DueLayer[] {
	const due: DueLayer[] = [];
	for (const layer of layers) {
		const slot = vh.layerSlot(layer.anchor);
		if (slot === null) { continue; }
		const rank = rankOf(painted, slot as NodeRef);
		if (rank < 0) { continue; }
		due.push({ layer, slot: slot as NodeRef, rank });
	}
	due.sort((x: DueLayer, y: DueLayer): number => x.rank !== y.rank ? x.rank - y.rank : spanOrder(x.layer.anchor.node, y.layer.anchor.node));
	return due;
}

function nestedLayers(a: WindowArea): AreaLayer[] {
	const all: AreaLayer[] = [];
	for (const s of a.subs) { for (const layer of s.hub.layers()) { all.push(layer); } }
	return all;
}

// The scenes of each nested <Void> at its own size, before the window's pass opens and whatever filter or tilt its image is then drawn through.
function drawNestedScenes(a: WindowArea): void {
	for (const s of a.subs.slice(0)) {
		if (s.overScreen) { continue; }
		const width = s.hub.handle.pixelWidth();
		const height = s.hub.handle.pixelHeight();
		if (width <= 0 || height <= 0) { continue; }
		const shown = s.hub.layers().filter((layer: AreaLayer): boolean => a.vh.layerShown(layer.anchor));
		if (shown.length === 0) { continue; }
		s.hub.layoutLayers(width, height);
		s.hub.prepareLayers(shown, width, height);
		s.hub.drawLayers((layer: AreaLayer): void => {});
		if (a.vh.scene.isClosed()) { return; }
	}
}

// Whether the node's clip takes something from the window: one around the whole of it, as a Stack's frame is, takes nothing.
function clipsWindow(a: WindowArea, n: VoidNode): boolean {
	if (n.clip === null) { return false; }
	const r = (n.clip as NodeRef).scroll().radii;
	if (r.topLeft > 0.0 || r.topRight > 0.0 || r.bottomRight > 0.0 || r.bottomLeft > 0.0) { return true; }
	const size = n.ref.content();
	const slack: float32 = 0.5 / a.scale;
	const holds = (x: float32, y: float32): boolean => {
		const at = n.ref.globalToLocal(vec2(x, y));
		return at.x >= -slack && at.y >= -slack && at.x <= size.w + slack && at.y <= size.h + slack;
	};
	const right = (fbWidth() as float32) / a.scale;
	const bottom = (fbHeight() as float32) / a.scale;
	return !(holds(0.0, 0.0) && holds(right, 0.0) && holds(0.0, bottom) && holds(right, bottom));
}

// A scene whose way to the window clips, fades, filters, turns or scrolls nothing looks the same without an image.
function plainToWindow(a: WindowArea, layer: AreaLayer): boolean {
	if (layer.anchor.inText) { return false; }
	let n: VoidNode | null = layer.anchor.node as VoidNode;
	while (n !== null) {
		const at = n as VoidNode;
		if (clipsWindow(a, at) || at.scroller !== null || at.filterCss !== null || at.transform3d !== null || at.ref.paint().alpha !== 1.0) { return false; }
		n = a.vh.tree.parentOf(at);
	}
	return true;
}

function fillsWindow(a: WindowArea, s: SubArea): boolean {
	const width = fbWidth();
	const height = fbHeight();
	if (s.hub.handle.pixelWidth() !== width || s.hub.handle.pixelHeight() !== height) { return false; }
	const size = s.node.ref.content();
	const corner = (x: float32, y: float32): boolean => {
		const at = s.node.ref.localToGlobal(vec2(x, y));
		return Math.abs(at.x - x) * a.scale < 0.5 && Math.abs(at.y - y) * a.scale < 0.5;
	};
	return corner(0.0, 0.0) && corner(size.w, 0.0) && corner(0.0, size.h);
}

// The one nested <Void> whose scenes draw straight over the window's pass, as the window's own do: an image took a
// 3D table on a phone under 60 fps (Mali-G615, 2670x1200, 2026-12-23). Two areas with scenes keep their images, because one hub draws its layers in one run.
function overScreenArea(a: WindowArea): SubArea | null {
	let only: SubArea | null = null;
	let alone = a.hub.layers().length === 0;
	for (const s of a.subs) {
		if (s.hub.layers().length === 0) { continue; }
		if (only !== null) { alone = false; }
		only = s;
	}
	const s = only;
	const found = alone && s !== null && fillsWindow(a, s) &&
		s.hub.layers().every((layer: AreaLayer): boolean => a.vh.layerShown(layer.anchor) && plainToWindow(a, layer));
	for (const other of a.subs) {
		const over = found && other === s;
		if (over && !other.overScreen) {
			other.images = other.images.filter((image: AreaImage): boolean => !image.closed);
			for (const image of other.images) { image.hide(); }
		}
		other.overScreen = over;
	}
	return found ? s : null;
}

export function drawArea(a: WindowArea): boolean {
	a.vh.layout(a.logicalWidth(), a.logicalHeight(), a.scale);
	const scene = a.vh.scene;
	if (scene.isClosed()) { return false; }
	const over = overScreenArea(a);
	const hub = over === null ? a.hub : over.hub;
	drawNestedScenes(a);
	if (scene.isClosed()) { return false; }
	if (hub.layers().length === 0) {
		const dpi = dpiScale();
		const w = (fbWidth() as float32) / dpi;
		const h = (fbHeight() as float32) / dpi;
		scene.prepare(w, h, dpi);
		when (voidProfiler) { profilerPrepare(w, h, dpi); }
		scene.beginScreen();
		scene.drawScreen();
		when (voidProfiler) { profilerDraw(); }
		endPass();
		commitDrawn(a);
		return true;
	}
	const width = fbWidth();
	const height = fbHeight();
	const dpi = dpiScale();
	hub.layoutLayers(width, height);
	if (scene.isClosed()) { return false; }
	for (const layer of hub.layers()) { a.vh.layerSlot(layer.anchor); }
	scene.prepare((width as float32) / dpi, (height as float32) / dpi, dpi);
	when (voidProfiler) { profilerPrepare((width as float32) / dpi, (height as float32) / dpi, dpi); }
	a.painted = scene.paintedSlots();
	const due = layersInPaintOrder(a.vh, hub.layers(), a.painted);
	const order: AreaLayer[] = [];
	for (const d of due) { order.push(d.layer); }
	hub.prepareLayers(order, width, height);
	if (scene.isClosed()) { return false; }
	scene.beginScreen();
	hub.drawLayers((layer: AreaLayer): void => { scene.drawScreenUntil(due[order.indexOf(layer)].slot); });
	scene.drawScreen();
	when (voidProfiler) { profilerDraw(); }
	endPass();
	commitDrawn(a);
	return true;
}

function commitDrawn(a: WindowArea): void {
	a.drawn += 1;
	const due = a.captures;
	a.captures = [];
	const frame: AreaFrame = { frame: a.drawn, pixelWidth: fbWidth(), pixelHeight: fbHeight(), scale: dpiScale() };
	a.capturing = true;
	try {
		for (const c of due) { c.drawn(frame); }
	} finally {
		a.capturing = false;
		commit();
	}
	for (const c of due) { c.committed(); }
}

export function captureNextFrame(a: WindowArea, capture: AreaCapture, requestFrame: () => void): void {
	a.captures.push(capture);
	requestFrame();
}

function dropCaptures(a: WindowArea, why: string): void {
	const due = a.captures;
	a.captures = [];
	for (const c of due) { c.dropped(why); }
}


export function readDrawnFrame(a: WindowArea, out: Span<uint8>): AreaReadRefusal | null {
	return readDrawnRect(a, 0, 0, fbWidth(), fbHeight(), out);
}

export function readDrawnRect(a: WindowArea, x: int32, y: int32, width: int32, height: int32, out: Span<uint8>): AreaReadRefusal | null {
	if (!a.capturing) { return AreaReadRefusal.OutsideDrawn; }
	if (out.length !== width * height * 4) { return AreaReadRefusal.WrongSize; }
	return readScreenInFrame(x, y, width, height, out);
}

when (emcc || js) {
	function readScreenInFrame(x: int32, y: int32, width: int32, height: int32, out: Span<uint8>): AreaReadRefusal | null { return AreaReadRefusal.Unsupported; }
} else {
	function readScreenInFrame(x: int32, y: int32, width: int32, height: int32, out: Span<uint8>): AreaReadRefusal | null {
		return doorReadScreenRect(x, y, width, height, out) === 1 ? null : AreaReadRefusal.ReadFailed;
	}
}
