import { MeasureError } from "../../render/hostTypes";
import { NeonEvent, neonEvent } from "../../render/event";
import { EdgeInsets, WindowDimensions } from "../../render/environment";
import {
	AreaResize, AreaPointerEvent, AreaPointerKind, AreaPointerDevice, AreaKeyEvent, AreaKeyAction, AreaKeyMod, AreaPreedit,
} from "../../render/voidAreaHandle";

export const NO_NODE: int32 = -1;
export const NO_HANDLER: int32 = -1;
export const REGION: int32 = 0;
export const REGION_END: int32 = 1;

const INDEX_BITS: int32 = 20;
const INDEX_MASK: int32 = 1048575;
export const GENERATIONS: int32 = 1024;

export const CAN_PARAGRAPH: int32 = 1;
export const CAN_FOCUS: int32 = 2;
export const CAN_SCROLL_TO: int32 = 4;
export const CAN_MEASURE_TEXT: int32 = 8;
export const CAN_MEASURE_IN_WINDOW: int32 = 16;
export const CAN_MEASURE_LAYOUT: int32 = 32;
export const CAN_VOID_AREA: int32 = 64;
export const CAN_POINTER_LOCK: int32 = 128;

export enum PropKind {
	Number = 0,
	Vec3 = 1,
	Quat = 2,
	Vec4 = 3,
	Flag = 4,
	List = 5,
}

export const DESCRIPTION_HEAD: int32 = 8;

export const MESH_HAS_UVS: int32 = 1;
export const MESH_HAS_TANGENTS: int32 = 2;
export const MESH_HAS_UV_B: int32 = 4;
export const MESH_HAS_SKIN: int32 = 8;
export const MESH_WIDE_INDICES: int32 = 16;

export const MEASURE_ERRORS: MeasureError[] = [
	MeasureError.NotMounted,
	MeasureError.NotLaidOut,
	MeasureError.NotAncestor,
	MeasureError.Unsupported,
];

export function can(capabilities: int32, capability: int32): boolean {
	return (capabilities & capability) !== 0;
}

export function handleAt(index: int32, generation: int32): int32 {
	return (generation << INDEX_BITS) | index;
}

export function handleIndex(handle: int32): int32 {
	return handle & INDEX_MASK;
}

export function handleGeneration(handle: int32): int32 {
	return handle >> INDEX_BITS;
}

export const WINDOW_CHANGE = "window.change";
export const AREA_RESIZE = "area.resize";
export const AREA_FOCUS = "area.focus";
export const AREA_POINTER = "area.pointer";
export const AREA_KEY = "area.key";
export const AREA_TEXT = "area.text";
export const AREA_PREEDIT = "area.preedit";
// What the host answered a lock request with: `text` is its refusal, empty when it gave the pointer.
export const LOCK_ANSWER = "lock.answer";

// What a guest root knows of the window it is mounted in: `slot` is its slot's parent box, null while the host has not
// laid it out or lays nothing out; `main` is the host's own window.
export interface GuestWindow {
	slot: WindowDimensions | null;
	main: WindowDimensions;
	pixelRatio: number;
	fontScale: number;
	dark: boolean;
	keyboard: number;
	insets: EdgeInsets;
}

export function windowNumbers(w: GuestWindow): number[] {
	const slot = w.slot;
	return [
		slot === null ? 0 : 1, slot === null ? 0 : slot.width, slot === null ? 0 : slot.height, w.main.width, w.main.height,
		w.pixelRatio, w.fontScale, w.dark ? 1 : 0, w.keyboard, w.insets.top, w.insets.right, w.insets.bottom, w.insets.left,
	];
}

export function windowOf(n: number[]): GuestWindow {
	return {
		slot: n[0] === 0 ? null : { width: n[1], height: n[2] },
		main: { width: n[3], height: n[4] },
		pixelRatio: n[5], fontScale: n[6], dark: n[7] !== 0, keyboard: n[8],
		insets: { top: n[9], right: n[10], bottom: n[11], left: n[12] },
	};
}

export function areaResizeEvent(e: AreaResize): NeonEvent {
	const ev = neonEvent(AREA_RESIZE);
	ev.width = e.pixelWidth;
	ev.height = e.pixelHeight;
	ev.deltaX = e.scale;
	return ev;
}

export function areaResizeOf(ev: NeonEvent): AreaResize {
	return { pixelWidth: ev.width as int32, pixelHeight: ev.height as int32, scale: ev.deltaX as float32 };
}

