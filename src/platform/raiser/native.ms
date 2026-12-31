import {
	createInterpreter, evalModule, selectRoutine, callRoutine, implementRoutine, saveProgram, loadProgram, spawnProgram,
	reloadProgram, reloadProgramInPlace, closeInterpreter,
	runDueTimers, runReadyWork, nextTimerDelayMs, nextTimerDueMs, pendingHostPromises, unboxValue, boxValue,
	Interpreter, Routine, Diagnostic, System, RaiserValue, RaiserValueKind, RaiserHostValue,
	boxInt, boxFloat, boxBool, boxVoid, unboxInt, unboxFloat, unboxString, unboxBool,
	hostValue, hostString, hostObject, hostArray, HostCall, HostDeclaration, HostRoutine, declareRoutine, linkNatives,
} from "msc/embed/index";
import { LoadError } from "msc/embed/load";
import { heapObjectFieldCount, heapObjectFieldNameAt, heapObjectFieldValueAt } from "msc/raiser/value";
import { NativeLibrary } from "msc/raiser/nativeLibrary";
import { applyProjectConfig, ProjectOverlay } from "msc/compiler/options";
import { builtNeonRoot } from "./here";
import { ErrorSeverity } from "msc/module/graph";
import { Host, HostNode, NeonNode, TextSpan, TextMeasure, MeasureRect, MeasureError, VoidArea } from "../../render/hostTypes";
import { Cursor, Style, emptyStyle, parseImageCursor, setStyleField } from "../../render/style";
import { styleTable } from "../../macros/style/fields";
import { NeonEvent, neonEvent } from "../../render/event";
import { requestLock, exitLock, holdsLock } from "../../render/pointerLock";
import { Row, place, makeRow, mountApart, removeRow } from "../../render/reconcile";
import { Accessor, createSignal, Setter, untrack } from "../../core/signal";
import { createRoot, runWithOwner } from "../../core/owner";
import { requestFrame, cancelFrame } from "../../animation/frame";
import { onCleanup } from "../../core/cleanup";
import { flush, createOwner } from "../../core/runtime";
import { Cleanup, Dispose } from "../../core/types";
import {
	NO_NODE, NO_HANDLER, REGION, REGION_END, GENERATIONS, MEASURE_ERRORS,
	CAN_PARAGRAPH, CAN_FOCUS, CAN_SCROLL_TO, CAN_MEASURE_TEXT, CAN_MEASURE_IN_WINDOW, CAN_MEASURE_LAYOUT, CAN_VOID_AREA, CAN_POINTER_LOCK,
	PropKind, handleAt, handleIndex, handleGeneration,
	AREA_RESIZE, AREA_FOCUS, AREA_POINTER, AREA_KEY, AREA_TEXT, AREA_PREEDIT, LOCK_ANSWER,
	areaResizeEvent, areaFocusEvent, areaPointerEvent, areaKeyEvent, areaTextEvent, areaPreeditEvent,
	WINDOW_CHANGE, GuestWindow, windowNumbers,
} from "./wire";
import {
	WindowDimensions, useMainWindowDimensions, useColorScheme, useKeyboard, useSafeAreaInsets,
} from "../../render/environment";
import { usePixelRatio, useFontScale } from "../../api/dimensions";
import { createRenderEffect, onSettled } from "../../core/effect";
import {
	AreaResize, AreaPointerEvent, AreaKeyEvent, AreaPreedit, Unsubscribe,
} from "../../render/voidAreaHandle";
import {
	GuestScene3D, gltfMaterialsOf, sceneRegion, mountGuestScene, closeGuestScene, settleLeaving, setNumbers, setText as setPropText, setMesh, setHandler,
} from "./scene3dHost";
import { Pointer3DEvent } from "../../components/scene3d/pointer";
import { homeDir } from "std/os";
import { readFileBytes } from "../../../../void/src/assets/imageFile";
import { AssetUrl, assetUrlScope } from "../../render/assetScope";
import { Loads } from "../../render/assetHolder";
import { GuestSounds, GuestVoice, hostCapture } from "./guestSounds";
import { originTopLeft } from "../../../../void/src/gpu/door";
import { createObjectURL, revokeObjectURL } from "../../../../void/src/loader/file";
import { setAreaClockSource, setNodeClock } from "../../render/voidClock";
import { setContext } from "../../render/context";
import { DeclaredFace, FontFaceScope, fontFaceScope, declareFaces, faceArrived, pendingFaces } from "../../render/fontFaceScope";
import { FaceRequest, checkedFace } from "../../render/fontFace";
import { AreaFace, getAreaFaceContext } from "../void/areaFace";
import { faceOfFamily } from "../void/fontFaces";
import { realpath, exists, isAbsolute } from "std/fs";

export {
	Diagnostic, RaiserHostValue, hostValue, hostString, hostObject, hostArray, boxInt, boxFloat, boxBool, unboxInt,
} from "msc/embed/index";
import { removeAttr, setAttr } from "../../render/hostAttrs";
import { addEvent } from "../../render/hostEvents";
import { focusOf } from "../../render/hostFocus";
import { measureInWindowOf, measureLayoutOf, measureTextOf } from "../../render/hostMeasure";
import { scrollToOf } from "../../render/hostScroll";
import { setStyle } from "../../render/hostStyle";

const STYLE_KINDS: Map<string, string> = new Map<string, string>(styleTable().map((row: string[]): [string, string] => [row[0], row[2]]));

interface HeldAsset {
	bytes: Buffer;
	stamp: string;
	url: string;
}

export class GuestProgram {
	nextFaceScope: int32 = 1;
	interp: Interpreter;
	hostRoutines: HostRoutine[] = [];
	natives: NativeLibrary | null = null;
	system: System | null;
	root: string = ".";
	overlay: ProjectOverlay | null = null;
	configured: Interpreter | null = null;
	generation: int32 = 0;
	dispatch: Routine | null = null;
	dispose: Routine | null = null;
	slots: SlotHandle[] = [];
	places: Place[] = [];
	wake: number = -1;
	wokeRunning: boolean = false;
	assetUrls: Map<string, HeldAsset> = new Map<string, HeldAsset>();
	assetHolds: Map<int32, Loads> = new Map<int32, Loads>();
	nextAssetHold: int32 = 1;
	sounds: GuestSounds = new GuestSounds((): number => nowOf(this));
	running: boolean = false;
	waitingEvents: WaitingEvent[] = [];
	// The event its handler is running for.
	heard: NeonEvent | null = null;
	delivering: boolean = false;
	origin: number = performance.now();
	lastNow: number = 0;
	held: boolean = false;
	heldNow: number = 0;
	heldAt: number = 0;
	epoch: number = 0;
	frameWanted: boolean = false;
	hostFrame: int32 | null = null;
	framed: boolean = false;
	lastFrame: number = 0;
	closed: boolean = false;
	hostMotions: (() => float64 | null)[] = [];
	unclock: () => void = (): void => {};
	onError: (message: string) => void = (message: string): void => { throw new Error(message); };
	onPlace: (name: string, host: Host, node: HostNode) => void = (name: string, host: Host, node: HostNode): void => {};
	onPlaceGone: (name: string) => void = (name: string): void => {};

	constructor(interp: Interpreter, system: System | null) {
		this.interp = interp;
		this.system = system;
	}
}

export enum SlotOutcome {
	Mounted,
	EvalFailed,
	MissingExports,
	MissingView,
	ViewThrew,
}

export enum SlotShown {
	Nothing,
	Guest,
	InertGuest,
	Fallback,
}

export interface SlotRoot {
	key: int32;
	generation: int32;
}

export interface SlotStatus {
	outcome: SlotOutcome;
	shown: SlotShown;
	root: SlotRoot | null;
}

export class SlotHandle {
	program: GuestProgram;
	view: string;
	args: RaiserHostValue[];
	host: Host;
	start: HostNode;
	end: HostNode;
	fallback: NeonNode | null;
	sceneView: NeonNode | null;
	face: AreaFace | null;
	root: BridgeRoot | null = null;
	fallbackRow: Row | null = null;
	disposeFallback: Dispose | null = null;
	outcome: SlotOutcome = SlotOutcome.Mounted;
	closed: boolean = false;
	owned: boolean = false;
	box: Accessor<WindowDimensions | null>;
	setBox: Setter<WindowDimensions | null>;

	constructor(
		program: GuestProgram,
		view: string,
		args: RaiserHostValue[],
		host: Host,
		start: HostNode,
		end: HostNode,
		fallback: NeonNode | null,
		sceneView: NeonNode | null,
		face: AreaFace | null,
		known: WindowDimensions | null,
	) {
		this.program = program;
		this.view = view;
		this.args = args;
		this.host = host;
		this.start = start;
		this.end = end;
		this.fallback = fallback;
		this.sceneView = sceneView;
		this.face = face;
		const [box, setBox] = createSignal<WindowDimensions | null>(known, { ownedWrite: true });
		this.box = box;
		this.setBox = setBox;
	}
}

class SpanFeed {
	write: Setter<TextSpan[]>;
	dispose: Dispose;

	constructor(write: Setter<TextSpan[]>, dispose: Dispose) {
		this.write = write;
		this.dispose = dispose;
	}
}

class Place {
	name: string;
	root: BridgeRoot;
	node: HostNode;
	announced: boolean = false;
	refused: boolean = false;

	constructor(name: string, root: BridgeRoot, node: HostNode) {
		this.name = name;
		this.root = root;
		this.node = node;
	}
}

class BridgeRoot {
	key: int32;
	program: GuestProgram;
	generation: int32;
	slot: SlotHandle | null;
	host: Host;
	region: HostNode | null = null;
	outer: BridgeRoot | null = null;
	face: AreaFace | null = null;
	subs: BridgeRoot[] = [];
	area: VoidArea | null = null;
	scene: GuestScene3D | null = null;
	nodes: (HostNode | null)[] = [];
	generations: int32[] = [];
	idle: int32[] = [];
	handles: Map<HostNode, int32> = new Map<HostNode, int32>();
	feeds: Map<int32, SpanFeed> = new Map<int32, SpanFeed>();
	places: Map<int32, Place> = new Map<int32, Place>();
	guestHearsError: Set<HostNode> = new Set<HostNode>();
	errorsRouted: Set<HostNode> = new Set<HostNode>();
	faceScopes: Map<int32, FontFaceScope> = new Map<int32, FontFaceScope>();
	areaFeeds: Map<string, Unsubscribe> = new Map<string, Unsubscribe>();
	windowFeed: Dispose | null = null;
	windowRead: string = "";
	live: boolean = true;

	constructor(key: int32, program: GuestProgram, host: Host, slot: SlotHandle | null) {
		this.key = key;
		this.program = program;
		this.generation = program.generation;
		this.slot = slot;
		this.host = host;
		this.nodes.push(null);
		this.generations.push(0);
		this.nodes.push(slot === null ? null : (slot as SlotHandle).end);
		this.generations.push(0);
		if (slot !== null) {
			this.handles.set((slot as SlotHandle).end, REGION_END);
			this.face = (slot as SlotHandle).face;
		}
	}
}

function endOf(r: BridgeRoot): HostNode | null {
	const slot = r.slot;
	return slot === null ? null : (slot as SlotHandle).end;
}

const bridgeRoots = new Map<int32, BridgeRoot>();
const openSlots: SlotHandle[] = [];
const openGuests: GuestProgram[] = [];
let nextKey: int32 = 1;
let calling: GuestProgram | null = null;
let registered = false;

interface WaitingEvent {
	root: BridgeRoot;
	handler: int32;
	name: string;
	event: NeonEvent;
	hit: Pointer3DEvent | null;
}

function guestCall<T>(p: GuestProgram, run: () => T): T {
	if (p.running) { throw new Error("a native event re-entered its guest interpreter while a guest call was running"); }
	const outer = calling;
	calling = p;
	p.running = true;
	try {
		return run();
	} finally {
		p.running = false;
		calling = outer;
		if (outer === null) { settleLeaving(); }
		if (p.wokeRunning) {
			p.wokeRunning = false;
			arm(p);
		}
		deliverWaiting(p);
	}
}

function guestCallOfAll<T>(programs: GuestProgram[], run: () => T): T {
	if (programs.length === 0) { return run(); }
	return guestCall(programs[0], (): T => guestCallOfAll(programs.slice(1), run));
}

