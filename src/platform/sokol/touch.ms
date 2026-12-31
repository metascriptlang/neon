import { AreaKeyMod, AreaPointerDevice, AreaPointerEvent, AreaPointerKind } from "../../render/voidAreaHandle";
import { WindowArea, deliverFingerTouch, deliverGesturePointer, deliverPointer, deliverRawPointer, setScriptedTouch } from "../void/windowHost";
import { TouchPhase as FingerPhase } from "../../render/responder";
import { DOM_DELTA_PIXEL } from "../../render/event";
import { TouchStep } from "../../devtools/scope";
import { AppEventType, AppTouch } from "../../../../void/src/host/window";
import { requestFrame, requestInputFrame, cancelFrame, frameNow } from "../../animation/frame";
import { NodeClock, nodeClockOf } from "../../render/voidClock";
import { HostNode } from "../../render/hostTypes";
import { VoidNode } from "../void/host";
import { VoidScrollContext } from "../void/scrollContext";
import { ScrollPosition } from "../../scroll/position";
import { HoldScrollActivity, ScrollDragController, PointerDeviceKind } from "../../scroll/activity";
import { TargetPlatform, targetPlatform } from "../../scroll/platform";
import { PolynomialFit, solveLeastSquares } from "../../scroll/lsqSolver";

// Flutter's touch gestures (gestures/constants.dart, monodrag.dart) and its iOS and macOS fling velocity trackers
// (velocity_tracker.dart). Change a value there first, then here.
const TOUCH_SLOP = 18.0;
const PRESS_TIMEOUT_MS = 100.0;
const LONG_PRESS_MS = 500.0;
const FLING_SAMPLES: int32 = 20;
const POINTER_STOPPED_MS = 40.0;

const HORIZON_MS = 100.0;
const MIN_SAMPLE_SIZE: int32 = 3;

struct Offset {
	x: float64;
	y: float64;
}

struct VelocityEstimate {
	velocity: Offset;
	offset: Offset;
}

function wrapSample(i: int32): int32 {
	return ((i % FLING_SAMPLES) + FLING_SAMPLES) % FLING_SAMPLES;
}

class FlingTracker {
	times: float64[] = [];
	points: Offset[] = [];
	filled: boolean[] = [];
	index: int32 = 0;
	last: float64 = 0.0;

	constructor() {
		for (let i = 0; i < FLING_SAMPLES; i += 1) {
			this.times.push(0.0);
			this.points.push({ x: 0.0, y: 0.0 });
			this.filled.push(false);
		}
	}

	add(time: float64, at: Offset): void {
		this.last = time;
		this.index = wrapSample(this.index + 1);
		this.times[this.index] = time;
		this.points[this.index] = at;
		this.filled[this.index] = true;
	}

	velocityAt(back: int32): Offset {
		const end = wrapSample(this.index + back);
		const start = wrapSample(this.index + back - 1);
		if (!this.filled[end] || !this.filled[start]) { return { x: 0.0, y: 0.0 }; }
		const dt = this.times[end] - this.times[start];
		if (dt <= 0.0) { return { x: 0.0, y: 0.0 }; }
		return {
			x: (this.points[end].x - this.points[start].x) * 1000.0 / dt,
			y: (this.points[end].y - this.points[start].y) * 1000.0 / dt,
		};
	}

	// ScrollBehavior.velocityTrackerBuilder (widgets/scroll_configuration.dart:213): iOS and macOS weigh the last sample
	// velocities, every other platform fits a least-squares quadratic.
	estimate(now: float64): VelocityEstimate {
		if (now - this.last > POINTER_STOPPED_MS) {
			return { velocity: { x: 0.0, y: 0.0 }, offset: { x: 0.0, y: 0.0 } };
		}
		const platform = targetPlatform();
		if (platform === TargetPlatform.IOS) { return this.weighted(0.6, 0.35, 0.05); }
		if (platform === TargetPlatform.MacOS) { return this.weighted(0.15, 0.65, 0.2); }
		return this.leastSquares();
	}

