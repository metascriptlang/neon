import { Host, HostNode } from "../render/hostTypes";
import { VoidHost, VoidNode, TextClipboard, GUARD_NESTED } from "../platform/void/host";
import { DOM_DELTA_PIXEL } from "../render/event";
import { AreaKeyAction, AreaKeyEvent, AreaKeyMod } from "../render/voidAreaHandle";
import { TargetPlatform, targetPlatform } from "../scroll/platform";
import { ScriptedKey, scriptedKey, keyEvent, modifierKey, modifierNamed, modSet } from "./keys";

export type TouchStep = "began" | "moved" | "ended" | "cancelled";

export interface DevArea {
	vh: VoidHost;
	pointer: (x: float32, y: float32, pressed: boolean, button: int32, mods: BitSet<AreaKeyMod>) => EdgeStop | null;
	move: (x: float32, y: float32, button: int32, mods: BitSet<AreaKeyMod>) => EdgeStop | null;
	touch: (step: TouchStep, x: float32, y: float32, at: float64 | null, mods: BitSet<AreaKeyMod>) => EdgeStop | null;
	wheel: (x: float32, y: float32, dx: float32, dy: float32, mods: BitSet<AreaKeyMod>) => EdgeStop | null;
	hover: (x: float32, y: float32) => EdgeStop | null;
	key: (e: AreaKeyEvent, code: string) => EdgeStop | null;
	text: (text: string) => EdgeStop | null;
	clearHeld: () => void;
	busy: () => boolean;
	drainMotion: () => void;
	unproven: (typing: boolean) => string | null;
	// What outside `top` would hear a pointer at this point, or null.
	foreignAt: (top: VoidNode, x: float32, y: float32) => string | null;
	capture: (capture: AreaCapture) => void;
	// The pixels of a rectangle of the frame being drawn, top row first.
	read: (x: int32, y: int32, width: int32, height: int32, out: Span<uint8>) => AreaReadRefusal | null;
}

export interface AreaFrame {
	frame: int32;
	pixelWidth: int32;
	pixelHeight: int32;
	scale: float32;
}

export interface AreaCapture {
	// While the frame is still open: the one time its pixels can be read, and the window waits for it.
	drawn: (frame: AreaFrame) => void;
	// Once the frame is on its way to the screen.
	committed: () => void;
	dropped: (why: string) => void;
}

export enum AreaReadRefusal { OutsideDrawn, WrongSize, ReadFailed, Unsupported }

export interface EdgeStop {
	busy: boolean;
	detail: string;
}

export enum DevScopeError { NotAVoidArea, NotInArea, Removed }

export enum DevRefusal {
	ScopeClosed,
	ForeignScope,
	NotIssued,
	Removed,
	OutsideScope,
	NotLaidOut,
	Intercepted,
	NotFocused,
	ForeignFocus,
	TargetGoneDuringPress,
	Busy,
	InvalidLimits,
	Unsupported,
	ForeignListenerBlocked,
	HandlerFailed,
}

export class DevRef {
	scope: DevScope;
	node: VoidNode;

	constructor(scope: DevScope, node: VoidNode) {
		this.scope = scope;
		this.node = node;
	}
}

export interface ScopeNode {
	ref: DevRef;
	tag: string;
	// What the app names the node for a screen reader, null when it does not.
	label: string | null;
	text: string;
	value: string | null;
	focused: boolean;
	pressable: boolean;
	x: float32;
	y: float32;
	w: float32;
	h: float32;
	children: ScopeNode[];
}

export interface ScopeTree {
	root: ScopeNode;
	truncated: boolean;
}

export interface DevActRefusal {
	reason: DevRefusal;
	detail: string;
	hit: DevRef | null;
}

export interface ScopeFrame {
	frame: int32;
	scale: float32;
	x: int32;
	y: int32;
	width: int32;
	height: int32;
	rgba: Vec<uint8>;
}

export interface ScopeLimits {
	maxNodes: int32;
	maxDepth: int32;
}

const areas: DevArea[] = [];

function refusal(reason: DevRefusal, detail: string, hit: DevRef | null = null): DevActRefusal {
	return { reason, detail, hit };
}

export class DevScope {
	area: DevArea | null;
	root: VoidNode;
	issued: VoidNode[] = [];
	// What a scripted copy, cut or paste works on, so that it leaves the person's clipboard alone.
	copied: string = "";
	// What the operation under way wrote there, and the text it pastes in place of what is there.
	wrote: string | null = null;
	given: string | null = null;
	clipboard: TextClipboard;

	constructor(area: DevArea, root: VoidNode) {
		this.area = area;
		this.root = root;
		this.clipboard = {
			write: (text: string): boolean => {
				this.copied = text;
				this.wrote = text;
				return true;
			},
			read: (): string => this.given ?? this.copied,
		};
	}
}

const scopes: DevScope[] = [];

export function registerDevArea(area: DevArea): () => void {
	areas.push(area);
	return (): void => {
		const at = areas.indexOf(area);
		if (at >= 0) { areas.splice(at, 1); }
		for (let i = scopes.length - 1; i >= 0; i -= 1) {
			if (scopes[i].area === area) { closeScope(scopes[i]); }
		}
		presses.delete(area.vh);
		hovers.delete(area.vh);
	};
}