// An event the host fires while its guest's own call is on the stack (a scrollTo, measure or focus that settles at
// once) waits until that call returns and is then delivered in order, as a browser queues it after the running script.
function deliverWaiting(p: GuestProgram): void {
	if (p.delivering) { return; }
	p.delivering = true;
	try {
		while (p.waitingEvents.length > 0 && !p.running && !p.closed) {
			const next = p.waitingEvents.shift() as WaitingEvent;
			deliverEvent(next.root, next.handler, next.name, next.event, next.hit);
		}
	} finally {
		p.delivering = false;
	}
}

function disarm(p: GuestProgram): void {
	if (p.wake < 0) { return; }
	clearTimeout(p.wake);
	p.wake = -1;
}

function arm(p: GuestProgram): void {
	disarm(p);
	if (p.closed || p.held) { return; }
	const delay = nextTimerDelayMs(p.interp);
	if (delay < 0) { return; }
	p.wake = setTimeout((): void => {
		p.wake = -1;
		// Native code a guest call reaches may turn the host's loop before it returns (Void waiting for its default
		// font, void src/void2d/font.ms); the timers stay due and run once that call has returned.
		if (p.running) {
			p.wokeRunning = true;
			return;
		}
		pump(p);
	}, delay);
}

function runDue(p: GuestProgram, failures: string[]): void {
	let ran = runDueTimers(p.interp);
	while (!ran.ok) {
		failures.push(ran.error);
		ran = runDueTimers(p.interp);
	}
}

function pump(p: GuestProgram): void {
	const failures: string[] = [];
	guestCall(p, (): int32 => { runDue(p, failures); return 0; });
	arm(p);
	announce(p);
	for (const failure of failures) { p.onError(failure); }
}

// The promise jobs a call queued run before it returns, as a browser runs its microtasks after each task and before paint.
function invoke(p: GuestProgram, routine: Routine, args: RaiserHostValue[]): Result<RaiserHostValue, string> {
	const failures: string[] = [];
	const got = guestCall(p, (): Result<RaiserHostValue, string> => {
		const result = callRoutine(p.interp, routine, args);
		runDue(p, failures);
		return result;
	});
	arm(p);
	for (const failure of failures) { p.onError(failure); }
	return got;
}

function refuseClosed(p: GuestProgram, call: string): void {
	if (p.closed) { throw new Error(`${call} refused: its guest program was closed by closeGuest`); }
}

export function callGuest(p: GuestProgram, name: string, args: RaiserHostValue[]): Result<RaiserHostValue, string> {
	refuseClosed(p, "callGuest");
	const selected = selectRoutine(p.interp, name);
	if (!selected.ok) { return Result.err(selected.error); }
	const got = invoke(p, selected.value, args);
	announce(p);
	return got;
}

// Calls an export as Exact's state read does: no answered reply lands and no due timer fires around it.
export function readGuest(p: GuestProgram, name: string, args: RaiserHostValue[]): Result<RaiserHostValue, string> {
	refuseClosed(p, "readGuest");
	const selected = selectRoutine(p.interp, name);
	if (!selected.ok) { return Result.err(selected.error); }
	const got = guestCall(p, (): Result<RaiserHostValue, string> => callRoutine(p.interp, selected.value, args));
	arm(p);
	announce(p);
	return got;
}

function declaredTwice(name: string): string { return `the place ${name} was declared twice in one guest program`; }

// A name the embedder already holds is judged by announce, once the guest call is over: a rebuilt component declares its
// place anew before the old one leaves.
function declarePlace(r: BridgeRoot, handle: int32, name: string): void {
	const p = r.program;
	for (const other of p.places) {
		if (other.name === name && !other.announced && other.root.live && other.root.generation === r.generation) {
			throw new Error(declaredTwice(name));
		}
	}
	const place = new Place(name, r, nodeAt(r, handle));
	r.places.set(handle, place);
	p.places.push(place);
}

function announce(p: GuestProgram): void {
	for (const place of p.places.slice(0)) {
		if (place.announced || !place.root.live) { continue; }
		const holder = p.places.find((other: Place): boolean => other.announced && other.name === place.name);
		if (holder !== undefined) {
			if (holder.root.generation !== place.root.generation) {
				throw new Error(`the place ${place.name} is announced while an older root of this program still holds it`);
			}
			if (!place.refused) {
				place.refused = true;
				p.onError(`guest root ${place.root.key}: ${declaredTwice(place.name)}`);
			}
			continue;
		}
		place.announced = true;
		p.onPlace(place.name, place.root.host, place.node);
	}
}

function placeGone(r: BridgeRoot, handle: int32): void {
	const place = r.places.get(handle);
	if (place === undefined) { return; }
	r.places.delete(handle);
	const p = r.program;
	p.places.splice(p.places.indexOf(place), 1);
	if (!place.announced) { return; }
	p.onPlaceGone(place.name);
	for (const slot of openSlots) {
		if (slot.host.parentOf(slot.end) === place.node) {
			throw new Error(`the place ${place.name} still holds the slot for view ${slot.view} after onPlaceGone`);
		}
	}
}

function rootOf(args: RaiserValue[]): BridgeRoot {
	const key = unboxInt(args[0]) as int32;
	const r = bridgeRoots.get(key);
	if (r === undefined) { throw new Error(`a ui call names guest root ${key}, which is not mounted`); }
	if (r.program !== calling) { throw new Error(`a ui call names guest root ${key}, which belongs to another interpreter`); }
	return r;
}

function regionParent(r: BridgeRoot): HostNode {
	const region = r.region;
	if (region !== null) { return region as HostNode; }
	const parent = r.host.parentOf(endOf(r) as HostNode);
	if (parent === null) { throw new Error(`guest root ${r.key}: its slot is no longer in the tree`); }
	return parent as HostNode;
}

function nodeAt(r: BridgeRoot, handle: int32): HostNode {
	if (handle === REGION) { return regionParent(r); }
	const at = handleIndex(handle);
	const node = at < r.nodes.length ? r.nodes[at] : null;
	if (node === null || r.generations[at] !== handleGeneration(handle)) {
		throw new Error(`guest root ${r.key} holds no node ${handle}: it was freed or never made`);
	}
	return node as HostNode;
}

function nodeArg(r: BridgeRoot, args: RaiserValue[], index: int32): HostNode {
	return nodeAt(r, unboxInt(args[index]) as int32);
}

function handleOf(r: BridgeRoot, node: HostNode | null): int32 {
	if (node === null) { return NO_NODE; }
	const known = r.handles.get(node as HostNode);
	if (known !== undefined) { return known; }
	if (node === regionParent(r)) { return REGION; }
	throw new Error(`guest root ${r.key} reached a node outside its slot`);
}

function add(r: BridgeRoot, node: HostNode): RaiserValue {
	let at = r.nodes.length as int32;
	if (r.idle.length > 0) {
		at = r.idle.pop() as int32;
		r.nodes[at] = node;
	} else {
		r.nodes.push(node);
		r.generations.push(0);
	}
	const handle = handleAt(at, r.generations[at]);
	r.handles.set(node, handle);
	return boxInt(handle);
}

function collect(r: BridgeRoot, node: HostNode, freed: int32[]): void {
	const handle = r.handles.get(node);
	if (handle !== undefined) { freed.push(handle); }
	let child = r.host.firstChild(node);
	while (child !== null) {
		collect(r, child as HostNode, freed);
		child = r.host.nextSibling(child as HostNode);
	}
}

function forget(r: BridgeRoot, handle: int32): void {
	const place = r.places.get(handle);
	if (place !== undefined) {
		throw new Error(`the place ${place.name} was freed without its onPlaceGone notice`);
	}
	const at = handleIndex(handle);
	const node = r.nodes[at];
	if (node !== null) {
		r.handles.delete(node as HostNode);
		r.guestHearsError.delete(node as HostNode);
		r.errorsRouted.delete(node as HostNode);
	}
	r.nodes[at] = null;
	r.generations[at] = (r.generations[at] + 1) % GENERATIONS;
	r.idle.push(at);
	const feed = r.feeds.get(at);
	if (feed !== undefined) {
		r.feeds.delete(at);
		feed.dispose();
	}
}

function freedList(call: HostCall, freed: int32[]): RaiserValue {
	const items: RaiserHostValue[] = [];
	for (const handle of freed) { items.push(hostValue(boxInt(handle))); }
	return boxValue(call, hostArray(items));
}

function removeFrom(r: BridgeRoot, parent: HostNode, node: HostNode): int32[] {
	const freed: int32[] = [];
	collect(r, node, freed);
	for (const handle of freed) { placeGone(r, handle); }
	r.host.removeChild(parent, node);
	for (const handle of freed) { forget(r, handle); }
	return freed;
}

function styleOf(v: RaiserHostValue): Style {
	if (v.root.kind != RaiserValueKind.Object) { throw new Error(`a guest style is a value of kind ${v.root.kind.toString()}, not an object`); }
	const style = emptyStyle();
	const handle = v.root.intVal;
	const count = heapObjectFieldCount(v.objectHeap, handle);
	for (let i: int32 = 0; i < count; i += 1) {
		const value = heapObjectFieldValueAt(v.arrayHeap, v.objectHeap, handle, i);
		if (value.kind == RaiserValueKind.Nil) { continue; }
		const name = heapObjectFieldNameAt(v.objectHeap, handle, i);
		const takes = STYLE_KINDS.get(name);
		if (takes === undefined) { continue; }
		if ((takes == "gridTemplate" || takes == "gridTracks" || takes == "gridAreas")
			&& (value.kind == RaiserValueKind.Object || value.kind == RaiserValueKind.Array)) {
			throw new Error("a guest style sets " + name + ", a track list the guest bridge does not carry: use a host-side style");
		}
		if (value.kind == RaiserValueKind.String) {
			const written: RaiserHostValue = { root: value, arrayHeap: v.arrayHeap, objectHeap: v.objectHeap };
			setStyleField(style, name, written.text());
		} else if (value.kind == RaiserValueKind.Int || value.kind == RaiserValueKind.Float) {
			setStyleField(style, name, unboxFloat(value));
		}
	}
	return style;
}

function vecValue(x: float32, y: float32, z: float32): RaiserHostValue {
	return hostObject(["x", "y", "z"], [hostValue(boxFloat(x)), hostValue(boxFloat(y)), hostValue(boxFloat(z))]);
}

function hitValue(hit: Pointer3DEvent | null): RaiserHostValue[] {
	if (hit === null) {
		const origin = vecValue(0.0, 0.0, 0.0);
		return [origin, hostValue(boxFloat(0)), hostObject(["origin", "direction"], [origin, origin]), hostValue(boxVoid())];
	}
	const h = hit as Pointer3DEvent;
	const uv = h.uv;
	return [
		vecValue(h.point.x, h.point.y, h.point.z),
		hostValue(boxFloat(h.distance)),
		hostObject(["origin", "direction"], [
			vecValue(h.ray.origin.x, h.ray.origin.y, h.ray.origin.z),
			vecValue(h.ray.direction.x, h.ray.direction.y, h.ray.direction.z),
		]),
		uv === null ? hostValue(boxVoid()) : hostObject(["u", "v"], [hostValue(boxFloat(uv.u)), hostValue(boxFloat(uv.v))]),
	];
}