	// VelocityTracker.getVelocityEstimate (gestures/velocity_tracker.dart): the samples of the last 100 ms with no gap over
	// 40 ms, newest first, fit by a quadratic in time whose slope is the velocity.
	leastSquares(): VelocityEstimate {
		const xs: float64[] = [];
		const ys: float64[] = [];
		const ws: float64[] = [];
		const ts: float64[] = [];
		let index = this.index;
		if (!this.filled[index]) { return { velocity: { x: 0.0, y: 0.0 }, offset: { x: 0.0, y: 0.0 } }; }
		const newestTime = this.times[index];
		const newest = this.points[index];
		let previousTime = newestTime;
		let oldest = newest;
		let count: int32 = 0;
		while (count < FLING_SAMPLES) {
			if (!this.filled[index]) { break; }
			const age = newestTime - this.times[index];
			const delta = Math.abs(this.times[index] - previousTime);
			previousTime = this.times[index];
			if (age > HORIZON_MS || delta > POINTER_STOPPED_MS) { break; }
			oldest = this.points[index];
			xs.push(this.points[index].x);
			ys.push(this.points[index].y);
			ws.push(1.0);
			ts.push(-age);
			index = wrapSample(index - 1);
			count += 1;
		}
		const offset: Offset = { x: newest.x - oldest.x, y: newest.y - oldest.y };
		if (count >= MIN_SAMPLE_SIZE) {
			const xFit = solveLeastSquares(ts, xs, ws, 2 as int32);
			const yFit = solveLeastSquares(ts, ys, ws, 2 as int32);
			if (xFit !== null && yFit !== null) {
				return { velocity: { x: (xFit as PolynomialFit).coefficients[1] * 1000.0, y: (yFit as PolynomialFit).coefficients[1] * 1000.0 }, offset };
			}
		}
		return { velocity: { x: 0.0, y: 0.0 }, offset };
	}

	weighted(old: float64, mid: float64, newer: float64): VelocityEstimate {
		const a = this.velocityAt(-2 as int32);
		const b = this.velocityAt(-1 as int32);
		const c = this.velocityAt(0 as int32);
		let oldest = this.index;
		for (let i = 1; i <= FLING_SAMPLES; i += 1) {
			const at = wrapSample(this.index + i);
			if (this.filled[at]) {
				oldest = at;
				break;
			}
		}
		return {
			velocity: { x: a.x * old + b.x * mid + c.x * newer, y: a.y * old + b.y * mid + c.y * newer },
			offset: { x: this.points[this.index].x - this.points[oldest].x, y: this.points[this.index].y - this.points[oldest].y },
		};
	}
}

class Finger {
	id: int64;
	pixelX: float64;
	pixelY: float64;
	tracker: FlingTracker = new FlingTracker();

	constructor(id: int64, pixelX: float64, pixelY: float64) {
		this.id = id;
		this.pixelX = pixelX;
		this.pixelY = pixelY;
	}
}

enum TouchPhase {
	Idle,
	Pending,
	Pressing,
	Panning,
	Spent,
}

const SCRIPTED_TOUCH: int64 = -7 as int64;

// A Void scroller the touch began over, as Flutter's Scrollable sees it through its drag recognizer: held at the down
// (Scrollable _handleDragDown), dragged once its axis wins the slop, cancelled when another gesture wins.
class Candidate {
	node: VoidNode;
	position: ScrollPosition;
	horizontal: boolean;
	hold: HoldScrollActivity | null = null;

	constructor(node: VoidNode, position: ScrollPosition, horizontal: boolean) {
		this.node = node;
		this.position = position;
		this.horizontal = horizontal;
	}
}

enum TrackpadMode {
	Idle,
	Pending,
	Dragging,
	Wheel,
}

export enum TrackpadPhase {
	Began,
	Changed,
	Ended,
}