export function openDevScope(host: Host, root: HostNode): Result<DevScope, DevScopeError> {
	let found: DevArea | null = null;
	for (const a of areas) {
		if (a.vh.host === host) { found = a; }
	}
	if (found === null) { return Result.err(DevScopeError.NotAVoidArea); }
	const area = found as DevArea;
	if (!(root instanceof VoidNode)) { return Result.err(DevScopeError.NotInArea); }
	const n = root as VoidNode;
	if (n.disposed) { return Result.err(DevScopeError.Removed); }
	if (!inside(area.vh, n, area.vh.root as VoidNode)) { return Result.err(DevScopeError.NotInArea); }
	for (let i = scopes.length - 1; i >= 0; i -= 1) {
		if (scopes[i].root.disposed) { closeScope(scopes[i]); }
	}
	const scope = new DevScope(area, n);
	scopes.push(scope);
	return Result.ok(scope);
}

export function closeScope(scope: DevScope): void {
	for (let i = captures.length - 1; i >= 0; i -= 1) {
		if (captures[i].scope === scope) { dropCapture(captures[i]); }
	}
	scope.area = null;
	scope.issued = [];
	const at = scopes.indexOf(scope);
	if (at >= 0) { scopes.splice(at, 1); }
}

function owns(vh: VoidHost, n: VoidNode): boolean {
	return n.row >= 0 && n.row < vh.tree.nodes.length && vh.tree.nodes[n.row] === n;
}

function inside(vh: VoidHost, node: VoidNode, top: VoidNode): boolean {
	if (!owns(vh, node) && node !== top) { return false; }
	let cur: VoidNode | null = node;
	while (cur !== null) {
		if (cur === top) { return true; }
		cur = vh.tree.parentOf(cur as VoidNode);
	}
	return false;
}

function openArea(scope: DevScope): Result<DevArea, DevActRefusal> {
	const a = scope.area;
	if (a === null) { return Result.err(refusal(DevRefusal.ScopeClosed, "the scope was closed or its area released")); }
	if (scope.root.disposed) {
		closeScope(scope);
		return Result.err(refusal(DevRefusal.ScopeClosed, "the scope's root was removed"));
	}
	return Result.ok(a as DevArea);
}

// A number that stays the same while nothing in the scope's area changes, so a reader can skip scopeTree. It counts the
// whole area, not only the scope's subtree: a change outside the root may move it.
export function scopeVersion(scope: DevScope): Result<int32, DevActRefusal> {
	const opened = openArea(scope);
	if (!opened.ok) { return Result.err(opened.error); }
	return Result.ok(opened.value.vh.version());
}

function isRegionMarker(vh: VoidHost, n: VoidNode): boolean {
	return n.tag === "" && vh.tree.childrenOf(n).length === 0 && vh.describe(n).text === "";
}

function readableChildren(vh: VoidHost, n: VoidNode): VoidNode[] {
	return vh.tree.childrenOf(n).filter((c: VoidNode): boolean => !c.disposed && !isRegionMarker(vh, c));
}

export function scopeTree(scope: DevScope, limits: ScopeLimits): Result<ScopeTree, DevActRefusal> {
	const opened = openArea(scope);
	if (!opened.ok) { return Result.err(opened.error); }
	const vh = opened.value.vh;
	if (limits.maxNodes < (1 as int32) || limits.maxDepth < (0 as int32)) {
		return Result.err(refusal(DevRefusal.InvalidLimits, `maxNodes must be at least 1 and maxDepth at least 0; got ${limits.maxNodes} and ${limits.maxDepth}`));
	}
	if (!vh.laidOut()) { return Result.err(refusal(DevRefusal.NotLaidOut, "the area has not been laid out")); }
	const settled = vh.settle(scope.root);
	if (settled === null) {
		closeScope(scope);
		return Result.err(refusal(DevRefusal.ScopeClosed, "the scope's root was removed"));
	}
	const issued: VoidNode[] = [];
	let truncated = false;
	const visit = (n: VoidNode, depth: int32): ScopeNode => {
		issued.push(n);
		const d = vh.describe(n);
		const children: ScopeNode[] = [];
		if (depth < limits.maxDepth) {
			for (const c of readableChildren(vh, n)) {
				if (issued.length >= limits.maxNodes) {
					truncated = true;
					break;
				}
				children.push(visit(c, depth + 1));
			}
		} else if (readableChildren(vh, n).length > 0) {
			truncated = true;
		}
		return {
			ref: new DevRef(scope, n),
			tag: d.tag, label: n.accessibilityLabel, text: d.text, value: d.value, focused: d.focused, pressable: d.pressable,
			x: d.x, y: d.y, w: d.w, h: d.h,
			children,
		};
	};
	const root = visit(scope.root, 0);
	scope.issued = issued;
	return Result.ok({ root, truncated });
}

function target(scope: DevScope, ref: DevRef): Result<DevArea, DevActRefusal> {
	const opened = openArea(scope);
	if (!opened.ok) { return opened; }
	if (ref.scope !== scope) { return Result.err(refusal(DevRefusal.ForeignScope, "the ref belongs to another scope")); }
	if (ref.node.disposed) { return Result.err(refusal(DevRefusal.Removed, "the node was removed")); }
	if (scope.issued.indexOf(ref.node) < 0) { return Result.err(refusal(DevRefusal.NotIssued, "the scope's latest tree did not hand out this node")); }
	if (!inside(opened.value.vh, ref.node, scope.root)) { return Result.err(refusal(DevRefusal.OutsideScope, "the node moved out of the scope")); }
	return opened;
}

function hitRef(scope: DevScope, vh: VoidHost, hit: VoidNode | null): DevRef | null {
	if (hit === null || !inside(vh, hit as VoidNode, scope.root)) { return null; }
	return new DevRef(scope, hit as VoidNode);
}