function eventValue(e: NeonEvent, hit: Pointer3DEvent | null, origin: number): RaiserHostValue {
	const hitFields = hitValue(hit);
	return hostObject(
		[
			"type", "timeStamp", "value", "x", "y", "width", "height", "contentWidth", "contentHeight", "key", "code",
			"altKey", "ctrlKey", "metaKey", "shiftKey", "repeat", "isComposing", "scancode", "mods", "consumedMods",
			"unshifted", "text", "imeHandled", "cursor", "button", "pressed", "pointerOrigin", "pointerType", "locationX", "locationY",
			"movementX", "movementY", "deltaX", "deltaY", "deltaMode", "files", "propagationStopped", "defaultPrevented", "point", "distance", "ray", "uv",
		],
		[
			hostString(e.type), hostValue(boxFloat(e.timeStamp === 0 ? 0 : e.timeStamp - origin)), hostString(e.value), hostValue(boxFloat(e.x)),
			hostValue(boxFloat(e.y)), hostValue(boxFloat(e.width)), hostValue(boxFloat(e.height)),
			hostValue(boxFloat(e.contentWidth)), hostValue(boxFloat(e.contentHeight)), hostString(e.key), hostString(e.code),
			hostValue(boxBool(e.altKey)), hostValue(boxBool(e.ctrlKey)), hostValue(boxBool(e.metaKey)),
			hostValue(boxBool(e.shiftKey)), hostValue(boxBool(e.repeat)), hostValue(boxBool(e.isComposing)),
			hostValue(boxFloat(e.scancode)), hostValue(boxFloat(e.mods)), hostValue(boxFloat(e.consumedMods)),
			hostValue(boxFloat(e.unshifted)), hostString(e.text), hostValue(boxBool(e.imeHandled)),
			hostValue(boxFloat(e.cursor)), hostValue(boxFloat(e.button)), hostValue(boxBool(e.pressed)),
			hostValue(boxBool(e.pointerOrigin)), hostString(e.pointerType), hostValue(boxFloat(e.locationX)), hostValue(boxFloat(e.locationY)),
			hostValue(boxFloat(e.movementX)), hostValue(boxFloat(e.movementY)),
			hostValue(boxFloat(e.deltaX)), hostValue(boxFloat(e.deltaY)), hostValue(boxFloat(e.deltaMode)),
			hostArray(e.files.map((f: string): RaiserHostValue => hostString(f))), hostValue(boxBool(e.propagationStopped)),
			hostValue(boxBool(e.defaultPrevented)), hitFields[0], hitFields[1], hitFields[2], hitFields[3],
		],
	);
}

function inert(r: BridgeRoot): boolean {
	return r.generation !== r.program.generation || r.program.dispatch === null;
}

function deliverEvent(r: BridgeRoot, handler: int32, name: string, e: NeonEvent, hit: Pointer3DEvent | null = null): void {
	const p = r.program;
	const dispatch = p.dispatch;
	if (!r.live) {
		p.onError(`guest root ${r.key} refused ${name}: the root was retired`);
		return;
	}
	if (inert(r) || dispatch === null) {
		p.onError(`guest root ${r.key} refused ${name}: it is inert, mounted by program generation ${r.generation} and replaced by generation ${p.generation}`);
		return;
	}
	if (p.running) {
		p.waitingEvents.push({ root: r, handler, name, event: e, hit });
		return;
	}
	p.heard = e;
	const got = invoke(p, dispatch, [hostValue(boxInt(r.key)), hostValue(boxInt(handler)), hostString(name), eventValue(e, hit, p.origin)]);
	p.heard = null;
	announce(p);
	if (!got.ok) {
		p.onError(got.error);
		return;
	}
	if (unboxBool(got.value.root)) { e.propagationStopped = true; }
}

function eventTo(r: BridgeRoot, handler: int32, name: string): (e: NeonEvent) => void {
	return (e: NeonEvent): void => { deliverEvent(r, handler, name, e); };
}

function touchTo(r: BridgeRoot, handler: int32): (name: string, e: NeonEvent) => void {
	return (name: string, e: NeonEvent): void => { deliverEvent(r, handler, name, e); };
}

function setSpans(call: HostCall, r: BridgeRoot, args: RaiserValue[]): void {
	const handle = unboxInt(args[1]) as int32;
	const node = nodeAt(r, handle);
	const texts = unboxValue(call, args[2]);
	const styles = unboxValue(call, args[3]);
	const presses = unboxValue(call, args[4]);
	const touches = unboxValue(call, args[5]);
	const spans: TextSpan[] = [];
	for (let i: int32 = 0; i < texts.length(); i += 1) {
		const span: TextSpan = { text: texts.at(i).text() };
		const style = styles.at(i);
		if (style.root.kind != RaiserValueKind.Nil) { span.style = styleOf(style); }
		const press = unboxInt(presses.at(i).root) as int32;
		if (press != NO_HANDLER) { span.onPress = eventTo(r, press, "onPress"); }
		const touch = unboxInt(touches.at(i).root) as int32;
		if (touch != NO_HANDLER) { span.onTouch = touchTo(r, touch); }
		spans.push(span);
	}
	const at = handleIndex(handle);
	const feed = r.feeds.get(at);
	if (feed !== undefined) {
		feed.write(spans);
		return;
	}
	const host = r.host;
	const paragraph = host.features.paragraph;
	if (paragraph === null) { throw new Error("the guest delivered spans to a host that draws no paragraph"); }
	createRoot((dispose: Dispose): void => {
		const [read, write] = createSignal<TextSpan[]>(spans);
		r.feeds.set(at, new SpanFeed(write, dispose));
		paragraph(host, node, null, null, read);
	});
}

function capabilitiesOf(host: Host): int32 {
	let capabilities: int32 = 0;
	const paragraph = host.features.paragraph;
	const focus = focusOf(host);
	const inWindow = measureInWindowOf(host);
	const inLayout = measureLayoutOf(host);
	if (paragraph !== null) { capabilities |= CAN_PARAGRAPH; }
	if (focus !== null) { capabilities |= CAN_FOCUS; }
	if (scrollToOf(host) !== null) { capabilities |= CAN_SCROLL_TO; }
	if (measureTextOf(host) !== null) { capabilities |= CAN_MEASURE_TEXT; }
	if (inWindow !== null) { capabilities |= CAN_MEASURE_IN_WINDOW; }
	if (inLayout !== null) { capabilities |= CAN_MEASURE_LAYOUT; }
	if (host.features.voidArea !== null) { capabilities |= CAN_VOID_AREA; }
	if (host.features.pointerLock !== null) { capabilities |= CAN_POINTER_LOCK; }
	return capabilities;
}

function measureOf(call: HostCall, r: BridgeRoot, args: RaiserValue[]): RaiserValue {
	const node = nodeArg(r, args, 1);
	const ancestor = unboxInt(args[2]) as int32;
	const inWindow = measureInWindowOf(r.host);
	const inLayout = measureLayoutOf(r.host);
	let read: Result<MeasureRect, MeasureError> = Result.err(MEASURE_ERRORS[3]);
	if (ancestor === NO_NODE && inWindow !== null) { read = inWindow(node); }
	if (ancestor !== NO_NODE && inLayout !== null) { read = inLayout(node, nodeAt(r, ancestor)); }
	const out: RaiserHostValue[] = [];
	if (read.ok) {
		out.push(hostValue(boxFloat(-1)));
		out.push(hostValue(boxFloat(read.value.x)));
		out.push(hostValue(boxFloat(read.value.y)));
		out.push(hostValue(boxFloat(read.value.width)));
		out.push(hostValue(boxFloat(read.value.height)));
	} else {
		out.push(hostValue(boxFloat(MEASURE_ERRORS.indexOf(read.error) as number)));
		for (let i = 0; i < 4; i += 1) { out.push(hostValue(boxFloat(0))); }
	}
	return boxValue(call, hostArray(out));
}

function measureGuestText(call: HostCall, r: BridgeRoot, args: RaiserValue[]): RaiserValue {
	const measure = measureTextOf(r.host);
	if (measure === null) { throw new Error("the guest measured text on a host that measures none"); }
	const text = unboxString(call, args[1]);
	const style = styleOf(unboxValue(call, args[2]));
	const m = inSlotFace(r, (): TextMeasure => measure(text, style));
	return boxValue(call, hostArray([
		hostValue(boxFloat(m.width)), hostValue(boxFloat(m.height)),
		hostValue(boxFloat(m.ascender)), hostValue(boxFloat(m.descender)),
	]));
}

// The host mounts what a guest's element stands for (a Scene3D's layer, before its marker) beside the guest's own nodes,
// under any guest node or a sub-root's region. A walk passes the nodes the guest does not own, up to its slot's end.
function ownedFrom(r: BridgeRoot, from: HostNode | null): HostNode | null {
	const end = endOf(r);
	let at = from;
	while (at !== null && at !== end && !r.handles.has(at as HostNode)) { at = r.host.nextSibling(at as HostNode); }
	return at;
}

function firstChildOf(r: BridgeRoot, handle: int32): HostNode | null {
	if (handle !== REGION) { return ownedFrom(r, r.host.firstChild(nodeAt(r, handle))); }
	const slot = r.slot;
	if (slot === null) { return ownedFrom(r, r.host.firstChild(regionParent(r))); }
	let at = r.host.nextSibling((slot as SlotHandle).start);
	while (at !== null && at !== endOf(r) && !r.handles.has(at as HostNode)) { at = r.host.nextSibling(at as HostNode); }
	return at;
}

function openSub(r: BridgeRoot, host: Host, region: HostNode): BridgeRoot {
	const sub = new BridgeRoot(nextKey, r.program, host, null);
	nextKey += 1;
	sub.region = region;
	sub.outer = r;
	sub.face = r.face;
	r.subs.push(sub);
	bridgeRoots.set(sub.key, sub);
	return sub;
}

function sceneViewOf(r: BridgeRoot): NeonNode | null {
	let at = r;
	while (at.outer !== null) { at = at.outer as BridgeRoot; }
	const slot = at.slot;
	return slot === null ? null : (slot as SlotHandle).sceneView;
}

function closeSub(sub: BridgeRoot): void {
	if (!sub.live) { return; }
	sub.live = false;
	for (const inner of sub.subs.slice(0)) { closeSub(inner); }
	const outer = sub.outer;
	if (outer !== null) {
		const subs = (outer as BridgeRoot).subs;
		subs.splice(subs.indexOf(sub), 1);
	}
	for (const feed of sub.feeds.values()) { feed.dispose(); }
	sub.feeds.clear();
	bridgeRoots.delete(sub.key);
	const scene = sub.scene;
	if (scene !== null) { closeGuestScene(scene as GuestScene3D); }
	for (const off of sub.areaFeeds.values()) { off(); }
	sub.areaFeeds.clear();
	const area = sub.area;
	if (area !== null) {
		(area as VoidArea).hub.close();
		(area as VoidArea).release();
	}
}

const REMOTE_OR_INLINE = ["https:", "http:", "data:"];

function isAddress(path: string): boolean { return REMOTE_OR_INLINE.some((scheme: string): boolean => path.startsWith(scheme)); }

// The URL Void's loader reads a guest's asset by: an address as it is, its project file, or, when the embedder gives the guest a System, the
// bytes that System holds, under one object URL for as long as they stay the same.
function projectPath(p: GuestProgram, path: string): string { return isAbsolute(path) ? path : `${p.root}/${path}`; }

function assetUrls(p: GuestProgram): AssetUrl {
	return (path: string): string => {
		if (isAddress(path)) { return path; }
		if (p.system === null) { return projectPath(p, path); }
		const stamp = settledStamp(p.system as System, projectPath(p, path));
		const known = p.assetUrls.get(path);
		if (known !== null && stamp !== "" && known.stamp === stamp) { return known.url; }
		const bytes = assetReader(p)(path);
		const same = known !== null && sameBytes(known.bytes, bytes);
		if (known !== null && !same) { revokeObjectURL(known.url); }
		const url = same ? (known as HeldAsset).url : createObjectURL(bytes);
		p.assetUrls.set(path, { bytes, stamp, url });
		return url;
	};
}

const SETTLED_SECONDS = 2;

// Two saves within one tick of the file system's clock leave the same stamp, so a file saved just now has none.
function settledStamp(system: System, file: string): string {
	return system.changedTime(file) <= Date.now() / 1000 - SETTLED_SECONDS ? system.changeStamp(file) : "";
}

function boxNumbers(call: HostCall, sent: number[]): RaiserValue {
	return boxValue(call, hostArray(sent.map((n: number): RaiserHostValue => hostValue(boxFloat(n)))));
}

const SOUND_TYPES: Map<string, string> = new Map<string, string>([
	["wav", "audio/wav"], ["mp3", "audio/mpeg"], ["m4a", "audio/mp4"], ["aac", "audio/aac"], ["caf", "audio/x-caf"], ["aiff", "audio/aiff"],
]);

// What a native player opens a guest's sound by: a player takes files and data: uris, not the object URL of a System's bytes.
function soundUris(p: GuestProgram): AssetUrl {
	return (path: string): string => {
		if (isAddress(path) || p.system === null) { return assetUrls(p)(path); }
		const type = SOUND_TYPES.get(path.substring(path.lastIndexOf(".") + 1, path.length).toLowerCase());
		if (type === null) { throw new Error(`no player opens a sound of this kind; ${[...SOUND_TYPES.keys()].join(", ")} are played`); }
		return `data:${type};base64,${assetReader(p)(path).toBase64()}`;
	};
}