export class TouchGesture {
	area: WindowArea;
	trackpad: TrackpadMode = TrackpadMode.Idle;
	padCandidates: Candidate[] = [];
	padDragged: Candidate | null = null;
	padDrag: ScrollDragController | null = null;
	padMovedX: float64 = 0.0;
	padMovedY: float64 = 0.0;
	padTracker: FlingTracker = new FlingTracker();
	phase: TouchPhase = TouchPhase.Idle;
	fingers: Finger[] = [];
	primary: int64 = 0 as int64;
	tapAlive: boolean = false;
	pressedIn: boolean = false;
	rawAlive: boolean = false;
	treeAlive: boolean = false;
	rawMove: AreaPointerEvent | null = null;
	rawFrame: int32 = -1;
	originX: float64 = 0.0;
	originY: float64 = 0.0;
	downAt: float64 = 0.0;
	movedX: float64 = 0.0;
	movedY: float64 = 0.0;
	mods: BitSet<AreaKeyMod> = 0 as BitSet<AreaKeyMod>;
	deadline: int32 = -1;
	candidates: Candidate[] = [];
	dragged: Candidate | null = null;
	drag: ScrollDragController | null = null;
	clock: NodeClock | null = null;

	constructor(area: WindowArea) {
		this.area = area;
		setScriptedTouch(area, (phase: TouchStep, x: float32, y: float32, at: float64 | null, mods: BitSet<AreaKeyMod>): void => {
			this.mods = mods;
			this.scripted(phase, x, y, at);
		});
	}

	// A dev scope's touch contact, in logical points, at an explicit event time when the caller gives one: a held clock
	// stands still while a move spreads its samples over their own times, as Exact's `tap move … over` does.
	scripted(phase: TouchStep, x: float32, y: float32, at: float64 | null): void {
		const scale = this.area.scale as float64;
		const t: AppTouch = { id: SCRIPTED_TOUCH, x: ((x as float64) * scale) as float32, y: ((y as float64) * scale) as float32, changed: true };
		if (phase === "began") { this.began(t, at); return; }
		if (phase === "moved") { this.moved([t], at); return; }
		this.ended(t, phase === "cancelled", at);
	}

	deliver(type: AppEventType, touches: AppTouch[], mods: BitSet<AreaKeyMod>): void {
		this.mods = mods;
		match (type) {
			AppEventType.TouchesBegan => {
				for (const t of touches) {
					if (t.changed) { this.began(t); }
				}
			},
			AppEventType.TouchesMoved => { this.moved(touches); },
			AppEventType.TouchesEnded | AppEventType.TouchesCancelled => {
				for (const t of touches) {
					if (t.changed) { this.ended(t, type === AppEventType.TouchesCancelled); }
				}
			},
			_ => { throw new Error(`sokol touch: ${type.toString()} is not a touch event`); },
		}
	}

	now(): float64 {
		const clock = this.clock;
		return clock !== null ? (clock as NodeClock).now() as float64 : frameNow() as float64;
	}

	pathAt(pixelX: float64, pixelY: float64): VoidNode[] {
		const at = this.logical(pixelX, pixelY);
		const vh = this.area.vh;
		const path: VoidNode[] = [];
		let n = vh.hitAt(at.x as float32, at.y as float32);
		while (n !== null) {
			path.push(n as VoidNode);
			n = vh.tree.parentOf(n as VoidNode);
		}
		return path;
	}

	logical(pixelX: float64, pixelY: float64): Offset {
		const scale = this.area.scale as float64;
		return { x: pixelX / scale, y: pixelY / scale };
	}

	finger(id: int64, what: string): Finger {
		for (const f of this.fingers) {
			if (f.id === id) { return f; }
		}
		throw new Error(`sokol touch: touch ${id} ${what} but never began`);
	}