class EdgeOutcome {
	blocked: string | null = null;
	stop: EdgeStop | null = null;
	thrown: string | null = null;
	nested: boolean = false;
}

function runEdge(scope: DevScope, area: DevArea, deliver: () => EdgeStop | null): EdgeOutcome {
	const out = new EdgeOutcome();
	const theirs = area.vh.useClipboard(scope.clipboard);
	try {
		const blocked = area.vh.guarded(scope.root, false, (): void => { out.stop = deliver(); });
		if (blocked === GUARD_NESTED) { out.nested = true; } else { out.blocked = blocked; }
	} catch (e) {
		if (e instanceof Error) { out.thrown = (e as Error).message; } else { out.thrown = NOT_AN_ERROR; }
		out.blocked = area.vh.lastBlocked();
	} finally {
		const _ours = area.vh.useClipboard(theirs);
	}
	return out;
}

function stopped(o: EdgeOutcome): DevActRefusal | null {
	if (o.nested) { return refusal(DevRefusal.Busy, "another scoped operation is running on this area"); }
	if (o.thrown !== null) { return refusal(DevRefusal.HandlerFailed, o.thrown as string); }
	if (o.blocked !== null) { return refusal(DevRefusal.ForeignListenerBlocked, `${o.blocked as string} outside the scope was not called; the operation stopped there`); }
	if (o.stop !== null) { return refusal((o.stop as EdgeStop).busy ? DevRefusal.Busy : DevRefusal.Unsupported, (o.stop as EdgeStop).detail); }
	return null;
}

function cleanup(scope: DevScope, area: DevArea): string {
	let note = "";
	try {
		area.vh.guarded(scope.root, true, (): void => { area.vh.abortGesture(); });
	} catch (e) {
		const message = e instanceof Error ? (e as Error).message : NOT_AN_ERROR;
		note = `; cleaning up the gesture also threw: ${message}`;
	}
	area.clearHeld();
	return note;
}

function withNote(r: DevActRefusal, note: string): DevActRefusal {
	return refusal(r.reason, r.detail + note, r.hit);
}

const NOT_AN_ERROR = "a handler threw a value that is not an Error (a thrown string is unreadable until .inbox/compiler/2026-11-13-a-caught-string-narrowed-by-typeof-emits-a-pointer-to-msstring-cast.md)";

// The node a pointer at (x, y), in the area's layout points, would reach in the current layout if the scope's root were on top;
// nothing is delivered and nothing is laid out, so a tree changed since its layout is refused.
export function scopeHitAt(scope: DevScope, x: float32, y: float32): Result<DevRef | null, DevActRefusal> {
	const opened = openArea(scope);
	if (!opened.ok) { return Result.err(opened.error); }
	const vh = opened.value.vh;
	if (!vh.laidOut()) { return Result.err(refusal(DevRefusal.NotLaidOut, "the area has not been laid out")); }
	if (vh.layoutPending()) { return Result.err(refusal(DevRefusal.NotLaidOut, "the tree changed since the frame was drawn; pick again after the next frame")); }
	const hit = vh.hitFrom(scope.root, x, y);
	if (hit === null) { return Result.ok(null); }
	if (scope.issued.indexOf(hit as VoidNode) < 0) { scope.issued.push(hit as VoidNode); }
	return Result.ok(new DevRef(scope, hit as VoidNode));
}

export enum CaptureKind { Down, Move, Up, Wheel, Leave }

export type CaptureHandler = (kind: CaptureKind, x: float32, y: float32) => void;

class InputCapture {
	scope: DevScope;
	handler: CaptureHandler;
	live: boolean = true;

	constructor(scope: DevScope, handler: CaptureHandler) {
		this.scope = scope;
		this.handler = handler;
	}
}

// The press an area holds: the capture that took its first down (null when the tree took it) and every button still down.
class HeldPress {
	owner: InputCapture | null;
	buttons: int32[];

	constructor(owner: InputCapture | null, button: int32) {
		this.owner = owner;
		this.buttons = [button];
	}
}

const captures: InputCapture[] = [];
const presses: Map<VoidHost, HeldPress> = new Map<VoidHost, HeldPress>();
// The capture that took an area's last move, which owns the pointer's leave.
const hovers: Map<VoidHost, InputCapture> = new Map<VoidHost, InputCapture>();

// Physical pointer input over the scope goes to handler, in area layout points, before the area's hub, hit testing, hover,
// focus or dispatch; the returned function removes it. A point whose topmost hit lies outside the scope stays with the tree.
export function scopeCaptureInput(scope: DevScope, handler: CaptureHandler): () => void {
	const capture = new InputCapture(scope, handler);
	captures.push(capture);
	return (): void => { dropCapture(capture); };
}

function dropCapture(capture: InputCapture): void {
	capture.live = false;
	const at = captures.indexOf(capture);
	if (at >= 0) { captures.splice(at, 1); }
}

function takes(capture: InputCapture, vh: VoidHost, x: float32, y: float32): boolean {
	const scope = capture.scope;
	const area = scope.area;
	if (area === null || (area as DevArea).vh !== vh || scope.root.disposed || !vh.laidOut()) { return false; }
	const hit = vh.hitAt(x, y);
	if (hit !== null) { return inside(vh, hit as VoidNode, scope.root); }
	const d = vh.describe(scope.root);
	return x >= d.x && y >= d.y && x < d.x + d.w && y < d.y + d.h;
}

function tell(capture: InputCapture, kind: CaptureKind, x: float32, y: float32): void {
	if (capture.live) { capture.handler(kind, x, y); }
}