async function setAudioMode(p: GuestProgram, playsInSilentMode: boolean): Promise<void> {
	let error = "";
	try { error = await hostCapture("Audio.setAudioModeAsync").audioMode(false, playsInSilentMode); } catch (e) { error = e.message; }
	if (error !== "") { p.onError(error); }
}

// A guest's image cursor names a file of its project, as its Images do.
function cursorOfGuest(p: GuestProgram, cursor: Cursor): Cursor {
	const spec = parseImageCursor(cursor);
	if (spec === null) { return cursor; }
	try {
		return `url(${assetUrls(p)(spec.src)}) ${spec.hotX} ${spec.hotY}, ${spec.fallback}`;
	} catch (error) {
		p.onError(error.message);
		return spec.fallback;
	}
}

function sameBytes(a: Buffer, b: Buffer): boolean {
	if (a.length !== b.length) { return false; }
	for (let i = 0; i < a.length; i += 1) {
		if (a[i] !== b[i]) { return false; }
	}
	return true;
}

function callingProgram(): GuestProgram {
	const p = calling;
	if (p === null) { throw new Error("no guest program is calling"); }
	return p as GuestProgram;
}

function assetHoldOf(a: RaiserValue[]): Loads {
	const loads = callingProgram().assetHolds.get(unboxInt(a[0]) as int32);
	if (loads === null) { throw new Error(`the program holds no assets under ${unboxInt(a[0])}`); }
	return loads as Loads;
}

function assetReader(p: GuestProgram): (path: string) => Buffer {
	return (path: string): Buffer => {
		const full = projectPath(p, path);
		const system = p.system;
		if (system === null) { return readFileBytes(full); }
		const got = (system as System).readFileBytes(full);
		if (!got.ok) { throw new Error(`the guest's asset ${path} cannot be read: ${got.error.message}`); }
		return got.value;
	};
}

function windowOfRoot(r: BridgeRoot): GuestWindow {
	const slot = r.slot;
	return {
		slot: slot === null ? null : (slot as SlotHandle).box(),
		main: useMainWindowDimensions()(),
		pixelRatio: usePixelRatio()(),
		fontScale: useFontScale()(),
		dark: useColorScheme()() === "dark",
		keyboard: useKeyboard()().height,
		insets: useSafeAreaInsets()(),
	};
}

function listenWindow(r: BridgeRoot, handler: int32): void {
	if (r.windowFeed !== null) { throw new Error(`ui.windowListen: guest root ${r.key} already listens`); }
	r.windowFeed = createRoot((dispose: Dispose): Dispose => {
		createRenderEffect<GuestWindow>((prev: GuestWindow | null): GuestWindow => windowOfRoot(r), (now: GuestWindow, prev: GuestWindow | null) => {
			if (r.live && !inert(r) && windowNumbers(now).join(",") !== r.windowRead) {
				deliverEvent(r, handler, WINDOW_CHANGE, neonEvent(WINDOW_CHANGE));
			}
			return null;
		});
		return dispose;
	});
}

// A guest root's window is the box of the node its slot is mounted in, as mountNativeRoot's is the size it was given.
function boxOf(host: Host, node: HostNode): WindowDimensions | null {
	const measure = measureLayoutOf(host) ?? null;
	if (measure === null) { return null; }
	const now = measure(node, node);
	return now.ok ? { width: now.value.width, height: now.value.height } : null;
}

function followBox(slot: SlotHandle): void {
	const parent = slot.host.parentOf(slot.end);
	if (slot.closed || parent === null || (measureLayoutOf(slot.host) ?? null) === null) { return; }
	const now = boxOf(slot.host, parent);
	if (now !== null) { slot.setBox(now); }
	addEvent(slot.host, parent, "onLayout", (e: NeonEvent): void => {
		if (!slot.closed) { slot.setBox({ width: e.width, height: e.height }); }
	});
}

async function answerLock(r: BridgeRoot, handler: int32, asked: Promise<void>): Promise<void> {
	const ev = neonEvent(LOCK_ANSWER);
	try { await asked; } catch (e) { ev.text = (e as Error).message; }
	if (!r.live || inert(r)) { return; }
	deliverEvent(r, handler, LOCK_ANSWER, ev);
}

function listenArea(r: BridgeRoot, kind: string, handler: int32): void {
	const handle = areaOf(r, "ui.areaListen").hub.handle;
	if (r.areaFeeds.has(kind)) { throw new Error(`ui.areaListen: guest root ${r.key} already listens for ${kind}`); }
	const send = (e: NeonEvent): void => { deliverEvent(r, handler, kind, e); };
	let off: Unsubscribe;
	if (kind === AREA_RESIZE) {
		off = handle.onResize((e: AreaResize): void => { send(areaResizeEvent(e)); });
	} else if (kind === AREA_FOCUS) {
		off = handle.onFocus((focused: boolean): void => { send(areaFocusEvent(focused)); });
	} else if (kind === AREA_POINTER) {
		off = handle.onPointer((e: AreaPointerEvent): void => { send(areaPointerEvent(e)); });
	} else if (kind === AREA_KEY) {
		off = handle.onKey((e: AreaKeyEvent): void => { send(areaKeyEvent(e)); });
	} else if (kind === AREA_TEXT) {
		off = handle.onText((text: string): void => { send(areaTextEvent(text)); });
	} else if (kind === AREA_PREEDIT) {
		off = handle.onPreedit((e: AreaPreedit): void => { send(areaPreeditEvent(e)); });
	} else {
		throw new Error(`ui.areaListen: ${kind} is no area event`);
	}
	r.areaFeeds.set(kind, off);
}

function areaOf(r: BridgeRoot, call: string): VoidArea {
	const area = r.area;
	if (area === null) { throw new Error(`${call}: guest root ${r.key} is not a Void area`); }
	return area as VoidArea;
}

function sceneNode(r: BridgeRoot, args: RaiserValue[], call: string): HostNode {
	if (r.scene === null) { throw new Error(`${call}: guest root ${r.key} is not a Scene3D, so its nodes take no 3D props`); }
	return nodeArg(r, args, 1);
}

function numbersOf(v: RaiserHostValue): number[] {
	const out: number[] = [];
	for (let i: int32 = 0; i < v.length(); i += 1) { out.push(unboxFloat(v.at(i).root)); }
	return out;
}

const PROP_KINDS: PropKind[] = [PropKind.Number, PropKind.Vec3, PropKind.Quat, PropKind.Vec4, PropKind.Flag, PropKind.List];

function done(): RaiserValue {
	return boxVoid();
}

// The type each ui.* extern in guest.ms declares, as a saved program records it; a saved guest loads only when they match.
function uiDeclarations(): HostDeclaration[] {
	return [
		{ name: "ui.capabilities", signature: "(int32) => int32" },
		{ name: "ui.createElement", signature: "(int32, string) => int32" },
		{ name: "clock.frameHeld", signature: "() => boolean" },
		{ name: "clock.hostMotionEnd", signature: "() => number" },
		{ name: "ui.gltfMaterials", signature: "(string, boolean) => number[]" },
		{ name: "ui.rowsFromTop", signature: "() => boolean" },
		{ name: "ui.holdAssets", signature: "() => int32" },
		{ name: "ui.addAssets", signature: "(int32, string[], boolean) => void" },
		{ name: "ui.assetProgress", signature: "(int32) => number[]" },
		{ name: "ui.assetFailures", signature: "(int32) => string" },
		{ name: "ui.releaseAssets", signature: "(int32) => void" },
		{ name: "ui.openBus", signature: "(number, int32) => int32" },
		{ name: "ui.openSound", signature: "(string, number, int32, boolean, int32) => int32" },
		{ name: "ui.openStream", signature: "(string, number, int32, boolean) => int32" },
		{ name: "ui.soundLoaded", signature: "(int32) => boolean" },
		{ name: "ui.soundsLoading", signature: "() => int32" },
		{ name: "ui.soundError", signature: "(int32) => string" },
		{ name: "ui.playSound", signature: "(int32, number, number) => void" },
		{ name: "ui.pauseSound", signature: "(int32) => void" },
		{ name: "ui.resumeSound", signature: "(int32) => void" },
		{ name: "ui.stopSound", signature: "(int32) => void" },
		{ name: "ui.setVolume", signature: "(int32, number, number) => void" },
		{ name: "ui.closeSound", signature: "(int32) => void" },
		{ name: "ui.loadAudio", signature: "(string, number[]) => int32" },
		{ name: "ui.audioCommand", signature: "(int32, string, number) => number[]" },
		{ name: "ui.audioUpdates", signature: "(int32) => number[]" },
		{ name: "ui.audioMode", signature: "(boolean) => void" },
		{ name: "ui.declareFaces", signature: "(int32, int32, string[], int32[], boolean[], string[]) => int32" },
		{ name: "ui.createScoped", signature: "(int32, string, int32) => int32" },
		{ name: "ui.createText", signature: "(int32, string) => int32" },
		{ name: "ui.setText", signature: "(int32, int32, string) => void" },
		{ name: "ui.setAttr", signature: "(int32, int32, string, string) => void" },
		{ name: "ui.removeAttr", signature: "(int32, int32, string) => void" },
		{ name: "ui.setStyle", signature: "(int32, int32, Style) => void" },
		{ name: "ui.addEvent", signature: "(int32, int32, string, int32) => void" },
		{ name: "ui.append", signature: "(int32, int32, int32) => void" },
		{ name: "ui.insertBefore", signature: "(int32, int32, int32, int32) => void" },
		{ name: "ui.removeChild", signature: "(int32, int32, int32) => int32[]" },
		{ name: "ui.release", signature: "(int32, int32) => int32[]" },
		{ name: "ui.parentOf", signature: "(int32, int32) => int32" },
		{ name: "ui.nextSibling", signature: "(int32, int32) => int32" },
		{ name: "ui.firstChild", signature: "(int32, int32) => int32" },
		{ name: "ui.setSpans", signature: "(int32, int32, string[], (Style | null)[], int32[], int32[]) => void" },
		{ name: "ui.focus", signature: "(int32, int32, boolean) => void" },
		{ name: "ui.preventDefault", signature: "() => void" },
		{ name: "ui.requestPointerLock", signature: "(int32, int32, boolean, int32) => void" },
		{ name: "ui.exitPointerLock", signature: "(int32, int32) => void" },
		{ name: "ui.holdsPointerLock", signature: "(int32, int32) => boolean" },
		{ name: "ui.scrollTo", signature: "(int32, int32, number, number, boolean) => void" },
		{ name: "ui.measureText", signature: "(int32, string, Style) => number[]" },
		{ name: "ui.measure", signature: "(int32, int32, int32) => number[]" },
		{ name: "ui.place", signature: "(int32, int32, string) => void" },
		{ name: "ui.window", signature: "(int32) => number[]" },
		{ name: "ui.windowListen", signature: "(int32, int32) => void" },
		{ name: "ui.voidArea", signature: "(int32, int32) => number[]" },
		{ name: "ui.areaFrame", signature: "(int32) => void" },
		{ name: "ui.areaListen", signature: "(int32, string, int32) => void" },
		{ name: "ui.areaUnlisten", signature: "(int32, string) => void" },
		{ name: "ui.areaImeRect", signature: "(int32, int32, int32, int32, int32) => void" },
		{ name: "ui.closeRoot", signature: "(int32) => void" },
		{ name: "ui.openScene", signature: "(int32) => int32" },
		{ name: "ui.mountScene", signature: "(int32, int32, int32) => void" },
		{ name: "ui.prop", signature: "(int32, int32, string, int32, number[]) => void" },
		{ name: "ui.propText", signature: "(int32, int32, string, string) => void" },
		{ name: "ui.propMesh", signature: "(int32, int32, string, number[], number[], int32, number[]) => void" },
	];
}

const UI_SIGNATURES: Readonly<Map<string, string>> = signaturesOf(uiDeclarations());

function signaturesOf(declarations: HostDeclaration[]): Map<string, string> {
	const out = new Map<string, string>();
	for (const d of declarations) { out.set(d.name, d.signature); }
	return out;
}