	// The hit test at the down decides, as Flutter's does: a scroller that ignores the pointer (its touch drag or
	// ballistic is running) keeps the touch from its content, so that touch is no tap; every scroller under it holds.
	began(t: AppTouch, at: float64 | null = null): void {
		for (const f of this.fingers) {
			if (f.id === t.id) { throw new Error(`sokol touch: touch ${t.id} began twice`); }
		}
		const path = this.phase === TouchPhase.Idle ? this.pathAt(t.x as float64, t.y as float64) : [];
		if (this.phase === TouchPhase.Idle) {
			this.clock = nodeClockOf(path.map((n: VoidNode): HostNode => n as unknown as HostNode));
		}
		const now = at ?? this.now();
		const f = new Finger(t.id, t.x as float64, t.y as float64);
		f.tracker.add(now, this.logical(f.pixelX, f.pixelY));
		this.fingers.push(f);
		if (this.phase !== TouchPhase.Idle) { return; }
		let ignored = false;
		this.candidates = [];
		for (const n of path) {
			const context = n.scroll;
			const position = n.position;
			if (context === null || position === null) { continue; }
			if ((context as VoidScrollContext).ignoringPointer) { ignored = true; }
			if ((context as VoidScrollContext).canDrag) {
				this.candidates.push(new Candidate(n, position as ScrollPosition, (context as VoidScrollContext).horizontal));
			}
		}
		const landed = this.logical(f.pixelX, f.pixelY);
		const kept = !ignored && this.area.vh.layerKeepsFinger(landed.x as float32, landed.y as float32);
		if (kept) { this.candidates = []; }
		for (const c of this.candidates) { c.hold = c.position.hold(null); }
		this.phase = kept ? TouchPhase.Pressing : TouchPhase.Pending;
		this.primary = f.id;
		this.tapAlive = !ignored && !kept;
		this.pressedIn = false;
		this.originX = f.pixelX;
		this.originY = f.pixelY;
		this.downAt = now;
		this.movedX = 0.0;
		this.movedY = 0.0;
		if (this.tapAlive) { this.watchDeadline(); }
		this.rawAlive = !ignored;
		this.treeAlive = !ignored;
		if (this.rawAlive) {
			deliverRawPointer(this.area, this.event(AreaPointerKind.Button, f.pixelX, f.pixelY, true, 0.0, 0.0));
			this.tellTree(FingerPhase.Start, f.pixelX, f.pixelY);
		}
		if (kept) { this.pointer(AreaPointerKind.Button, f.pixelX, f.pixelY, true, 0.0, 0.0); }
	}

	moved(touches: AppTouch[], at: float64 | null = null): void {
		const now = at ?? this.now();
		const count = this.fingers.length as float64;
		let panX = 0.0;
		let panY = 0.0;
		for (const t of touches) {
			if (!t.changed) { continue; }
			const f = this.finger(t.id, "moved");
			const dx = (t.x as float64) - f.pixelX;
			const dy = (t.y as float64) - f.pixelY;
			f.pixelX = t.x as float64;
			f.pixelY = t.y as float64;
			f.tracker.add(now, this.logical(f.pixelX, f.pixelY));
			if (this.rawAlive && f.id === this.primary) { this.queueRawMove(f, dx, dy); }
			const step = this.logical(dx, dy);
			match (this.phase) {
				TouchPhase.Pending => {
					panX += step.x;
					panY += step.y;
					const from = this.logical(f.pixelX - this.originX, f.pixelY - this.originY);
					if (this.tapAlive && f.id === this.primary && Math.sqrt(from.x * from.x + from.y * from.y) > TOUCH_SLOP) {
						this.dropTap();
						this.cancelPressIn();
					}
				},
				TouchPhase.Pressing => {
					if (f.id === this.primary) { this.pointer(AreaPointerKind.Motion, f.pixelX, f.pixelY, false, dx, dy); }
				},
				TouchPhase.Panning => {
					panX += step.x;
					panY += step.y;
				},
				TouchPhase.Spent => {},
				TouchPhase.Idle => { throw new Error(`sokol touch: touch ${t.id} moved while no touch was down`); },
			}
		}
		if (this.phase === TouchPhase.Pending) {
			this.movedX += panX / count;
			this.movedY += panY / count;
			this.lockAxis(now);
			return;
		}
		const c = this.dragged;
		const d = this.drag;
		if (this.phase === TouchPhase.Panning && c !== null && d !== null) {
			const delta = (c as Candidate).horizontal ? panX / count : panY / count;
			(d as ScrollDragController).update({ sourceTimeStamp: now, primaryDelta: delta, primaryVelocity: 0.0, kind: PointerDeviceKind.Touch });
		}
	}