// Called by the window host for each physical pointer event; true when a capture took it and the tree must not see it.
// A press stays with whoever took its first down, through every button pressed meanwhile, until the last of them comes up,
// even when the capture was removed or its scope closed in between.
export function captureInput(vh: VoidHost, kind: CaptureKind, x: float32, y: float32, button: int32): boolean {
	const held = presses.get(vh);
	if (held !== undefined) {
		const press = held as HeldPress;
		if (kind === CaptureKind.Down && press.buttons.indexOf(button) < 0) { press.buttons.push(button); }
		if (kind === CaptureKind.Up) {
			const at = press.buttons.indexOf(button);
			if (at >= 0) { press.buttons.splice(at, 1); }
			if (press.buttons.length === 0) { presses.delete(vh); }
		}
		if (press.owner === null) { return false; }
		const owner = press.owner as InputCapture;
		if (kind === CaptureKind.Move) { hovers.set(vh, owner); }
		tell(owner, kind, x, y);
		return true;
	}
	if (kind === CaptureKind.Leave) {
		const over = hovers.get(vh);
		hovers.delete(vh);
		if (over === undefined) { return false; }
		tell(over as InputCapture, kind, x, y);
		return true;
	}
	let taker: InputCapture | null = null;
	for (let i = captures.length - 1; i >= 0; i -= 1) {
		if (takes(captures[i], vh, x, y)) {
			taker = captures[i];
			break;
		}
	}
	if (kind === CaptureKind.Down) { presses.set(vh, new HeldPress(taker, button)); }
	if (kind === CaptureKind.Move) {
		if (taker === null) { hovers.delete(vh); } else { hovers.set(vh, taker as InputCapture); }
	}
	if (taker === null) { return false; }
	tell(taker as InputCapture, kind, x, y);
	return true;
}

// A finger held across calls, as Exact's `tap down`, `tap move`, `tap hold` and `tap up` keep one (agent.mjs): a host can
// advance a held clock between the steps, which is how a long press or a drag runs on it. The area stays busy while it
// is held, and each step checks again that the target is in the scope and the area gained no listener of its own.
export type ContactEnd = "up" | "cancel" | "pointer" | "target-gone" | "foreign-listener" | "refused";

const ENDED: string[] = ["released", "cancelled", "ended because the person took the pointer", "ended because its target left", "ended because a listener outside the scope started listening", "ended because a step was refused"];

let heldContacts: HeldContact[] = [];

function endContact(contact: HeldContact, by: ContactEnd): void {
	contact.open = false;
	contact.endedBy = by;
	heldContacts = heldContacts.filter((other: HeldContact): boolean => other !== contact);
}

function endedText(contact: HeldContact): string {
	const by = contact.endedBy;
	const at = by === null ? -1 : ["up", "cancel", "pointer", "target-gone", "foreign-listener", "refused"].indexOf(by as string);
	return at < 0 ? "ended" : ENDED[at];
}

// The person always wins the canvas: a real pointer event on an area cancels the scripted contact held there, within
// its scope, before the event is delivered, and the contact records why it ended.
export function takePointer(vh: VoidHost): void {
	for (const contact of heldContacts.slice(0)) {
		if (contact.area.vh !== vh) { continue; }
		endContact(contact, "pointer");
		cleanup(contact.scope, contact.area);
	}
}

export class HeldContact {
	scope: DevScope;
	ref: DevRef;
	area: DevArea;
	hit: VoidNode;
	x: float32;
	y: float32;
	open: boolean = true;
	endedBy: ContactEnd | null = null;
	touch: boolean = false;
	button: int32 = LEFT;
	mods: BitSet<AreaKeyMod> = modSet([]);
	lastAt: float64 | null = null;

	constructor(scope: DevScope, ref: DevRef, area: DevArea, hit: VoidNode, x: float32, y: float32) {
		this.scope = scope;
		this.ref = ref;
		this.area = area;
		this.hit = hit;
		this.x = x;
		this.y = y;
	}
}

function stepNote(step: string): string {
	return step === "the down" ? "" : `; found at ${step}`;
}

function heldStep(contact: HeldContact, step: string): DevActRefusal | null {
	if (!contact.open) { return refusal(DevRefusal.Unsupported, `${step}: the contact was already ${endedText(contact)}`); }
	const scope = contact.scope;
	const vh = contact.area.vh;
	if (contact.ref.node.disposed || scope.area === null || scope.root.disposed || !inside(vh, contact.ref.node, scope.root)) {
		endContact(contact, "target-gone");
		return refusal(DevRefusal.TargetGoneDuringPress, "the target left during the press; the gesture was cancelled within the scope and no release was sent" + cleanup(scope, contact.area) + stepNote(step));
	}
	if (contact.area.unproven(false) !== null) {
		endContact(contact, "foreign-listener");
		return refusal(DevRefusal.ForeignListenerBlocked, `the area outside the scope started listening during the press and was not called; the gesture was cancelled within the scope` + cleanup(scope, contact.area) + stepNote(step));
	}
	return null;
}

export interface ScopePoint {
	x: float32;
	y: float32;
}

export type ScopeModifier = "Shift" | "Control" | "Alt" | "Meta";
export type ScopeButton = "left" | "right" | "middle";

// In the order of the window's numbers, 1 for the left one.
const BUTTONS: ScopeButton[] = ["left", "right", "middle"];
const LEFT: int32 = 1;

export interface ContactOptions {
	touch?: boolean;
	// Where in the node, in the area's logical points, the frame `scopeMove` uses; its centre when left out.
	at?: ScopePoint | null;
	// Held during the contact as flags of its events, until a move or an up names others.
	modifiers?: ScopeModifier[] | null;
}