// The UI routines every guest's interpreter is given (guestRoutines): a compile and a run read only their own
// interpreter's routines.
const uiRoutines: HostRoutine[] = [];

function implementUiRoutine(name: string, impl: (call: HostCall, a: RaiserValue[]) => RaiserValue): void {
	const signature = UI_SIGNATURES.get(name);
	if (signature === undefined) { throw new Error(`raiser bridge: ${name} has no signature in UI_SIGNATURES`); }
	uiRoutines.push({ name, signature: signature as string, routine: impl });
}

// Bound to its guest, because one reload in place runs code of every guest that shares the program.
function uiRoutineOf(p: GuestProgram, ui: HostRoutine): HostRoutine {
	return { name: ui.name, signature: ui.signature, routine: (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const outer = calling;
		calling = p;
		try {
			return ui.routine(call, a);
		} catch (error) {
			const message = error instanceof Error ? (error as Error).message : `${error}`;
			throw new Error(`${ui.name}: ${message}`);
		} finally {
			calling = outer;
		}
	} };
}

function slotFaceOf(p: GuestProgram, font: string): AreaFace {
	const scope = declareFaces(assetUrls(p), [{ family: font, weight: 400, italic: false, src: font }], null);
	reportLateFaces(p, scope);
	return faceOfFamily(scope, font);
}

async function reportLateFace(p: GuestProgram, face: DeclaredFace): Promise<void> {
	try { await faceArrived(face); } catch (error) { p.onError(error.message); }
}

function reportLateFaces(p: GuestProgram, scope: FontFaceScope): void {
	for (const face of pendingFaces(scope)) { const _reported = reportLateFace(p, face); }
}

function inSlotFace<T>(r: BridgeRoot, make: () => T): T {
	const face = r.face;
	if (face === null) { return make(); }
	return runWithOwner(createOwner(), (): T => {
		setContext(getAreaFaceContext(), face);
		return make();
	});
}

function withGuestAssets(r: BridgeRoot, make: () => HostNode): HostNode {
	const scope = createOwner();
	return runWithOwner(scope, (): HostNode => {
		setContext(assetUrlScope, assetUrls(r.program));
		return make();
	});
}

function routeErrors(r: BridgeRoot, node: HostNode): void {
	if (r.errorsRouted.has(node)) { return; }
	r.errorsRouted.add(node);
	addEvent(r.host, node, "onError", (e: NeonEvent): void => {
		if (!r.guestHearsError.has(node)) { r.program.onError(`guest root ${r.key}: ${e.value}`); }
	});
}

// A root opened inside another (a guest's Void sub-area) sees the faces its outer roots declared.
function faceScopeOf(r: BridgeRoot, key: int32): FontFaceScope {
	let at: BridgeRoot | null = r;
	while (at !== null) {
		const found = (at as BridgeRoot).faceScopes.get(key);
		if (found !== undefined) { return found as FontFaceScope; }
		at = (at as BridgeRoot).outer;
	}
	throw new Error(`face scope ${key} is not declared in guest root ${r.key} or a root it is opened in`);
}

function implementUi(): void {
	implementUiRoutine("clock.hostMotionEnd", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const p = calling;
		return boxFloat(p === null ? -1.0 : hostMotionEnd(p as GuestProgram));
	});
	implementUiRoutine("clock.frameHeld", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const p = calling;
		if (p === null) { return boxBool(false); }
		const program = p as GuestProgram;
		if (!program.held && !program.framed) { return boxBool(false); }
		program.frameWanted = true;
		if (!program.held) { frameWithHost(program); }
		return boxBool(true);
	});
	implementUiRoutine("ui.holdAssets", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const p = callingProgram();
		const key = p.nextAssetHold;
		p.nextAssetHold = key + 1;
		p.assetHolds.set(key, new Loads(assetUrls(p)));
		return boxInt(key);
	});
	implementUiRoutine("ui.addAssets", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const listed = unboxValue(call, a[1]);
		const paths: string[] = [];
		for (let i: int32 = 0; i < listed.length(); i += 1) { paths.push(listed.at(i).text()); }
		assetHoldOf(a).add(paths, unboxBool(a[2]));
		return boxVoid();
	});
	implementUiRoutine("ui.assetProgress", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const loads = assetHoldOf(a);
		return boxValue(call, hostArray([hostValue(boxFloat(loads.progress())), hostValue(boxFloat(loads.pending() ? 1 : 0)),
			hostValue(boxFloat(loads.undrawable() ? 1 : 0))]));
	});
	implementUiRoutine("ui.assetFailures", (call: HostCall, a: RaiserValue[]): RaiserValue =>
		boxValue(call, hostString(assetHoldOf(a).failures().join("\n"))));
	implementUiRoutine("ui.releaseAssets", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		assetHoldOf(a).release();
		callingProgram().assetHolds.delete(unboxInt(a[0]) as int32);
		return boxVoid();
	});
	implementUiRoutine("ui.openBus", (call: HostCall, a: RaiserValue[]): RaiserValue =>
		boxInt(callingProgram().sounds.openBus(unboxFloat(a[0]), unboxInt(a[1]) as int32)));
	implementUiRoutine("ui.openSound", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const p = callingProgram();
		return boxInt(p.sounds.openSound(unboxString(call, a[0]), assetUrls(p), unboxFloat(a[1]), unboxInt(a[2]) as int32,
			unboxBool(a[3]), unboxInt(a[4]) as int32, (why: string): void => { p.onError(`a sound cannot be played: ${why}`); }));
	});
	implementUiRoutine("ui.openStream", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const p = callingProgram();
		return boxInt(p.sounds.openStream(unboxString(call, a[0]), assetUrls(p), unboxFloat(a[1]), unboxInt(a[2]) as int32,
			unboxBool(a[3]), (why: string): void => { p.onError(`a sound cannot be played: ${why}`); }));
	});
	implementUiRoutine("ui.soundLoaded", (call: HostCall, a: RaiserValue[]): RaiserValue =>
		boxBool(callingProgram().sounds.loaded(unboxInt(a[0]) as int32)));
	implementUiRoutine("ui.soundsLoading", (call: HostCall, a: RaiserValue[]): RaiserValue => boxInt(callingProgram().sounds.table.loading));
	implementUiRoutine("ui.soundError", (call: HostCall, a: RaiserValue[]): RaiserValue =>
		boxValue(call, hostString(callingProgram().sounds.error(unboxInt(a[0]) as int32))));
	implementUiRoutine("ui.playSound", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		callingProgram().sounds.play(unboxInt(a[0]) as int32, unboxFloat(a[1]), unboxFloat(a[2]));
		return done();
	});
	implementUiRoutine("ui.pauseSound", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		callingProgram().sounds.pause(unboxInt(a[0]) as int32);
		return done();
	});
	implementUiRoutine("ui.resumeSound", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		callingProgram().sounds.resume(unboxInt(a[0]) as int32);
		return done();
	});
	implementUiRoutine("ui.stopSound", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		callingProgram().sounds.stop(unboxInt(a[0]) as int32);
		return done();
	});
	implementUiRoutine("ui.setVolume", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		callingProgram().sounds.setVolume(unboxInt(a[0]) as int32, unboxFloat(a[1]), unboxFloat(a[2]));
		return done();
	});
	implementUiRoutine("ui.closeSound", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		callingProgram().sounds.close(unboxInt(a[0]) as int32);
		return done();
	});
	implementUiRoutine("ui.loadAudio", (call: HostCall, a: RaiserValue[]): RaiserValue =>
		boxInt(callingProgram().sounds.openAudio(unboxString(call, a[0]), soundUris(callingProgram()), numbersOf(unboxValue(call, a[1])))));
	implementUiRoutine("ui.audioCommand", (call: HostCall, a: RaiserValue[]): RaiserValue =>
		boxNumbers(call, callingProgram().sounds.audioCommand(unboxInt(a[0]) as int32, unboxString(call, a[1]), unboxFloat(a[2]))));
	implementUiRoutine("ui.audioUpdates", (call: HostCall, a: RaiserValue[]): RaiserValue =>
		boxNumbers(call, callingProgram().sounds.audioUpdates(unboxInt(a[0]) as int32)));
	implementUiRoutine("ui.audioMode", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		setAudioMode(callingProgram(), unboxBool(a[0]));
		return boxVoid();
	});
	implementUiRoutine("ui.rowsFromTop", (call: HostCall, a: RaiserValue[]): RaiserValue => boxBool(originTopLeft()));
	implementUiRoutine("ui.gltfMaterials", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const p = callingProgram();
		const infos = gltfMaterialsOf(assetUrls(p), unboxString(call, a[0]), unboxBool(a[1]));
		return boxNumbers(call, infos);
	});
		implementUiRoutine("ui.capabilities", (call: HostCall, a: RaiserValue[]): RaiserValue => boxInt(capabilitiesOf(rootOf(a).host)));
	implementUiRoutine("ui.createElement", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const tag = unboxString(call, a[1]);
		const node = tag === "image" ? withGuestAssets(r, (): HostNode => r.host.createElement(tag))
			: inSlotFace(r, (): HostNode => r.host.createElement(tag));
		if (tag === "image" || tag === "text") { routeErrors(r, node); }
		return add(r, node);
	});
	implementUiRoutine("ui.declareFaces", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const outer = unboxInt(a[1]) as int32;
		let parent: FontFaceScope | null = null;
		if (outer !== 0) {
			parent = faceScopeOf(r, outer);
		}
		const families = unboxValue(call, a[2]);
		const weights = unboxValue(call, a[3]);
		const italics = unboxValue(call, a[4]);
		const srcs = unboxValue(call, a[5]);
		const requests: FaceRequest[] = [];
		for (let i: int32 = 0; i < families.length(); i += 1) {
			requests.push(checkedFace(requests, {
				family: families.at(i).text(), weight: unboxInt(weights.at(i).root) as int32,
				italic: unboxBool(italics.at(i).root), src: srcs.at(i).text(),
			}));
		}
		const scope = declareFaces(assetUrls(r.program), requests, parent);
		reportLateFaces(r.program, scope);
		const key = r.program.nextFaceScope;
		r.program.nextFaceScope = key + 1;
		r.faceScopes.set(key, scope);
		return boxInt(key);
	});
	implementUiRoutine("ui.createScoped", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const tag = unboxString(call, a[1]);
		const key = unboxInt(a[2]) as int32;
		const scope = faceScopeOf(r, key);
		const node = runWithOwner(createOwner(), (): HostNode => {
			setContext(fontFaceScope, scope as FontFaceScope);
			const face = r.face;
			if (face !== null) { setContext(getAreaFaceContext(), face); }
			return r.host.createElement(tag);
		});
		if (r.scene === null) { routeErrors(r, node); }
		return add(r, node);
	});
	implementUiRoutine("ui.createText", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const text = unboxString(call, a[1]);
		return add(r, inSlotFace(r, (): HostNode => r.host.createText(text)));
	});
	implementUiRoutine("ui.setText", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		r.host.setText(nodeArg(r, a, 1), unboxString(call, a[2]));
		return done();
	});
	implementUiRoutine("ui.setAttr", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		setAttr(r.host, nodeArg(r, a, 1), unboxString(call, a[2]), unboxString(call, a[3]));
		return done();
	});
	implementUiRoutine("ui.removeAttr", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		removeAttr(r.host, nodeArg(r, a, 1), unboxString(call, a[2]));
		return done();
	});
	implementUiRoutine("ui.setStyle", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const style = styleOf(unboxValue(call, a[2]));
		if (style.cursor !== null) { style.cursor = cursorOfGuest(r.program, style.cursor as Cursor); }
		setStyle(r.host, nodeArg(r, a, 1), style);
		return done();
	});
	implementUiRoutine("ui.addEvent", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const name = unboxString(call, a[2]);
		const handler = unboxInt(a[3]) as int32;
		if (r.scene !== null) {
			setHandler(nodeArg(r, a, 1), name, (e: Pointer3DEvent): void => { deliverEvent(r, handler, name, e, e); });
			return done();
		}
		const node = nodeArg(r, a, 1);
		if (name === "onError") { r.guestHearsError.add(node); }
		if (name === "onLayout") { routeErrors(r, node); }
		addEvent(r.host, node, name, eventTo(r, handler, name));
		return done();
	});
	implementUiRoutine("ui.append", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const parent = unboxInt(a[1]) as int32;
		if (parent === REGION) {
			r.host.insertBefore(regionParent(r), nodeArg(r, a, 2), endOf(r));
		} else {
			r.host.append(nodeAt(r, parent), nodeArg(r, a, 2));
		}
		return done();
	});
	implementUiRoutine("ui.insertBefore", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const parent = unboxInt(a[1]) as int32;
		const before = unboxInt(a[3]) as int32;
		const at = before !== NO_NODE ? nodeAt(r, before) : parent === REGION ? endOf(r) : null;
		r.host.insertBefore(nodeAt(r, parent), nodeArg(r, a, 2), at);
		return done();
	});
	implementUiRoutine("ui.removeChild", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		return freedList(call, removeFrom(r, nodeArg(r, a, 1), nodeArg(r, a, 2)));
	});
	implementUiRoutine("ui.release", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const node = nodeArg(r, a, 1);
		const freed: int32[] = [];
		collect(r, node, freed);
		for (const handle of freed) { placeGone(r, handle); }
		r.host.release(node);
		for (const handle of freed) { forget(r, handle); }
		return freedList(call, freed);
	});
	implementUiRoutine("ui.parentOf", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		return boxInt(handleOf(r, r.host.parentOf(nodeArg(r, a, 1))));
	});
	implementUiRoutine("ui.nextSibling", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		return boxInt(handleOf(r, ownedFrom(r, r.host.nextSibling(nodeArg(r, a, 1)))));
	});
	implementUiRoutine("ui.firstChild", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		return boxInt(handleOf(r, firstChildOf(r, unboxInt(a[1]) as int32)));
	});
	implementUiRoutine("ui.setSpans", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		setSpans(call, rootOf(a), a);
		return done();
	});
	implementUiRoutine("ui.focus", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const focus = focusOf(r.host);
		if (focus === null) { throw new Error("the guest focused a node on a host that focuses none"); }
		focus(nodeArg(r, a, 1), unboxBool(a[2]));
		return done();
	});
	implementUiRoutine("ui.preventDefault", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const heard = callingProgram().heard;
		if (heard !== null) { heard.defaultPrevented = true; }
		return done();
	});
	implementUiRoutine("ui.requestPointerLock", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const _answered = answerLock(r, unboxInt(a[3]) as int32, requestLock(r.host.features.pointerLock, nodeArg(r, a, 1), { unadjustedMovement: unboxBool(a[2]) }));
		return done();
	});
	implementUiRoutine("ui.exitPointerLock", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		exitLock(r.host.features.pointerLock, nodeArg(r, a, 1));
		return done();
	});
	implementUiRoutine("ui.holdsPointerLock", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		return boxBool(holdsLock(r.host.features.pointerLock, nodeArg(r, a, 1)));
	});
	implementUiRoutine("ui.scrollTo", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const scroll = scrollToOf(r.host);
		if (scroll === null) { throw new Error("the guest scrolled a node on a host that scrolls none"); }
		scroll(nodeArg(r, a, 1), unboxFloat(a[2]), unboxFloat(a[3]), unboxBool(a[4]));
		return done();
	});
	implementUiRoutine("ui.measureText", (call: HostCall, a: RaiserValue[]): RaiserValue => measureGuestText(call, rootOf(a), a));
	implementUiRoutine("ui.measure", (call: HostCall, a: RaiserValue[]): RaiserValue => measureOf(call, rootOf(a), a));
	implementUiRoutine("ui.place", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		declarePlace(rootOf(a), unboxInt(a[1]) as int32, unboxString(call, a[2]));
		return done();
	});
	implementUiRoutine("ui.window", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const known: RaiserHostValue[] = [];
		const numbers = windowNumbers(untrack((): GuestWindow => windowOfRoot(r)));
		r.windowRead = numbers.join(",");
		for (const n of numbers) { known.push(hostValue(boxFloat(n))); }
		return boxValue(call, hostArray(known));
	});
	implementUiRoutine("ui.windowListen", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		listenWindow(rootOf(a), unboxInt(a[1]) as int32);
		return done();
	});
	implementUiRoutine("ui.voidArea", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const open = r.host.features.voidArea;
		if (open === null) { throw new Error("the guest opened a Void on a host that has no Void area"); }
		const area = open(nodeArg(r, a, 1));
		const sub = openSub(r, area.host, area.root);
		sub.area = area;
		const program = r.program;
		sub.areaFeeds.set("clock", setAreaClockSource(area.hub, (): number => nowOf(program)));
		return boxValue(call, hostArray([
			hostValue(boxFloat(sub.key)),
			hostValue(boxFloat(area.hub.handle.pixelWidth())),
			hostValue(boxFloat(area.hub.handle.pixelHeight())),
			hostValue(boxFloat(area.hub.handle.scale())),
		]));
	});
	implementUiRoutine("ui.areaListen", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		listenArea(rootOf(a), unboxString(call, a[1]), unboxInt(a[2]) as int32);
		return done();
	});
	implementUiRoutine("ui.areaUnlisten", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const kind = unboxString(call, a[1]);
		const off = r.areaFeeds.get(kind);
		if (off === undefined) { throw new Error(`ui.areaUnlisten: guest root ${r.key} does not listen for ${kind}`); }
		r.areaFeeds.delete(kind);
		off();
		return done();
	});
	implementUiRoutine("ui.areaFrame", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		areaOf(rootOf(a), "ui.areaFrame").hub.handle.requestFrame();
		return done();
	});
	implementUiRoutine("ui.areaImeRect", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		areaOf(rootOf(a), "ui.areaImeRect").hub.handle.setImeRect(
			unboxInt(a[1]) as int32, unboxInt(a[2]) as int32, unboxInt(a[3]) as int32, unboxInt(a[4]) as int32,
		);
		return done();
	});
	implementUiRoutine("ui.closeRoot", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		if (r.outer === null) { throw new Error(`ui.closeRoot: guest root ${r.key} is a slot's root, which its slot closes`); }
		closeSub(r);
		return done();
	});
	implementUiRoutine("ui.openScene", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		areaOf(r, "Scene3D");
		const scene = new GuestScene3D(assetUrls(r.program), (message: string): void => { r.program.onError(message); });
		const sub = openSub(r, scene.host, sceneRegion(scene));
		sub.scene = scene;
		return boxInt(sub.key);
	});
	implementUiRoutine("ui.mountScene", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const sub = bridgeRoots.get(unboxInt(a[1]) as int32);
		if (sub === undefined || sub.outer !== r || sub.scene === null) {
			throw new Error(`ui.mountScene: guest root ${unboxInt(a[1])} is not a Scene3D opened in Void area ${r.key}`);
		}
		mountGuestScene(sub.scene as GuestScene3D, areaOf(r, "ui.mountScene"), nodeArg(r, a, 2), sceneViewOf(r), r.face);
		return done();
	});
	implementUiRoutine("ui.prop", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		const kind = unboxInt(a[3]) as int32;
		if (kind < 0 || kind >= PROP_KINDS.length) { throw new Error(`ui.prop: ${kind} names no prop kind`); }
		setNumbers(sceneNode(r, a, "ui.prop"), unboxString(call, a[2]), PROP_KINDS[kind], numbersOf(unboxValue(call, a[4])));
		return done();
	});
	implementUiRoutine("ui.propText", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		setPropText(sceneNode(r, a, "ui.propText"), unboxString(call, a[2]), unboxString(call, a[3]));
		return done();
	});
	implementUiRoutine("ui.propMesh", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const r = rootOf(a);
		setMesh(
			sceneNode(r, a, "ui.propMesh"), unboxString(call, a[2]), numbersOf(unboxValue(call, a[3])), numbersOf(unboxValue(call, a[4])),
			unboxInt(a[5]) as int32, numbersOf(unboxValue(call, a[6])),
		);
		return done();
	});
}