export function areaFocusEvent(focused: boolean): NeonEvent {
	const ev = neonEvent(AREA_FOCUS);
	ev.pressed = focused;
	return ev;
}

export function areaPointerEvent(e: AreaPointerEvent): NeonEvent {
	const ev = neonEvent(AREA_POINTER);
	ev.cursor = e.kind as int32;
	ev.locationX = e.pixelX;
	ev.locationY = e.pixelY;
	ev.button = e.button;
	ev.pressed = e.pressed;
	ev.deltaX = e.dx;
	ev.deltaY = e.dy;
	ev.deltaMode = e.deltaMode;
	ev.mods = (e.mods as uint16) as number;
	ev.scancode = e.device as int32;
	return ev;
}

export function areaPointerOf(ev: NeonEvent): AreaPointerEvent {
	return {
		kind: pointerKindOf(ev.cursor as int32), pixelX: ev.locationX, pixelY: ev.locationY, button: ev.button as int32,
		pressed: ev.pressed, dx: ev.deltaX, dy: ev.deltaY, deltaMode: ev.deltaMode, mods: ((ev.mods as uint16) as BitSet<AreaKeyMod>),
		device: pointerDeviceOf(ev.scancode as int32),
	};
}

function pointerDeviceOf(n: int32): AreaPointerDevice {
	if (n === (AreaPointerDevice.Mouse as int32)) { return AreaPointerDevice.Mouse; }
	if (n === (AreaPointerDevice.Touch as int32)) { return AreaPointerDevice.Touch; }
	throw new Error(`area.pointer: ${n} is not an AreaPointerDevice`);
}

function pointerKindOf(n: int32): AreaPointerKind {
	if (n === (AreaPointerKind.Button as int32)) { return AreaPointerKind.Button; }
	if (n === (AreaPointerKind.Motion as int32)) { return AreaPointerKind.Motion; }
	if (n === (AreaPointerKind.Wheel as int32)) { return AreaPointerKind.Wheel; }
	if (n === (AreaPointerKind.Leave as int32)) { return AreaPointerKind.Leave; }
	throw new Error(`area.pointer: ${n} is not an AreaPointerKind`);
}

export function areaKeyEvent(e: AreaKeyEvent): NeonEvent {
	const ev = neonEvent(AREA_KEY);
	ev.cursor = e.action as int32;
	ev.x = e.key;
	ev.scancode = e.scancode;
	ev.mods = (e.mods as uint16) as number;
	ev.consumedMods = (e.consumedMods as uint16) as number;
	ev.unshifted = e.unshifted;
	ev.text = e.text;
	ev.imeHandled = e.imeHandled;
	return ev;
}

export function areaKeyOf(ev: NeonEvent): AreaKeyEvent {
	return {
		action: keyActionOf(ev.cursor as int32), key: ev.x as int32, scancode: ev.scancode as int32,
		mods: ((ev.mods as uint16) as BitSet<AreaKeyMod>), consumedMods: ((ev.consumedMods as uint16) as BitSet<AreaKeyMod>),
		unshifted: ev.unshifted as int32, text: ev.text, imeHandled: ev.imeHandled,
	};
}

function keyActionOf(n: int32): AreaKeyAction {
	if (n === (AreaKeyAction.Release as int32)) { return AreaKeyAction.Release; }
	if (n === (AreaKeyAction.Press as int32)) { return AreaKeyAction.Press; }
	if (n === (AreaKeyAction.Repeat as int32)) { return AreaKeyAction.Repeat; }
	throw new Error(`area.key: ${n} is not an AreaKeyAction`);
}

export function areaTextEvent(text: string): NeonEvent {
	const ev = neonEvent(AREA_TEXT);
	ev.text = text;
	return ev;
}

export function areaPreeditEvent(e: AreaPreedit): NeonEvent {
	const ev = neonEvent(AREA_PREEDIT);
	ev.text = e.text;
	ev.cursor = e.cursor;
	return ev;
}

// A host hands a guest objects, never struct values: a struct type here would stop the Raiser at the first destructuring.
export interface WirePoint {
	x: float32;
	y: float32;
	z: float32;
}

export interface WireRay {
	origin: WirePoint;
	direction: WirePoint;
}

export interface WireUv {
	u: float32;
	v: float32;
}

export interface WireEvent extends NeonEvent {
	point: WirePoint;
	distance: float32;
	ray: WireRay;
	uv: WireUv | null;
}