export interface PressOptions extends ContactOptions {
	button?: ScopeButton;
	// 1, 2 or 3 presses at one place, as a double and a triple click are.
	clicks?: int32;
}

export interface WheelOptions {
	at?: ScopePoint | null;
	modifiers?: ScopeModifier[] | null;
}

function modsNamed(names: ScopeModifier[] | null): AreaKeyMod[] {
	const mods: AreaKeyMod[] = [];
	for (const name of names ?? []) {
		const mod = modifierNamed(name) as AreaKeyMod;
		if (!mods.includes(mod)) { mods.push(mod); }
	}
	return mods;
}

interface Aim {
	area: DevArea;
	x: float32;
	y: float32;
	hit: VoidNode;
}

// A moved mouse or a turned wheel waiting for its frame is delivered first, as before a real button.
function gestureInTheWay(area: DevArea): DevActRefusal | null {
	if (!area.busy()) { area.drainMotion(); }
	return area.busy() ? refusal(DevRefusal.Busy, "a button is held or a gesture is open on this area; it is left alone") : null;
}

// A point of the node, its centre when none is named, where a pointer reaches the node itself and nothing over it.
function aimAt(scope: DevScope, ref: DevRef, point: ScopePoint | null = null): Result<Aim, DevActRefusal> {
	const aimed = target(scope, ref);
	if (!aimed.ok) { return Result.err(aimed.error); }
	const area = aimed.value;
	const vh = area.vh;
	const busy = gestureInTheWay(area);
	if (busy !== null) { return Result.err(busy as DevActRefusal); }
	const unproven = area.unproven(false);
	if (unproven !== null) { return Result.err(refusal(DevRefusal.Unsupported, unproven as string)); }
	if (vh.settle(ref.node) === null) { return Result.err(refusal(DevRefusal.Removed, "the node was removed")); }
	const d = vh.describe(ref.node);
	const x = point === null ? d.x + d.w / 2.0 : point.x;
	const y = point === null ? d.y + d.h / 2.0 : point.y;
	const hit = vh.hitAt(x, y);
	if (hit === null || !inside(vh, hit as VoidNode, ref.node)) {
		const at = hitRef(scope, vh, hit);
		const what = hit === null ? "no node" : at === null ? `<${(hit as VoidNode).tag}> outside the scope` : `<${(hit as VoidNode).tag}> inside the scope`;
		return Result.err(refusal(DevRefusal.Intercepted, `the point (${x}, ${y}) lands on ${what}`, at));
	}
	const foreign = area.foreignAt(scope.root, x, y);
	if (foreign !== null) { return Result.err(refusal(DevRefusal.Unsupported, foreign as string)); }
	return Result.ok({ area, x, y, hit: hit as VoidNode });
}

function aimPress(scope: DevScope, ref: DevRef, at: ScopePoint | null): Result<Aim, DevActRefusal> {
	const aimed = aimAt(scope, ref, at);
	if (!aimed.ok) { return aimed; }
	const loses = aimed.value.area.vh.focusHeldOutside(aimed.value.hit, scope.root);
	if (loses === null) { return aimed; }
	return Result.err(refusal(DevRefusal.Intercepted, `the press would take the focus <${(loses as VoidNode).tag}> outside the scope holds`));
}

export function scopeDown(scope: DevScope, ref: DevRef, options: ContactOptions = {}): Result<HeldContact, DevActRefusal> {
	return beginContact(scope, ref, options, LEFT);
}

function beginContact(scope: DevScope, ref: DevRef, options: ContactOptions, button: int32): Result<HeldContact, DevActRefusal> {
	const touch = options.touch === true;
	const mods = modSet(modsNamed(options.modifiers ?? null));
	const aimed = aimPress(scope, ref, options.at ?? null);
	if (!aimed.ok) { return Result.err(aimed.error); }
	const { area, x, y, hit } = aimed.value;
	endHover(area.vh, "scope");
	const down = stopped(runEdge(scope, area, (): EdgeStop | null => touch ? area.touch("began", x, y, null, mods) : area.pointer(x, y, true, button, mods)));
	if (down !== null) { return Result.err(withNote(down as DevActRefusal, cleanup(scope, area))); }
	const contact = new HeldContact(scope, ref, area, hit, x, y);
	contact.touch = touch;
	contact.button = button;
	contact.mods = mods;
	heldContacts.push(contact);
	const after = heldStep(contact, "the down");
	if (after !== null) { return Result.err(after as DevActRefusal); }
	return Result.ok(contact);
}

// `atMs` is the sample's event time, for a touch contact only: the velocity a fling starts with comes from those times,
// so a move spread over its own times flings under a held clock that stands still.
export function scopeMove(contact: HeldContact, x: float32, y: float32, atMs: float64 | null = null, modifiers: ScopeModifier[] | null = null): Result<void, DevActRefusal> {
	if (atMs !== null && !contact.touch) { return Result.err(refusal(DevRefusal.Unsupported, "the move: an event time is for a touch contact; a mouse contact's motion carries none")); }
	const before = heldStep(contact, "the move");
	if (before !== null) { return Result.err(before as DevActRefusal); }
	const area = contact.area;
	if (modifiers !== null) { contact.mods = modSet(modsNamed(modifiers)); }
	const moved = stopped(runEdge(contact.scope, area, (): EdgeStop | null =>
		contact.touch ? area.touch("moved", x, y, atMs, contact.mods) : area.move(x, y, contact.button, contact.mods)));
	if (moved !== null) {
		endContact(contact, "refused");
		return Result.err(withNote(moved as DevActRefusal, cleanup(contact.scope, area)));
	}
	contact.x = x;
	contact.y = y;
	if (atMs !== null) { contact.lastAt = atMs; }
	const after = heldStep(contact, "the move");
	if (after !== null) { return Result.err(after as DevActRefusal); }
	return Result.ok(undefined);
}