function select(p: GuestProgram, name: string): Routine | null {
	const selected = selectRoutine(p.interp, name);
	return selected.ok ? selected.value : null;
}

const MISSING_EXPORTS = "a guest program re-exports raiserDispatch and raiserDispose from neon's src/platform/raiser/guest";

function guestError(path: string, message: string): Diagnostic {
	return { file: path, line: 0, column: 0, message, severity: ErrorSeverity.Error };
}

export interface GuestOptions {
	projectRoot: string;
	runtimeRoot?: string | null;
	system?: System | null;
	// Build the guest with Neon Refresh (the refreshPass module pass and the refresh define) whatever its build.ms
	// says, so the host previewing it decides, not the author's project.
	refresh?: boolean | null;
	// The Neon checkout the guest imports, whose converters carry the pass: the tree a device unpacks its work into,
	// or by default the checkout this host was built from.
	neonRoot?: string | null;
	// The host app's own routines, given to every interpreter of this guest beside Neon's: openGuest implements them,
	// loadSavedGuest passes them to loadProgram and openGuestCompiler declares them, since msc reads only an
	// interpreter's own routines.
	routines?: HostRoutine[] | null;
	// Libraries the host links natively (built with --define:nativeLibraries), lent to every interpreter of this guest
	// so its programs call them instead of carrying their bytecode: recompiler docs/RAISER.md "Embedding — libraries the host links".
	natives?: NativeLibrary | null;
}

// A host routine named as one Neon gives every guest would shadow it, so it is refused by name.
function hostRoutinesOf(options: GuestOptions, op: string): Result<HostRoutine[], string> {
	const given = options.routines ?? [];
	for (const r of given) {
		if (UI_SIGNATURES.has(r.name) || clockDeclarations().some((d: HostDeclaration): boolean => d.name === r.name)) {
			return Result.err(`${op}: the host routine ${r.name} is one Neon gives every guest`);
		}
	}
	return Result.ok(given);
}

function refreshOverlay(neonRoot: string): ProjectOverlay {
	return {
		defines: { keys: ["refresh"], values: ["true"] },
		modulePasses: [{ from: `${neonRoot}/src/converters`, modulePass: "refreshPass" }],
	};
}

// A guest's performance.now() counts from the program's creation, as a page's counts from its time origin. Under a
// hold it is the held time, and its date moves with it from the epoch the holder names. Released, it goes on from the
// held time, as Exact's `from + elapsed` does (host/web/frames.js:140-171 @13baecf13).
function nowOf(p: GuestProgram): number {
	if (p.held) { return p.heldNow; }
	p.lastNow = Math.max(p.lastNow, performance.now() - p.origin);
	return p.lastNow;
}

function ownsNode(p: GuestProgram, node: HostNode): boolean {
	for (const r of bridgeRoots.values()) {
		if (r.program === p && r.live && r.handles.has(node) && node !== endOf(r)) { return true; }
	}
	return false;
}

// A live guest's frame comes with its host's: one display tick moves both before the draw that shows them, and a window
// that gets no tick holds the guest's frame as it holds its own.
function frameWithHost(p: GuestProgram): void {
	if (p.hostFrame !== null) { return; }
	p.hostFrame = requestFrame((target: number): void => {
		p.hostFrame = null;
		if (p.closed || p.held || !p.frameWanted) { return; }
		if (p.running) {
			frameWithHost(p);
			return;
		}
		p.frameWanted = false;
		const presented = callGuest(p, "raiserFrame", [hostValue(boxFloat(Math.max(nowOf(p), target - p.origin)))]);
		if (!presented.ok) { p.onError(presented.error); }
	});
}

// When the motion the host runs on the program's nodes ends, in the program's time: -1 when none runs.
function hostMotionEnd(p: GuestProgram): number {
	let end = -1.0;
	for (const motion of p.hostMotions.slice(0)) {
		const at = motion();
		if (at !== null) { end = Math.max(end, at as float64); }
	}
	return end;
}

function clockDeclarations(): HostDeclaration[] {
	return [{ name: "msPerformanceNow", signature: "() => number" }, { name: "msTimeNow", signature: "() => number" }];
}

function clockRoutines(p: GuestProgram): HostRoutine[] {
	return [
		{ name: "msPerformanceNow", signature: "() => number", routine: (call: HostCall, a: RaiserValue[]): RaiserValue => boxFloat(nowOf(p)) },
		{ name: "msTimeNow", signature: "() => number", routine: (call: HostCall, a: RaiserValue[]): RaiserValue =>
			boxFloat(p.held ? p.epoch + (p.heldNow - p.heldAt) : Date.now()) },
	];
}