	// Flutter's vertical and horizontal drag recognizers each accept once the touch moved past the slop along their own
	// axis; the first to accept wins the arena, the innermost scroller of that axis drags, and every other one lets go.
	lockAxis(now: float64): void {
		const vertical = Math.abs(this.movedY) > TOUCH_SLOP;
		const horizontal = Math.abs(this.movedX) > TOUCH_SLOP;
		if (!vertical && !horizontal) { return; }
		let winner: Candidate | null = null;
		for (const c of this.candidates) {
			if (((c.horizontal && horizontal) || (!c.horizontal && vertical)) && !this.blocked(c)) {
				winner = c;
				break;
			}
		}
		if (winner === null) { return; }
		this.cancelTree();
		this.dropTap();
		this.cancelPressIn();
		this.phase = TouchPhase.Panning;
		this.dragged = winner;
		for (const c of this.candidates) {
			if (c !== winner) { this.letGo(c); }
		}
		this.drag = (winner as Candidate).position.drag({ sourceTimeStamp: now, primaryDelta: 0.0, primaryVelocity: 0.0, kind: PointerDeviceKind.Touch }, null);
	}

	// RN's JSResponderHandler: while a responder granted with a block holds the touch, no scroller around it takes it.
	blocked(c: Candidate): boolean {
		const vh = this.area.vh;
		let n = vh.scrollBlocker();
		while (n !== null) {
			if (n === c.node) { return true; }
			n = vh.tree.parentOf(n as VoidNode);
		}
		return false;
	}

	tellTree(phase: FingerPhase, pixelX: float64, pixelY: float64): void {
		if (this.treeAlive) { deliverFingerTouch(this.area, phase, pixelX, pixelY, this.mods); }
	}

	// A scroller that wins the touch takes it from the content, which hears a cancel (JSTouchDispatcher.kt
	// onChildStartedNativeGesture @693e9628e8c).
	cancelTree(): void {
		if (!this.treeAlive) { return; }
		const f = this.finger(this.primary, "was taken by a scroller");
		this.endTree(FingerPhase.Cancel, f.pixelX, f.pixelY);
	}

	endTree(phase: FingerPhase, pixelX: float64, pixelY: float64): void {
		this.tellTree(phase, pixelX, pixelY);
		this.treeAlive = false;
	}

	letGo(c: Candidate): void {
		const h = c.hold;
		c.hold = null;
		if (h !== null && c.position.activity === h) { (h as HoldScrollActivity).cancel(); }
	}

	letGoAll(): void {
		for (const c of this.candidates) { this.letGo(c); }
		this.candidates = [];
	}

	// Flutter's DragGestureRecognizer._checkEnd: a fling when the release is fast and far enough along the axis, its
	// velocity clamped by the scroller's physics; the drag controller then starts the ballistic.
	endDrag(f: Finger, now: float64): void {
		const c = this.dragged as Candidate;
		const d = this.drag as ScrollDragController;
		const e = f.tracker.estimate(now);
		const physics = c.position.physics;
		const v = c.horizontal ? e.velocity.x : e.velocity.y;
		const travelled = c.horizontal ? e.offset.x : e.offset.y;
		const fling = Math.abs(v) > physics.minFlingVelocity() && Math.abs(travelled) > physics.minFlingDistance();
		const max = physics.maxFlingVelocity();
		const primaryVelocity = fling ? Math.min(Math.max(v, -max), max) : 0.0;
		this.dragged = null;
		this.drag = null;
		this.candidates = [];
		d.end({ sourceTimeStamp: now, primaryDelta: 0.0, primaryVelocity, kind: PointerDeviceKind.Touch });
	}