export function scopeUp(contact: HeldContact, modifiers: ScopeModifier[] | null = null): Result<void, DevActRefusal> {
	const before = heldStep(contact, "the up");
	if (before !== null) { return Result.err(before as DevActRefusal); }
	endContact(contact, "up");
	const area = contact.area;
	if (modifiers !== null) { contact.mods = modSet(modsNamed(modifiers)); }
	const up = stopped(runEdge(contact.scope, area, (): EdgeStop | null =>
		contact.touch ? area.touch("ended", contact.x, contact.y, contact.lastAt, contact.mods) : area.pointer(contact.x, contact.y, false, contact.button, contact.mods)));
	if (up !== null) { return Result.err(withNote(up as DevActRefusal, cleanup(contact.scope, area))); }
	return Result.ok(undefined);
}

export function scopeCancel(contact: HeldContact): Result<void, DevActRefusal> {
	if (!contact.open) { return Result.err(refusal(DevRefusal.Unsupported, `the cancel: the contact was already ${endedText(contact)}`)); }
	endContact(contact, "cancel");
	if (contact.touch) { stopped(runEdge(contact.scope, contact.area, (): EdgeStop | null => contact.area.touch("cancelled", contact.x, contact.y, contact.lastAt, contact.mods))); }
	const note = cleanup(contact.scope, contact.area);
	if (note !== "") { return Result.err(refusal(DevRefusal.HandlerFailed, note.slice(2))); }
	return Result.ok(undefined);
}

// The modifiers go down as keys before what they are held for and come up after it, also when it failed. With the focus
// outside the scope they would reach a view that is not the scope's, so no key is sent.
function withModifiers(scope: DevScope, area: DevArea, held: AreaKeyMod[], act: () => Result<void, DevActRefusal>): Result<void, DevActRefusal> {
	const focused = area.vh.focused();
	if (held.length === 0 || (focused !== null && !inside(area.vh, focused as VoidNode, scope.root))) { return act(); }
	const unproven = area.unproven(true);
	if (unproven !== null) { return Result.err(refusal(DevRefusal.Unsupported, unproven as string)); }
	let down = 0;
	let failed: DevActRefusal | null = null;
	while (down < held.length && failed === null) {
		failed = sendEdge(scope, area, modifierKey(held[down]), AreaKeyAction.Press, held.slice(0, down + 1));
		down += 1;
	}
	let done: Result<void, DevActRefusal> = failed === null ? act() : Result.err(failed as DevActRefusal);
	while (down > 0 && scope.area !== null && !scope.root.disposed) {
		down -= 1;
		const up = sendEdge(scope, area, modifierKey(held[down]), AreaKeyAction.Release, held.slice(0, down));
		if (up !== null && done.ok) { done = Result.err(up as DevActRefusal); }
	}
	return done;
}

export function scopePress(scope: DevScope, ref: DevRef, options: PressOptions = {}): Result<void, DevActRefusal> {
	const clicks = options.clicks ?? 1;
	const button: ScopeButton = options.button ?? "left";
	const touch = options.touch === true;
	if (clicks < 1 || clicks > 3) { return Result.err(refusal(DevRefusal.Unsupported, `a press is 1, 2 or 3 clicks, not ${clicks}`)); }
	if (touch && (clicks > 1 || button !== "left")) { return Result.err(refusal(DevRefusal.Unsupported, "a touch has no button and no count of clicks")); }
	if (clicks > 1 && button !== "left") { return Result.err(refusal(DevRefusal.Unsupported, `the ${button} button clicks once: only the left one's clicks are counted`)); }
	const once = (at: ScopePoint | null): Result<void, DevActRefusal> => {
		const down = beginContact(scope, ref, { touch, at, modifiers: options.modifiers }, (BUTTONS.indexOf(button) + 1) as int32);
		return down.ok ? scopeUp(down.value) : Result.err(down.error);
	};
	const held = touch ? [] : modsNamed(options.modifiers ?? null);
	if (held.length === 0 && clicks === 1) { return once(options.at ?? null); }
	const aimed = aimPress(scope, ref, options.at ?? null);
	if (!aimed.ok) { return Result.err(aimed.error); }
	const { area, x, y } = aimed.value;
	return withModifiers(scope, area, held, (): Result<void, DevActRefusal> => {
		for (let i = 0; i < clicks; i += 1) {
			const done = once({ x, y });
			if (!done.ok) { return done; }
		}
		return Result.ok(undefined);
	});
}

// Where a scripted pointer rests with no button down, until the next pointer event on the area: the person's own
// ("pointer") or another scoped operation's ("scope").
export type HoverEnd = "pointer" | "scope";

export class ScopeHover {
	vh: VoidHost;
	endedBy: HoverEnd | null = null;

	constructor(vh: VoidHost) { this.vh = vh; }
}

let hoverRests: ScopeHover[] = [];

export function endHover(vh: VoidHost, by: HoverEnd): void {
	if (hoverRests.length === 0) { return; }
	for (const rest of hoverRests) {
		if (rest.vh === vh) { rest.endedBy = by; }
	}
	hoverRests = hoverRests.filter((rest: ScopeHover): boolean => rest.vh !== vh);
}