function guestRoutines(p: GuestProgram): HostRoutine[] {
	if (!registered) {
		implementUi();
		registered = true;
	}
	return [...uiRoutines.map((ui: HostRoutine): HostRoutine => uiRoutineOf(p, ui)), ...clockRoutines(p), ...p.hostRoutines];
}

const FIRE_LIMIT: int32 = 4096;

export interface GuestAdvance {
	nowMs: number;
	fired: int32;
	frames: int32;
	stoppedFor: string | null;
}

export interface GuestClock {
	held: boolean;
	nowMs: number;
	heldAtMs: number | null;
}

export function holdGuestClock(p: GuestProgram, epochMs: number): Result<void, string> {
	refuseClosed(p, "holdGuestClock");
	if (p.running) { return Result.err("holdGuestClock: the program is running or loading; hold its clock between calls"); }
	if (p.held) { return Result.err("holdGuestClock: the program's clock is already held"); }
	if (select(p, "raiserFrame") === null) {
		return Result.err("holdGuestClock: the program does not re-export raiserFrame from neon's src/platform/raiser/guest, so its frames cannot be presented on the held clock");
	}
	const now = nowOf(p);
	p.held = true;
	p.heldNow = now;
	p.heldAt = now;
	p.lastFrame = now;
	p.epoch = epochMs;
	p.sounds.table.hold();
	disarm(p);
	return Result.ok(null);
}

function nextFrame(p: GuestProgram): number {
	let k = Math.floor((p.heldNow - p.heldAt) * 60 / 1000);
	let at = p.heldAt + k * 1000 / 60;
	while (at < p.heldNow || at <= p.lastFrame) {
		k = k + 1;
		at = p.heldAt + k * 1000 / 60;
	}
	return at;
}

function land(p: GuestProgram, failures: string[]): void {
	guestCall(p, (): int32 => {
		let landed = runReadyWork(p.interp);
		while (!landed.ok) {
			failures.push(landed.error);
			landed = runReadyWork(p.interp);
		}
		return 0;
	});
}

// Lands the replies answered since the last call at the clock as it stands, firing no timer: Exact's `clock land`.
export function landGuest(p: GuestProgram): Result<int32, string> {
	refuseClosed(p, "landGuest");
	if (p.running) { return Result.err("landGuest: the program is running; land its replies between calls"); }
	const failures: string[] = [];
	land(p, failures);
	arm(p);
	announce(p);
	for (const failure of failures) { p.onError(failure); }
	return Result.ok(failures.length as int32);
}

function moveClock(p: GuestProgram, toMs: number): void {
	p.sounds.table.advance(toMs - p.heldNow);
	p.heldNow = toMs;
}

// The last sounds the program played, for a host that shows them beside its clock.
export function guestSoundsOf(p: GuestProgram): GuestVoice[] { return p.sounds.table.list(); }

export function advanceGuestClock(p: GuestProgram, toMs: number): Result<GuestAdvance, string> {
	refuseClosed(p, "advanceGuestClock");
	if (!p.held) { return Result.err("advanceGuestClock: the program's clock is not held; holdGuestClock first"); }
	if (!Number.isFinite(toMs)) { return Result.err(`advanceGuestClock: ${toMs} is not a finite time`); }
	if (toMs < p.heldNow) { return Result.err(`advanceGuestClock: ${toMs} is before the held time ${p.heldNow}; a held clock never runs backwards`); }
	if (p.running) { return Result.err("advanceGuestClock: the program is running; advance its clock between calls"); }
	const failures: string[] = [];
	let fired: int32 = 0;
	let frames: int32 = 0;
	let stoppedFor: string | null = null;
	let refused: string | null = null;
	land(p, failures);
	while (true) {
		const due = nextTimerDueMs(p.interp);
		const timerAt = due < 0 ? Infinity : Math.max(due, p.heldNow);
		const frameAt = p.frameWanted ? nextFrame(p) : Infinity;
		const at = Math.min(timerAt, frameAt);
		if (at > toMs) { break; }
		if (fired + frames >= FIRE_LIMIT) {
			refused = `advanceGuestClock: ${FIRE_LIMIT} firings in one advance; the clock stays at ${p.heldNow}, its last firing`;
			break;
		}
		moveClock(p, at);
		const before = pendingHostPromises(p.interp);
		if (timerAt <= frameAt) {
			guestCall(p, (): int32 => { runDue(p, failures); return 0; });
			fired = fired + 1;
		} else {
			p.frameWanted = false;
			p.lastFrame = at;
			const presented = callGuest(p, "raiserFrame", [hostValue(boxFloat(at))]);
			if (!presented.ok) { failures.push(presented.error); }
			frames = frames + 1;
		}
		land(p, failures);
		if (pendingHostPromises(p.interp) > before) {
			stoppedFor = "request";
			break;
		}
	}
	land(p, failures);
	if (refused === null && stoppedFor === null) { moveClock(p, toMs); }
	announce(p);
	for (const failure of failures) { p.onError(failure); }
	if (refused !== null) { return Result.err(refused as string); }
	return Result.ok({ nowMs: p.heldNow, fired, frames, stoppedFor });
}

export function releaseGuestClock(p: GuestProgram): void {
	if (!p.held) { return; }
	p.held = false;
	p.origin = performance.now() - p.heldNow;
	p.lastNow = p.heldNow;
	p.sounds.table.release();
	if (p.frameWanted && !p.closed) {
		p.frameWanted = false;
		const presented = callGuest(p, "raiserFrame", [hostValue(boxFloat(nowOf(p)))]);
		if (!presented.ok) { p.onError(presented.error); }
	}
	if (!p.closed) { arm(p); }
}

export function guestClockOf(p: GuestProgram): GuestClock {
	return { held: p.held, nowMs: nowOf(p), heldAtMs: p.held ? p.heldAt : null };
}

function guestInterpreter(options: GuestOptions): Result<Interpreter, string> {
	const runtimeRoot = options.runtimeRoot ?? `${homeDir()}/.metascript`;
	const made = createInterpreter(runtimeRoot, [], options.system ?? null);
	if (!made.ok) { return made; }
	const natives = options.natives ?? null;
	if (natives !== null) { linkNatives(made.value, natives); }
	return made;
}

// What a guest's project configuration gets on top of its build.ms: Neon's refresh pass when asked.
function overlayOf(options: GuestOptions, entry: string): Result<ProjectOverlay | null, string> {
	if (options.refresh !== true) { return Result.ok(null); }
	const neonRoot = options.neonRoot ?? builtNeonRoot();
	const converters = `${neonRoot}/src/converters.ms`;
	const system = options.system ?? null;
	const present = system !== null ? (system as System).isFile(converters) : exists(converters);
	if (!present) { return Result.err(`${entry}: refresh needs Neon's converters at ${converters}, which does not exist; pass neonRoot, the Neon checkout the guest imports`); }
	return Result.ok(refreshOverlay(neonRoot));
}

// Gives the guest its project's configuration before it compiles. applyProjectConfig also puts it in a variable of the
// process that a compile on another thread reads, so a guest that only runs saved programs never gets here.
function configured(p: GuestProgram, path: string): Result<int32, Diagnostic[]> {
	if (p.configured === p.interp) { return Result.ok(0); }
	const applied = applyProjectConfig(p.interp.opts, p.root, p.overlay);
	if (!applied.ok) { return Result.err([guestError(path, applied.error)]); }
	p.configured = p.interp;
	return Result.ok(0);
}

// An interpreter that compiles guests and runs none, with no GuestProgram, clock or state of this module, so a task off
// the window thread can hold it: it declares the routines a guest calls, each with the signature the running side
// implements, and each saveProgram on it after an edit checks again only what the edit reached. loadSavedGuest runs
// the bytes on a GuestProgram.
export function openGuestCompiler(options: GuestOptions): Result<Interpreter, string> {
	const own = hostRoutinesOf(options, "openGuestCompiler");
	if (!own.ok) { return Result.err(own.error); }
	const overlay = overlayOf(options, "openGuestCompiler");
	if (!overlay.ok) { return Result.err(overlay.error); }
	const made = guestInterpreter(options);
	if (!made.ok) { return made; }
	const interp = made.value;
	const applied = applyProjectConfig(interp.opts, realpath(options.projectRoot), overlay.value);
	if (!applied.ok) { return Result.err(applied.error); }
	for (const d of uiDeclarations()) { declareRoutine(interp, d.name, d.signature); }
	for (const d of clockDeclarations()) { declareRoutine(interp, d.name, d.signature); }
	for (const r of own.value) { declareRoutine(interp, r.name, r.signature); }
	return Result.ok(interp);
}

// The program loadGuest would run from `path`, compiled and saved as saveGuest saves it, once, on a fresh compiler.
export function compileGuest(options: GuestOptions, path: string, targetOs: string = ""): Result<Uint8Array, Diagnostic[]> {
	const made = openGuestCompiler(options);
	if (!made.ok) { return Result.err([guestError(path, made.error)]); }
	return saveProgram(made.value, path, targetOs);
}

export function openGuest(options: GuestOptions): Result<GuestProgram, string> {
	const own = hostRoutinesOf(options, "openGuest");
	if (!own.ok) { return Result.err(own.error); }
	const overlay = overlayOf(options, "openGuest");
	if (!overlay.ok) { return Result.err(overlay.error); }
	const made = guestInterpreter(options);
	if (!made.ok) { return Result.err(made.error); }
	const p = new GuestProgram(made.value, options.system ?? null);
	p.root = realpath(options.projectRoot);
	p.overlay = overlay.value;
	p.hostRoutines = own.value;
	p.natives = options.natives ?? null;
	for (const r of guestRoutines(p)) { implementRoutine(p.interp, r.name, r.routine, r.signature); }
	p.unclock = setNodeClock({
		owns: (node: HostNode): boolean => ownsNode(p, node),
		now: (): number => nowOf(p),
		settle: (end: () => float64 | null): (() => void) => {
			p.hostMotions.push(end);
			return (): void => { p.hostMotions = p.hostMotions.filter((other: () => float64 | null): boolean => other !== end); };
		},
	});
	openGuests.push(p);
	return Result.ok(p);
}

// A run that starts the program over has sounds of its own: those before it end once it stands, and go on when it is refused.
function startOver<T, E>(p: GuestProgram, run: () => Result<T, E>): Result<T, E> {
	const before = p.sounds;
	p.sounds = new GuestSounds((): number => nowOf(p));
	const ran = guestCall(p, run);
	if (ran.ok) {
		before.closeAll();
	} else {
		p.sounds.closeAll();
		p.sounds = before;
	}
	return ran;
}

export function loadGuest(p: GuestProgram, path: string): Result<int32, Diagnostic[]> {
	refuseClosed(p, "loadGuest");
	if (p.held) { return Result.err([guestError(path, "the program's clock is held; releaseGuestClock before reloading it")]); }
	const ready = configured(p, path);
	if (!ready.ok) { return ready; }
	const ran = startOver(p, (): Result<int32, Diagnostic[]> => {
		const evaluated = evalModule(p.interp, path);
		return evaluated.ok ? Result.ok(0) : Result.err(evaluated.error);
	});
	return adopt(p, path, ran);
}

// The program loadGuest would run from `path`, compiled and saved as bytes loadSavedGuest takes. `targetOs` names the
// OS of the runtime that will load it ("ios" for a phone); "" is this interpreter's own, and a runtime on another OS
// refuses the bytes.
export function saveGuest(p: GuestProgram, path: string, targetOs: string = ""): Result<Uint8Array, Diagnostic[]> {
	refuseClosed(p, "saveGuest");
	const ready = configured(p, path);
	if (!ready.ok) { return Result.err(ready.error); }
	return saveProgram(p.interp, path, targetOs);
}

const SAVED_PROGRAM = "saved program";

// Runs the bytes saveGuest wrote in a new interpreter that replaces the guest's, so its state goes as a reload's does,
// then mounts every slot as loadGuest does. A program the runtime refuses (format, fingerprint, a host routine
// missing or declared differently) fails with the runtime's message.
export function loadSavedGuest(p: GuestProgram, bytes: Uint8Array): Result<int32, Diagnostic[]> {
	refuseClosed(p, "loadSavedGuest");
	return runAnew(p, () => loadProgram(bytes, p.system, null, guestRoutines(p), p.natives));
}