	ended(t: AppTouch, cancelled: boolean, at: float64 | null = null): void {
		const f = this.finger(t.id, cancelled ? "was cancelled" : "ended");
		this.fingers.splice(this.fingers.indexOf(f), 1);
		const x = t.x as float64;
		const y = t.y as float64;
		const last = this.fingers.length === 0;
		if (this.rawAlive && f.id === this.primary) {
			this.sendRawMove();
			this.rawAlive = false;
			deliverRawPointer(this.area, this.event(cancelled ? AreaPointerKind.Leave : AreaPointerKind.Button, x, y, false, 0.0, 0.0));
			if (this.phase === TouchPhase.Idle) { return; }
		}
		if (cancelled && f.id === this.primary) { this.endTree(FingerPhase.Cancel, x, y); }
		this.settle(f, last, cancelled, x, y, at);
		if (f.id === this.primary) { this.endTree(FingerPhase.End, x, y); }
	}

	// The press a lift makes goes out before the lift itself: what onPress then puts under the finger gets no press.
	settle(f: Finger, last: boolean, cancelled: boolean, x: float64, y: float64, at: float64 | null): void {
		match (this.phase) {
			TouchPhase.Pending => {
				if (this.tapAlive && f.id === this.primary) {
					this.dropTap();
					if (cancelled) {
						this.cancelPressIn();
					} else {
						if (!this.pressedIn) { this.pointer(AreaPointerKind.Button, this.originX, this.originY, true, 0.0, 0.0); }
						this.pressedIn = false;
						this.pointer(AreaPointerKind.Button, x, y, false, 0.0, 0.0);
					}
				}
				if (last) {
					this.letGoAll();
					this.phase = TouchPhase.Idle;
				}
			},
			TouchPhase.Pressing => {
				if (f.id === this.primary) {
					this.pointer(AreaPointerKind.Button, x, y, false, 0.0, 0.0);
					this.phase = last ? TouchPhase.Idle : TouchPhase.Spent;
				}
			},
			TouchPhase.Panning => {
				if (last) {
					this.phase = TouchPhase.Idle;
					if (cancelled) { this.cancelDrag(); } else { this.endDrag(f, at ?? this.now()); }
				}
			},
			TouchPhase.Spent => {
				if (last) { this.phase = TouchPhase.Idle; }
			},
			TouchPhase.Idle => { throw new Error(`sokol touch: touch ${f.id} ended while no touch was down`); },
		}
	}

	// Godot's accumulated input: a frame's moves reach the area as one, at the last position with their travel summed
	// (core/input/input.cpp parse_input_event, InputEventScreenDrag::accumulate).
	queueRawMove(f: Finger, dx: float64, dy: float64): void {
		const held = this.rawMove;
		this.rawMove = this.event(AreaPointerKind.Motion, f.pixelX, f.pixelY, false, (held?.dx ?? 0.0) + dx, (held?.dy ?? 0.0) + dy);
		if (held === null) { this.rawFrame = requestInputFrame((time: number): void => { this.sendRawMove(); }); }
	}

	sendRawMove(): void {
		const e = this.rawMove;
		if (e === null) { return; }
		this.dropRawMove();
		deliverRawPointer(this.area, e as AreaPointerEvent);
		this.tellTree(FingerPhase.Move, e.pixelX, e.pixelY);
	}

	dropRawMove(): void {
		this.rawMove = null;
		if (this.rawFrame >= 0) { cancelFrame(this.rawFrame); }
		this.rawFrame = -1;
	}

	cancelDrag(): void {
		const d = this.drag;
		this.drag = null;
		this.dragged = null;
		this.candidates = [];
		if (d !== null) { (d as ScrollDragController).cancel(); }
	}

	dropTap(): void {
		this.tapAlive = false;
		if (this.deadline >= 0) { cancelFrame(this.deadline); }
		this.deadline = -1;
	}