export function scopeHover(scope: DevScope, ref: DevRef, at: ScopePoint | null = null): Result<ScopeHover, DevActRefusal> {
	const aimed = aimAt(scope, ref, at);
	if (!aimed.ok) { return Result.err(aimed.error); }
	const { area, x, y } = aimed.value;
	endHover(area.vh, "scope");
	const moved = stopped(runEdge(scope, area, (): EdgeStop | null => area.hover(x, y)));
	if (moved !== null) { return Result.err(moved as DevActRefusal); }
	const rest = new ScopeHover(area.vh);
	hoverRests.push(rest);
	return Result.ok(rest);
}

// A press is the down and the up; the halves let a host advance a held clock between them, and send `repeat` meanwhile.
export type KeyPhase = "press" | "down" | "repeat" | "up";

// A key as a keyboard would send it, at the node, which takes the focus first, or, with no node, at what has the focus in
// the scope, else at the scope's root. Its handlers end at the root, and it never goes back through the app as a real one may.
export function scopeKey(scope: DevScope, ref: DevRef | null, chord: string, phase: KeyPhase = "press"): Result<string | null, DevActRefusal> {
	const aimed = ref === null ? openArea(scope) : target(scope, ref as DevRef);
	if (!aimed.ok) { return Result.err(aimed.error); }
	const area = aimed.value;
	const vh = area.vh;
	const named = scriptedKey(chord);
	if (!named.ok) { return Result.err(refusal(DevRefusal.Unsupported, named.error)); }
	const busy = gestureInTheWay(area);
	if (busy !== null) { return Result.err(busy as DevActRefusal); }
	const unproven = area.unproven(true);
	if (unproven !== null) { return Result.err(refusal(DevRefusal.Unsupported, unproven as string)); }
	const focused = vh.focused();
	if (ref === null) {
		if (focused !== null && !inside(vh, focused as VoidNode, scope.root)) { return Result.err(refusal(DevRefusal.ForeignFocus, "a node outside the scope holds focus")); }
	} else if (focused !== (ref as DevRef).node) {
		const node = (ref as DevRef).node;
		if (!vh.takesFocus(node)) { return Result.err(refusal(DevRefusal.NotFocused, `<${node.tag}> takes no focus`)); }
		if (vh.focusHeldOutside(node, scope.root) !== null) { return Result.err(refusal(DevRefusal.ForeignFocus, "a field outside the scope holds focus")); }
		const given = stopped(runEdge(scope, area, (): EdgeStop | null => { vh.focus(node); return null; }));
		if (given !== null) { return Result.err(given as DevActRefusal); }
		if (vh.focused() !== node) { return Result.err(refusal(DevRefusal.NotFocused, "the target did not keep the focus", hitRef(scope, vh, vh.focused()))); }
	}
	scope.wrote = null;
	const sent = sendKey(scope, area, named.value, phase);
	return sent.ok ? Result.ok(scope.wrote) : Result.err(sent.error);
}

export function scopePaste(scope: DevScope, ref: DevRef | null, text: string): Result<void, DevActRefusal> {
	const platform = targetPlatform();
	const apple = platform === TargetPlatform.MacOS || platform === TargetPlatform.IOS;
	scope.given = text;
	const sent = scopeKey(scope, ref, apple ? "Meta+v" : "Control+v");
	scope.given = null;
	return sent.ok ? Result.ok(undefined) : Result.err(sent.error);
}

function sendEdge(scope: DevScope, area: DevArea, key: ScriptedKey, action: AreaKeyAction, mods: AreaKeyMod[]): DevActRefusal | null {
	if (scope.area === null || scope.root.disposed) { return refusal(DevRefusal.TargetGoneDuringPress, "the scope's root left during the key; what was still to come up was not sent"); }
	return stopped(runEdge(scope, area, (): EdgeStop | null => area.key(keyEvent(action, key, mods), key.code)));
}

function sendKey(scope: DevScope, area: DevArea, key: ScriptedKey, phase: KeyPhase): Result<void, DevActRefusal> {
	const edges: { action: AreaKeyAction; key: ScriptedKey; mods: AreaKeyMod[] }[] = [];
	const add = (action: AreaKeyAction, sent: ScriptedKey, mods: AreaKeyMod[]): void => { edges.push({ action, key: sent, mods }); };
	const during = key.own === null || key.held.includes(key.own as AreaKeyMod) ? key.held : [...key.held, key.own as AreaKeyMod];
	if (phase === "press" || phase === "down") {
		for (let i = 0; i < key.held.length; i += 1) { add(AreaKeyAction.Press, modifierKey(key.held[i]), key.held.slice(0, i + 1)); }
		add(AreaKeyAction.Press, key, during);
	}
	if (phase === "repeat") { add(AreaKeyAction.Repeat, key, during); }
	if (phase === "press" || phase === "up") {
		add(AreaKeyAction.Release, key, key.held);
		for (let i = key.held.length - 1; i >= 0; i -= 1) { add(AreaKeyAction.Release, modifierKey(key.held[i]), key.held.slice(0, i)); }
	}
	for (const edge of edges) {
		const sent = sendEdge(scope, area, edge.key, edge.action, edge.mods);
		if (sent !== null) { return Result.err(sent as DevActRefusal); }
	}
	return Result.ok(undefined);
}