// Runs the saved program `from` runs, in its present version, without reading it again: `p` gets module state, a heap
// and host routines of its own, and mounts every slot as loadSavedGuest does. Either may close first.
export function shareSavedGuest(p: GuestProgram, from: GuestProgram): Result<int32, Diagnostic[]> {
	refuseClosed(p, "shareSavedGuest");
	refuseClosed(from, "shareSavedGuest");
	return runAnew(p, () => spawnProgram(from.interp, null, guestRoutines(p)));
}

function runAnew(p: GuestProgram, start: () => Result<Interpreter, LoadError>): Result<int32, Diagnostic[]> {
	if (p.held) { return Result.err([guestError(SAVED_PROGRAM, "the program's clock is held; releaseGuestClock before reloading it")]); }
	const ran = startOver(p, (): Result<int32, Diagnostic[]> => {
		const started = start();
		if (!started.ok) { return Result.err([guestError(SAVED_PROGRAM, started.error.message)]); }
		closeInterpreter(p.interp);
		p.interp = started.value;
		return Result.ok(0);
	});
	return adopt(p, SAVED_PROGRAM, ran);
}

// A changed saved program in a fresh VM: state starts over and every slot mounts again, as loadSavedGuest mounts them.
// A refusal (a changed library chunk needs a restart) leaves the running guest and its tree as they were.
export function reloadSavedGuest(p: GuestProgram, bytes: Uint8Array): Result<int32, Diagnostic[]> {
	refuseClosed(p, "reloadSavedGuest");
	if (p.held) { return Result.err([guestError(SAVED_PROGRAM, "the program's clock is held; releaseGuestClock before reloading it")]); }
	const ran = startOver(p, () => reloadProgram(p.interp, bytes));
	if (!ran.ok) { return Result.err([guestError(SAVED_PROGRAM, ran.error.message)]); }
	return adopt(p, SAVED_PROGRAM, Result.ok(0));
}

// A changed saved program swapped in place: module state and mounted components stay, and the guest's own Neon
// Refresh patches what changed from the @afterReload handlers its modules carry when built with the refreshPass module
// pass under -d:refresh. A refusal (a changed class or struct layout, a changed library chunk, a handler that throws)
// leaves the running guest and its tree as they were. One call refreshes, or leaves, every guest that shares the program
// (shareSavedGuest); a refused save starts over with reloadSavedGuest on one of them, which the others then share.
export function refreshSavedGuest(p: GuestProgram, bytes: Uint8Array): Result<int32, Diagnostic[]> {
	refuseClosed(p, "refreshSavedGuest");
	const program = p.interp.registry;
	const sharing = program === null ? [p] : openGuests.filter((other: GuestProgram): boolean => other.interp.registry === program);
	const ran = guestCallOfAll(sharing, () => reloadProgramInPlace(p.interp, bytes));
	for (const each of sharing) { arm(each); }
	if (!ran.ok) { return Result.err([guestError(SAVED_PROGRAM, ran.error.message)]); }
	for (const each of sharing) { announce(each); }
	return Result.ok(p.generation);
}

function adopt(p: GuestProgram, path: string, ran: Result<int32, Diagnostic[]>): Result<int32, Diagnostic[]> {
	arm(p);
	if (!ran.ok) {
		for (const slot of p.slots) { slot.outcome = SlotOutcome.EvalFailed; }
		return Result.err(ran.error);
	}
	p.generation += 1;
	p.dispatch = select(p, "raiserDispatch");
	p.dispose = select(p, "raiserDispose");
	p.framed = select(p, "raiserFrame") !== null;
	if (p.dispatch === null || p.dispose === null) {
		for (const slot of p.slots.slice(0)) { failSlot(slot, SlotOutcome.MissingExports); }
		return Result.err([guestError(path, MISSING_EXPORTS)]);
	}
	const failures: string[] = [];
	for (const slot of p.slots.slice(0)) {
		const failed = mountSlot(slot);
		if (failed !== null) { failures.push(failed); }
	}
	announce(p);
	for (const failure of failures) { p.onError(failure); }
	return Result.ok(p.generation);
}

function regionNodes(r: BridgeRoot): HostNode[] {
	const owned: HostNode[] = [];
	const slot = r.slot;
	let at = slot === null ? r.host.firstChild(regionParent(r)) : r.host.nextSibling((slot as SlotHandle).start);
	while (at !== null && at !== endOf(r)) {
		if (r.handles.has(at as HostNode)) { owned.push(at as HostNode); }
		at = r.host.nextSibling(at as HostNode);
	}
	return owned;
}

function retire(r: BridgeRoot, inGuest: boolean): void {
	if (!r.live) { return; }
	const p = r.program;
	const dispose = p.dispose;
	let failure: string | null = null;
	if (inGuest && r.generation === p.generation && dispose !== null) {
		const got = invoke(p, dispose, [hostValue(boxInt(r.key))]);
		if (!got.ok) { failure = got.error; }
	}
	r.live = false;
	const windowFeed = r.windowFeed;
	r.windowFeed = null;
	if (windowFeed !== null) { windowFeed(); }
	for (const sub of r.subs.slice(0)) { closeSub(sub); }
	const parent = r.host.parentOf(endOf(r) as HostNode);
	if (parent !== null) {
		for (const node of regionNodes(r)) { removeFrom(r, parent as HostNode, node); }
	}
	for (const place of r.places.values()) {
		if (place.announced && failure === null) { failure = `the place ${place.name} left the tree with its slot before its onPlaceGone notice`; }
		p.places.splice(p.places.indexOf(place), 1);
	}
	r.places.clear();
	for (const feed of r.feeds.values()) { feed.dispose(); }
	r.feeds.clear();
	bridgeRoots.delete(r.key);
	if (failure !== null) { p.onError(failure as string); }
}

function showFallback(slot: SlotHandle, fallback: NeonNode): void {
	const parent = slot.host.parentOf(slot.end);
	if (parent === null) { throw new Error(`the guest slot for view ${slot.view} is no longer in the tree`); }
	slot.disposeFallback = createRoot((dispose: Dispose): Dispose => {
		const shown = makeRow(fallback);
		try {
			mountApart(slot.host, parent as HostNode, slot.end, shown);
			slot.fallbackRow = shown;
			return dispose;
		} catch (error) {
			dispose();
			throw error;
		}
	});
	flush();
}

function hideFallback(slot: SlotHandle): void {
	const row = slot.fallbackRow;
	const dispose = slot.disposeFallback;
	slot.fallbackRow = null;
	slot.disposeFallback = null;
	const parent = slot.host.parentOf(slot.end);
	if (row !== null && parent !== null) { removeRow(slot.host, parent as HostNode, row as Row); }
	if (dispose !== null) { dispose(); }
}

function failSlot(slot: SlotHandle, outcome: SlotOutcome): void {
	slot.outcome = outcome;
	const fallback = slot.fallback;
	if (fallback === null || slot.fallbackRow !== null) { return; }
	const old = slot.root;
	slot.root = null;
	if (old !== null) { retire(old as BridgeRoot, true); }
	showFallback(slot, fallback as NeonNode);
}

function mountSlot(slot: SlotHandle): string | null {
	const p = slot.program;
	if (p.dispatch === null || p.dispose === null) {
		failSlot(slot, SlotOutcome.MissingExports);
		return `${slot.view}: ${MISSING_EXPORTS}`;
	}
	const selected = selectRoutine(p.interp, slot.view);
	if (!selected.ok) {
		failSlot(slot, SlotOutcome.MissingView);
		return selected.error;
	}
	const r = new BridgeRoot(nextKey, p, slot.host, slot);
	nextKey += 1;
	bridgeRoots.set(r.key, r);
	const args: RaiserHostValue[] = [hostValue(boxInt(r.key))];
	for (const arg of slot.args) { args.push(arg); }
	const got = invoke(p, selected.value, args);
	if (!got.ok) {
		retire(r, false);
		failSlot(slot, SlotOutcome.ViewThrew);
		return `${slot.view}: ${got.error}`;
	}
	const old = slot.root;
	slot.root = r;
	slot.outcome = SlotOutcome.Mounted;
	if (old !== null) { retire(old as BridgeRoot, true); }
	hideFallback(slot);
	return null;
}

export function slotStatus(slot: SlotHandle): SlotStatus {
	const r = slot.root;
	if (slot.fallbackRow !== null) { return { outcome: slot.outcome, shown: SlotShown.Fallback, root: null }; }
	if (r === null) { return { outcome: slot.outcome, shown: SlotShown.Nothing, root: null }; }
	const root = r as BridgeRoot;
	return {
		outcome: slot.outcome,
		shown: inert(root) ? SlotShown.InertGuest : SlotShown.Guest,
		root: { key: root.key, generation: root.generation },
	};
}

function startSlot(
	program: GuestProgram,
	view: string,
	args: RaiserHostValue[],
	host: Host,
	parent: HostNode,
	before: HostNode | null,
	fallback: NeonNode | null,
	sceneView: NeonNode | null,
	font: string | null,
): SlotHandle {
	refuseClosed(program, "openSlot");
	const face = font === null ? null : slotFaceOf(program, font);
	const start = host.createText("");
	place(host, parent, start, before);
	const end = host.createText("");
	place(host, parent, end, before);
	const slot = new SlotHandle(program, view, args, host, start, end, fallback, sceneView, face, boxOf(host, parent));
	program.slots.push(slot);
	openSlots.push(slot);
	return slot;
}

function mountReported(slot: SlotHandle): void {
	const failed = mountSlot(slot);
	announce(slot.program);
	if (failed !== null) { slot.program.onError(failed as string); }
}

function release(slot: SlotHandle): void {
	if (slot.closed) { throw new Error(`the guest slot for view ${slot.view} is already closed`); }
	slot.closed = true;
	const p = slot.program;
	const at = p.slots.indexOf(slot);
	if (at >= 0) { p.slots.splice(at, 1); }
	openSlots.splice(openSlots.indexOf(slot), 1);
	const r = slot.root;
	slot.root = null;
	if (r !== null) { retire(r as BridgeRoot, true); }
	hideFallback(slot);
}

export function openSlot(
	program: GuestProgram,
	view: string,
	args: RaiserHostValue[],
	host: Host,
	parent: HostNode,
	before: HostNode | null,
	fallback: NeonNode | null = null,
	sceneView: NeonNode | null = null,
	font: string | null = null,
): SlotHandle {
	const slot = startSlot(program, view, args, host, parent, before, fallback, sceneView, font);
	slot.owned = true;
	try {
		followBox(slot);
		mountReported(slot);
	} catch (error) {
		closeSlot(slot);
		throw error;
	}
	return slot;
}

export function closeSlot(slot: SlotHandle): void {
	release(slot);
	for (const marker of [slot.start, slot.end]) {
		const parent = slot.host.parentOf(marker);
		if (parent !== null) { slot.host.removeChild(parent as HostNode, marker); }
	}
}

export interface GuestSlotProps {
	program: GuestProgram;
	view: string;
	args?: RaiserHostValue[] | null;
	fallback?: NeonNode | null;
	sceneView?: NeonNode | null;
	font?: string | null;
}

export function GuestSlot(props: GuestSlotProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const slot = startSlot(props.program, props.view, props.args ?? [], host, parent, before, props.fallback ?? null, props.sceneView ?? null, props.font ?? null);
		onCleanup((): void => { if (!slot.closed) { release(slot); } });
		// A region builds its rows in a detached holder, so the slot's own parent is known once the row is placed.
		onSettled((): Cleanup | null => { followBox(slot); return null; });
		mountReported(slot);
	};
}

export function closeGuest(p: GuestProgram): void {
	refuseClosed(p, "closeGuest");
	for (const slot of p.slots.slice(0)) {
		if (slot.owned) { closeSlot(slot); } else { release(slot); }
	}
	p.closed = true;
	for (const loads of p.assetHolds.values()) { loads.release(); }
	p.assetHolds.clear();
	p.sounds.closeAll();
	for (const held of p.assetUrls.values()) { revokeObjectURL(held.url); }
	p.assetUrls.clear();
	p.unclock();
	if (p.hostFrame !== null) { cancelFrame(p.hostFrame as int32); }
	closeInterpreter(p.interp);
	openGuests.splice(openGuests.indexOf(p), 1);
	disarm(p);
}