	// A touch that dies by moving after its press-in reaches the area as a leave, which cancels the press with no click,
	// as Flutter's tap recognizer calls onTapCancel once a drag wins the arena.
	cancelPressIn(): void {
		if (!this.pressedIn) { return; }
		this.pressedIn = false;
		this.pointer(AreaPointerKind.Leave, this.originX, this.originY, false, 0.0, 0.0);
	}

	// Flutter's tap recognizer presses in at kPressTimeout and stays in the arena, so a drag can still win; at
	// kLongPressTimeout the long press wins and every scroller lets go.
	watchDeadline(): void {
		const pressIn = this.downAt + PRESS_TIMEOUT_MS;
		const due = this.downAt + LONG_PRESS_MS;
		const wait = (time: number): void => {
			this.deadline = -1;
			if (this.phase !== TouchPhase.Pending || !this.tapAlive) { return; }
			const now = this.now();
			if (!this.pressedIn && now >= pressIn) {
				this.pressedIn = true;
				this.pointer(AreaPointerKind.Button, this.originX, this.originY, true, 0.0, 0.0);
			}
			if (now < due) {
				this.deadline = requestFrame(wait);
				return;
			}
			this.tapAlive = false;
			this.pressedIn = false;
			this.phase = TouchPhase.Pressing;
			this.letGoAll();
		};
		this.deadline = requestFrame(wait);
	}

	stop(): void {
		this.dropTap();
		this.dropRawMove();
		this.rawAlive = false;
		this.treeAlive = false;
		this.cancelDrag();
		this.letGoAll();
		const pad = this.padDrag;
		this.padDrag = null;
		this.padDragged = null;
		if (pad !== null) { (pad as ScrollDragController).cancel(); }
		for (const c of this.padCandidates) { this.letGo(c); }
		this.padCandidates = [];
		this.trackpad = TrackpadMode.Idle;
		this.fingers = [];
		this.phase = TouchPhase.Idle;
	}

	// A macOS trackpad's scroll gesture, as Flutter's engine makes it a pan-zoom (FlutterViewController.mm:606 @f101991):
	// Began starts it, Changed moves it, Ended or Cancelled ends it, and the momentum events that follow are dropped
	// because the ballistic owns momentum. Over a ScrollView it is that scroller's drag, kind trackpad; over none it stays
	// the wheel it was, momentum included, so a 3D scene or an onWheel listener still hears it.
	trackpadScroll(phase: TrackpadPhase, momentum: boolean, pixelX: float64, pixelY: float64, dx: float64, dy: float64, mods: BitSet<AreaKeyMod>): void {
		const now = this.now();
		if (momentum) {
			if (this.trackpad === TrackpadMode.Wheel) { this.passWheel(pixelX, pixelY, dx, dy, mods); }
			return;
		}
		if (phase === TrackpadPhase.Began) {
			if (this.trackpad === TrackpadMode.Pending || this.trackpad === TrackpadMode.Dragging) { return; }
			this.padCandidates = [];
			for (const n of this.pathAt(pixelX, pixelY)) {
				const context = n.scroll;
				const position = n.position;
				if (context === null || position === null || !(context as VoidScrollContext).canDrag) { continue; }
				this.padCandidates.push(new Candidate(n, position as ScrollPosition, (context as VoidScrollContext).horizontal));
			}
			if (this.padCandidates.length === 0) {
				this.trackpad = TrackpadMode.Wheel;
				return;
			}
			for (const c of this.padCandidates) { c.hold = c.position.hold(null); }
			this.trackpad = TrackpadMode.Pending;
			this.padMovedX = 0.0;
			this.padMovedY = 0.0;
			this.padTracker = new FlingTracker();
			this.padTracker.add(now, { x: 0.0, y: 0.0 });
			return;
		}
		if (this.trackpad === TrackpadMode.Wheel) {
			if (phase === TrackpadPhase.Changed) { this.passWheel(pixelX, pixelY, dx, dy, mods); }
			return;
		}
		if (this.trackpad === TrackpadMode.Idle) {
			if (phase === TrackpadPhase.Ended) { return; }
			this.trackpadScroll(TrackpadPhase.Began, false, pixelX, pixelY, 0.0, 0.0, mods);
			this.trackpadScroll(phase, false, pixelX, pixelY, dx, dy, mods);
			return;
		}
		const scale = this.area.scale as float64;
		const panX = -dx / scale;
		const panY = dy / scale;
		if (phase === TrackpadPhase.Changed) {
			this.padMovedX += panX;
			this.padMovedY += panY;
			this.padTracker.add(now, { x: this.padMovedX, y: this.padMovedY });
			if (this.trackpad === TrackpadMode.Pending) {
				this.padLock(now);
				return;
			}
			const c = this.padDragged as Candidate;
			(this.padDrag as ScrollDragController).update({
				sourceTimeStamp: now, primaryDelta: c.horizontal ? panX : panY, primaryVelocity: 0.0, kind: PointerDeviceKind.Trackpad,
			});
			return;
		}
		if (this.trackpad === TrackpadMode.Pending) {
			for (const c of this.padCandidates) { this.letGo(c); }
			this.padCandidates = [];
			this.trackpad = TrackpadMode.Idle;
			return;
		}
		const c = this.padDragged as Candidate;
		const d = this.padDrag as ScrollDragController;
		const e = this.padTracker.estimate(now);
		const physics = c.position.physics;
		const v = c.horizontal ? e.velocity.x : e.velocity.y;
		const travelled = c.horizontal ? e.offset.x : e.offset.y;
		const fling = Math.abs(v) > physics.minFlingVelocity() && Math.abs(travelled) > physics.minFlingDistance();
		const max = physics.maxFlingVelocity();
		this.padDragged = null;
		this.padDrag = null;
		this.padCandidates = [];
		this.trackpad = TrackpadMode.Idle;
		d.end({ sourceTimeStamp: now, primaryDelta: 0.0, primaryVelocity: fling ? Math.min(Math.max(v, -max), max) : 0.0, kind: PointerDeviceKind.Trackpad });
	}