export function scopeType(scope: DevScope, ref: DevRef, text: string): Result<void, DevActRefusal> {
	const aimed = target(scope, ref);
	if (!aimed.ok) { return Result.err(aimed.error); }
	const area = aimed.value;
	const busy = gestureInTheWay(area);
	if (busy !== null) { return Result.err(busy as DevActRefusal); }
	const unproven = area.unproven(true);
	if (unproven !== null) { return Result.err(refusal(DevRefusal.Unsupported, unproven as string)); }
	const focused = area.vh.focused();
	if (focused !== ref.node) {
		if (focused !== null && !inside(area.vh, focused as VoidNode, scope.root)) {
			return Result.err(refusal(DevRefusal.ForeignFocus, "a field outside the scope holds focus"));
		}
		return Result.err(refusal(DevRefusal.NotFocused, "the target does not hold focus", hitRef(scope, area.vh, focused)));
	}
	const typed = stopped(runEdge(scope, area, (): EdgeStop | null => area.text(text)));
	if (typed !== null) { return Result.err(typed as DevActRefusal); }
	return Result.ok(undefined);
}

// A wheel at the node's centre through the area's own wheel path, so whatever ScrollView or onWheel under the point
// takes it. dx and dy are logical pixels the content moves by, dy > 0 further down as DOM's scrollBy; the wheel the
// area sees carries Neon's sign, dy > 0 away from the user (src/render/event.ms).
function aimWheel(scope: DevScope, ref: DevRef, dx: float32, dy: float32, at: ScopePoint | null): Result<Aim, DevActRefusal> {
	const aimed = aimAt(scope, ref, at);
	if (!aimed.ok) { return aimed; }
	const vh = aimed.value.area.vh;
	const reach = vh.wheelReach(aimed.value.hit, scope.root, dx, -dy, DOM_DELTA_PIXEL);
	if (reach.scroller !== null && !inside(vh, reach.scroller as VoidNode, scope.root)) {
		return Result.err(refusal(DevRefusal.Intercepted, "the wheel would scroll a ScrollView outside the scope: nothing inside it can move that way"));
	}
	if (reach.scroller === null && !reach.heard) {
		return Result.err(refusal(DevRefusal.Unsupported, "nothing under the point scrolls that way or listens to the wheel"));
	}
	return aimed;
}

export function scopeScroll(scope: DevScope, ref: DevRef, dx: float32, dy: float32, options: WheelOptions = {}): Result<void, DevActRefusal> {
	const held = modsNamed(options.modifiers ?? null);
	const aimed = aimWheel(scope, ref, dx, dy, options.at ?? null);
	if (!aimed.ok) { return Result.err(aimed.error); }
	const { area, x, y } = aimed.value;
	return withModifiers(scope, area, held, (): Result<void, DevActRefusal> => {
		if (held.length > 0) {
			const still = aimWheel(scope, ref, dx, dy, { x, y });
			if (!still.ok) { return Result.err(still.error); }
		}
		endHover(area.vh, "scope");
		const moved = stopped(runEdge(scope, area, (): EdgeStop | null => area.wheel(x, y, dx, -dy, modSet(held))));
		return moved === null ? Result.ok(undefined) : Result.err(moved as DevActRefusal);
	});
}

export function scopeCapture(scope: DevScope, done: (shot: Result<ScopeFrame, DevActRefusal>) => void): Result<void, DevActRefusal> {
	const opened = openArea(scope);
	if (!opened.ok) { return Result.err(opened.error); }
	const area = opened.value;
	let shot: Result<ScopeFrame, DevActRefusal> = Result.err(refusal(DevRefusal.Unsupported, "the frame was not read"));
	area.capture({
		drawn: (f: AreaFrame): void => { shot = shotOf(scope, area, f); },
		committed: (): void => { done(shot); },
		dropped: (why: string): void => {
			closeScope(scope);
			done(Result.err(refusal(DevRefusal.ScopeClosed, why)));
		},
	});
	return Result.ok(undefined);
}

function readRefusalText(r: AreaReadRefusal): string {
	return match (r) {
		AreaReadRefusal.OutsideDrawn => "outside the frame's drawn callback",
		AreaReadRefusal.WrongSize => "the buffer is not the rectangle's size",
		AreaReadRefusal.ReadFailed => "the GPU readback failed",
		AreaReadRefusal.Unsupported => "this target has no in-frame readback yet (Void doorReadFrame)",
	};
}

function shotOf(scope: DevScope, area: DevArea, f: AreaFrame): Result<ScopeFrame, DevActRefusal> {
	if (scope.area !== area || scope.root.disposed) { return Result.err(refusal(DevRefusal.ScopeClosed, "the scope was closed or its root removed before the frame was drawn")); }
	const d = area.vh.describe(scope.root);
	const x0 = Math.max(0, Math.floor(d.x * f.scale)) as int32;
	const y0 = Math.max(0, Math.floor(d.y * f.scale)) as int32;
	const x1 = Math.min(f.pixelWidth, Math.ceil((d.x + d.w) * f.scale)) as int32;
	const y1 = Math.min(f.pixelHeight, Math.ceil((d.y + d.h) * f.scale)) as int32;
	if (x1 <= x0 || y1 <= y0) { return Result.err(refusal(DevRefusal.NotLaidOut, `the scope's root covers no pixel of frame ${f.frame}`)); }
	const width = x1 - x0;
	const height = y1 - y0;
	let rgba: Vec<uint8> = new Array(width * height * 4);
	const refused = area.read(x0, y0, width, height, rgba);
	if (refused !== null) { return Result.err(refusal(DevRefusal.Unsupported, `reading frame ${f.frame} back was refused: ${readRefusalText(refused as AreaReadRefusal)}`)); }
	return Result.ok({ frame: f.frame, scale: f.scale, x: x0, y: y0, width, height, rgba });
}