	padLock(now: float64): void {
		const vertical = Math.abs(this.padMovedY) > TOUCH_SLOP;
		const horizontal = Math.abs(this.padMovedX) > TOUCH_SLOP;
		if (!vertical && !horizontal) { return; }
		let winner: Candidate | null = null;
		for (const c of this.padCandidates) {
			if ((c.horizontal && horizontal) || (!c.horizontal && vertical)) {
				winner = c;
				break;
			}
		}
		if (winner === null) { return; }
		for (const c of this.padCandidates) {
			if (c !== winner) { this.letGo(c); }
		}
		this.trackpad = TrackpadMode.Dragging;
		this.padDragged = winner;
		this.padDrag = (winner as Candidate).position.drag({ sourceTimeStamp: now, primaryDelta: 0.0, primaryVelocity: 0.0, kind: PointerDeviceKind.Trackpad }, null);
	}

	passWheel(pixelX: float64, pixelY: float64, dx: float64, dy: float64, mods: BitSet<AreaKeyMod>): void {
		deliverPointer(this.area, {
			kind: AreaPointerKind.Wheel, pixelX, pixelY, button: 0 as int32, pressed: false, dx, dy, deltaMode: DOM_DELTA_PIXEL, mods,
		});
	}

	pointer(kind: AreaPointerKind, pixelX: float64, pixelY: float64, pressed: boolean, dx: float64, dy: float64): void {
		deliverGesturePointer(this.area, this.event(kind, pixelX, pixelY, pressed, dx, dy));
	}

	event(kind: AreaPointerKind, pixelX: float64, pixelY: float64, pressed: boolean, dx: float64, dy: float64): AreaPointerEvent {
		return {
			kind,
			pixelX,
			pixelY,
			button: kind === AreaPointerKind.Button ? 1 as int32 : 0 as int32,
			pressed,
			dx,
			dy,
			mods: this.mods,
			device: AreaPointerDevice.Touch,
		};
	}
}
