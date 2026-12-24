import { unboxFloat, boxVoid, implementRoutine, hostPromise, hostPromiseValue, resolveHostPromise, HostPromise, RaiserValue, HostCall } from "msc/embed/index";
import {
	GuestProgram, openGuest, loadGuest, callGuest, hostValue, boxFloat,
	holdGuestClock, advanceGuestClock, releaseGuestClock, guestClockOf, refreshSavedGuest, landGuest, readGuest,
	openSlot, closeSlot,
} from "../../src/platform/raiser/native";
import { WindowArea, windowHost, windowNode, deliverResize } from "../../src/platform/void/windowHost";
import { sokolInput } from "../../src/platform/sokol/input";
import { VoidNode } from "../../src/platform/void/host";
import { render, mockHost, mockNode, fireEventWith } from "../../src/render/host";
import { neonEvent } from "../../src/render/event";
import { HostNode } from "../../src/render/hostTypes";
import { element } from "../../src/macros/ui/element";
import { Void } from "../../src/components/primitives";
import { useManualFrames, setFrameDriver, frameNow, wallClockWake } from "../../src/animation/frame";
import { motionSettle } from "../../src/motion/settle";
import { NodeRef } from "../../../void/src/void2d/node";
import { addFont } from "../../../void/src/void2d/font";

const FIXTURE = "tests/platform/raiser/clock.ms";
const errors: string[] = [];
const asked: HostPromise[] = [];
let turns: int32 = 0;

extern function msRunOnce(timeoutMs: int32): boolean from "msRunOnce";

function turnFor(ms: number): void {
	const until = performance.now() + ms;
	while (performance.now() < until) { msRunOnce(1); }
}

function load(): GuestProgram {
	const made = openGuest({ projectRoot: "." });
	if (!made.ok) { throw new Error(made.error); }
	const p = made.value;
	implementRoutine(p.interp, "clockTest.ask", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		const promise = hostPromise(call);
		asked.push(promise);
		return hostPromiseValue(promise);
	});
	implementRoutine(p.interp, "clockTest.turn", (call: HostCall, a: RaiserValue[]): RaiserValue => {
		turns += 1;
		turnFor(30);
		return boxVoid();
	});
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, FIXTURE);
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return p;
}

const programs: GuestProgram[] = [];

function shared(index: int32): GuestProgram {
	while (programs.length <= index) { programs.push(load()); }
	const p = programs[index];
	releaseGuestClock(p);
	const cleared = callGuest(p, "reset", []);
	if (!cleared.ok) { throw new Error(`reset: ${cleared.error}`); }
	return p;
}

function opened(): GuestProgram {
	return shared(0);
}

function call(p: GuestProgram, name: string, arg: number): void {
	const got = callGuest(p, name, [hostValue(boxFloat(arg))]);
	if (!got.ok) { throw new Error(`${name}: ${got.error}`); }
}

function logOf(p: GuestProgram): string {
	const got = callGuest(p, "takeLog", []);
	if (!got.ok) { throw new Error(`takeLog: ${got.error}`); }
	return got.value.text();
}

function dateOf(p: GuestProgram): number {
	const got = callGuest(p, "dateNow", []);
	if (!got.ok) { throw new Error(`dateNow: ${got.error}`); }
	return unboxFloat(got.value.root);
}

function held(p: GuestProgram): number {
	const hold = holdGuestClock(p, 0.0);
	if (!hold.ok) { throw new Error(hold.error); }
	const at = guestClockOf(p).heldAtMs;
	if (at === null) { throw new Error("a held clock reports no heldAtMs"); }
	return at as number;
}

function times(at: number, offsets: number[]): string {
	const out: string[] = [];
	for (const offset of offsets) { out.push(`${at + offset}`); }
	return out.join(",");
}

test "a guest timer that comes due while the guest's own call turns the host's loop runs after that call, and later timers still fire" {
	const p = opened();
	const before = errors.length;
	turns = 0;
	call(p, "startTimeout", 5);
	const turned = callGuest(p, "turnHostLoop", []);
	assert turned.ok, turned.ok ? "" : turned.error;
	assert turns === 1, `the host's loop turned ${turns} times inside the guest's call`;
	assert errors.length === before, errors.slice(before).join("\n");
	assert logOf(p) === "-1", "the timer ran once";
	call(p, "startTimeout", 5);
	turnFor(60);
	assert logOf(p) === "-1", "a timer set afterwards fires from the host's loop";
}

test "a held program's 1000 ms interval fires at 1000, 2000 and 3000 of a 3500 ms advance and its date moves 3500 ms, while another program keeps the wall" {
	const p = opened();
	const q = shared(1);
	const at = held(p);
	call(p, "startInterval", 1000);
	call(q, "startInterval", 1000);
	const advanced = advanceGuestClock(p, at + 3500);
	assert advanced.ok, advanced.ok ? "" : advanced.error;
	assert advanced.value.fired === 3 && advanced.value.nowMs === at + 3500, `fired ${advanced.value.fired} to ${advanced.value.nowMs}`;
	assert logOf(p) === times(at, [1000, 2000, 3000]), logOf(p);
	assert dateOf(p) === 3500, `${dateOf(p)}`;
	assert !guestClockOf(q).held && logOf(q) === "", "the other program's interval keeps the wall";
	assert errors.length === 0, errors.join("\n");
	releaseGuestClock(p);
	releaseGuestClock(q);
}

test "a held program presents its frames on the grid of 1000/60 ms from where it was held" {
	const p = opened();
	const at = held(p);
	call(p, "startFrames", 6);
	const advanced = advanceGuestClock(p, at + 100);
	assert advanced.ok, advanced.ok ? "" : advanced.error;
	assert advanced.value.frames === 6, `${advanced.value.frames} frames`;
	assert logOf(p) === [1, 2, 3, 4, 5, 6].map((k: int32): string => `${at + (k as number) * 1000 / 60}`).join(","), "frames off the grid";
	releaseGuestClock(p);
}

test "a timer due on a frame of the grid counts as a firing, not as part of the frame" {
	const p = opened();
	const at = held(p);
	call(p, "startInterval", 1000);
	call(p, "startFrames", 1000);
	const advanced = advanceGuestClock(p, at + 3500);
	assert advanced.ok, advanced.ok ? "" : advanced.error;
	assert advanced.value.fired === 3 && advanced.value.frames === 210, `fired ${advanced.value.fired}, frames ${advanced.value.frames}`;
	releaseGuestClock(p);
}

test "an advance that would fire more than 4096 times is refused by name and keeps the clock at its last firing" {
	const p = opened();
	const at = held(p);
	call(p, "startInterval", 1);
	const advanced = advanceGuestClock(p, at + 10000);
	assert !advanced.ok && advanced.error.includes("4096 firings in one advance"), advanced.ok ? "accepted" : advanced.error;
	const now = guestClockOf(p).nowMs;
	assert now > at && now < at + 10000, `${now}`;
	releaseGuestClock(p);
}

test "giving the clock back never moves it behind the held time, and giving back an unheld clock does nothing" {
	const p = opened();
	const at = held(p);
	const advanced = advanceGuestClock(p, at + 60000);
	assert advanced.ok, advanced.ok ? "" : advanced.error;
	releaseGuestClock(p);
	const after = guestClockOf(p);
	assert !after.held && after.heldAtMs === null && after.nowMs >= at + 60000, `${after.nowMs}`;
	releaseGuestClock(p);
	assert !guestClockOf(p).held;
}

test "a released clock goes on from the held time, ahead of the wall or behind it, and again after a second hold" {
	const p = opened();
	call(p, "startInterval", 20);
	const at = held(p);
	const ahead = advanceGuestClock(p, at + 10000);
	assert ahead.ok, ahead.ok ? "" : ahead.error;
	const released = performance.now();
	releaseGuestClock(p);
	logOf(p);
	turnFor(100);
	const beats = logOf(p);
	const passed = performance.now() - released;
	const now = guestClockOf(p).nowMs - at - 10000;
	assert beats !== "", "the interval fires again at once";
	assert now >= 90 && now <= passed + 1, `the guest moved ${now} ms while the wall moved ${passed}`;
	const again = held(p);
	turnFor(100);
	releaseGuestClock(p);
	const behind = guestClockOf(p).nowMs - again;
	assert behind >= 0 && behind < 50, `a hold of 100 ms leaves no jump: ${behind}`;
}

test "an event's timeStamp is on the guest's clock, before a hold and after a release" {
	const p = opened();
	const root = mockNode("root");
	const slot = openSlot(p, "eventAge", [], mockHost(), root as unknown as HostNode, null);
	const age = (): number => {
		const e = neonEvent("pointerdown");
		e.timeStamp = performance.now();
		fireEventWith(root.children[0], "onPointerDown", e);
		return Number(logOf(p));
	};
	const first = age();
	assert first >= 0 && first < 1000, `before a hold: ${first}`;
	const advanced = advanceGuestClock(p, held(p) + 60000);
	assert advanced.ok, advanced.ok ? "" : advanced.error;
	releaseGuestClock(p);
	const after = age();
	assert after >= 0 && after < 1000, `after a release: ${after}`;
	closeSlot(slot);
}

test "an advance of an unheld clock, an advance backwards, a second hold and a reload under a hold are refused by name" {
	const p = opened();
	const unheld = advanceGuestClock(p, 10.0);
	assert !unheld.ok && unheld.error.includes("is not held"), unheld.ok ? "accepted" : unheld.error;
	const at = held(p);
	const back = advanceGuestClock(p, at - 1);
	assert !back.ok && back.error.includes("before the held time"), back.ok ? "accepted" : back.error;
	const twice = holdGuestClock(p, 0.0);
	assert !twice.ok && twice.error.includes("already held"), twice.ok ? "accepted" : twice.error;
	const reload = loadGuest(p, FIXTURE);
	assert !reload.ok && reload.error[0].message.includes("clock is held"), reload.ok ? "accepted" : reload.error[0].message;
	releaseGuestClock(p);
}

test "an in-place refresh under a hold is not refused for the hold, and keeps the held time" {
	const p = opened();
	const at = held(p);
	const advanced = advanceGuestClock(p, at + 500);
	assert advanced.ok, advanced.ok ? "" : advanced.error;
	const refreshed = refreshSavedGuest(p, new Uint8Array(0));
	assert refreshed.ok || !refreshed.error[0].message.includes("clock is held"), "an in-place refresh keeps the VM and its clock";
	const clock = guestClockOf(p);
	assert clock.held && clock.nowMs === at + 500 && clock.heldAtMs === at, `${clock.nowMs}`;
	releaseGuestClock(p);
}

function askAndAnswer(p: GuestProgram, answer: number): void {
	const got = callGuest(p, "ask", []);
	if (!got.ok) { throw new Error(`ask: ${got.error}`); }
	resolveHostPromise(asked[asked.length - 1], hostValue(boxFloat(answer)));
}

test "landGuest lands a reply answered under a hold, at the clock as it stands" {
	const p = opened();
	const at = held(p);
	askAndAnswer(p, 7);
	const landed = landGuest(p);
	assert landed.ok, landed.ok ? "" : landed.error;
	assert logOf(p) === "7", "the reply did not land before the next call read it";
	assert guestClockOf(p).nowMs === at, "landing moves no time";
	releaseGuestClock(p);
}

test "an advance lands a reply answered under a hold, even with no timer to fire" {
	const p = opened();
	const at = held(p);
	askAndAnswer(p, 8);
	const advanced = advanceGuestClock(p, at + 10);
	assert advanced.ok, advanced.ok ? "" : advanced.error;
	assert logOf(p) === "8", "the advance left the reply unlanded";
	releaseGuestClock(p);
}

test "readGuest reads under a hold without landing a reply or firing a timer due now" {
	const p = opened();
	const at = held(p);
	askAndAnswer(p, 9);
	const armed = readGuest(p, "startTimeout", [hostValue(boxFloat(0))]);
	assert armed.ok, armed.ok ? "" : armed.error;
	const read = readGuest(p, "logLength", []);
	assert read.ok && unboxFloat(read.value.root) === 0, "a read landed the reply or fired the timer due now";
	const landed = landGuest(p);
	const after = readGuest(p, "takeLog", []);
	assert landed.ok && after.ok && after.value.text() === "9", "landGuest lands the reply the reads left, and fires no timer";
	assert guestClockOf(p).nowMs === at, "neither moves time";
	releaseGuestClock(p);
}

function guestNumber(p: GuestProgram, name: string): number {
	const got = readGuest(p, name, []);
	if (!got.ok) { throw new Error(`${name}: ${got.error}`); }
	return unboxFloat(got.value.root);
}

function scrollerOf(area: WindowArea, n: VoidNode): VoidNode | null {
	if (n.scroller !== null) { return n; }
	for (const c of area.vh.tree.childrenOf(n)) {
		const found = scrollerOf(area, c);
		if (found !== null) { return found; }
	}
	return null;
}

test "a fling on a held guest's ScrollView holds with the guest's clock, steps with its advance, ends in its settle and tells its onScroll" {
	const frames = useManualFrames();
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font did not load"); }
	let opened: WindowArea | null = null;
	const host = windowHost({
		name: "guest stage", font: font.value,
		pixelWidth: (): int32 => 400 as int32, pixelHeight: (): int32 => 200 as int32,
		requestFrame: (): void => {}, dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		opened: (area: WindowArea): void => { opened = area; }, released: (area: WindowArea): void => {},
	});
	render(element(<Void />), host, windowNode("window"));
	const area = opened as WindowArea;
	deliverResize(area, 400 as int32, 200 as int32, 2.0);
	const made = openGuest({ projectRoot: "." });
	if (!made.ok) { throw new Error(made.error); }
	const p = made.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/fling.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	const slot = openSlot(p, "list", [], area.vh.host, area.vh.root, null);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const scroller = scrollerOf(area, area.vh.root as VoidNode);
	if (scroller === null) { throw new Error("the guest mounted no ScrollView"); }
	const offset = (): float32 => ((scroller as VoidNode).scroller as NodeRef).scroll().y;
	const at = held(p);
	const touch = sokolInput(area).touch;
	touch.scripted("began", 50.0, 90.0, at);
	for (let i = 1; i <= 6; i += 1) { touch.scripted("moved", 50.0, (90 - 10 * i) as float32, at + 16 * i); }
	touch.scripted("ended", 50.0, 30.0, at + 96);
	const lifted = offset();
	assert lifted > 0.0, "the pan scrolled the guest's list";
	frames.step(30 as int32);
	assert offset() === lifted, `the fling stands still while the guest's clock is held: ${lifted} -> ${offset()}`;
	assert motionSettle().settleAt === frameNow(), "the host's own settle does not wait for the guest's fling";
	assert guestNumber(p, "settleAhead") > 100, `the guest's settle waits for its fling: ${guestNumber(p, "settleAhead")}`;
	const advanced = advanceGuestClock(p, at + 5000);
	assert advanced.ok, advanced.ok ? "" : advanced.error;
	frames.step(2 as int32);
	const flung = offset();
	assert flung > lifted, `the advance moved the fling: ${lifted} -> ${flung}`;
	assert guestNumber(p, "settleAhead") <= 0, `the fling ended in the guest's settle: ${guestNumber(p, "settleAhead")}`;
	const state = readGuest(p, "scrollState", []);
	assert state.ok && state.value.text().endsWith(` ${flung}`), `the guest's onScroll heard where the fling stopped: ${state.ok ? state.value.text() : ""} vs ${flung}`;
	releaseGuestClock(p);
	closeSlot(slot);
	setFrameDriver(null);
	assert errors.length === 0, errors.join("|");
}

class DisplayTicks {
	fire: ((target: number) => void) | null = null;
	asked: int32 = 0;

	tick(target: number): void {
		const fire = this.fire;
		this.fire = null;
		if (fire !== null) { (fire as (target: number) => void)(target); }
	}
}

const TICK_AHEAD_MS = 200;

function displayTicks(settled: GuestProgram[]): DisplayTicks {
	turnFor(TICK_AHEAD_MS + 50);
	for (const p of settled) { logOf(p); }
	const ticks = new DisplayTicks();
	setFrameDriver({
		now: (): number => performance.now(),
		schedule: (fire: (target: number) => void): void => {
			ticks.asked += 1;
			ticks.fire = fire;
		},
		wakeAt: wallClockWake,
	});
	return ticks;
}

test "a live program's frame comes with its host's, at the time that frame reaches the display, and none is asked for when none is wanted" {
	const p = opened();
	const q = shared(1);
	const ticks = displayTicks([p, q]);
	call(p, "startFrames", 2);
	call(q, "startFrames", 1);
	const early = logOf(p) + logOf(q);
	assert early === "" && ticks.asked === 1, `${ticks.asked} ticks asked for, frames before the first: ${early}`;
	const target = performance.now() + TICK_AHEAD_MS;
	ticks.tick(target);
	assert parseFloat(logOf(p)) === target - p.origin, "the first program's frame is at another time than the tick's target";
	assert parseFloat(logOf(q)) === target - q.origin, "the second program's frame is at another time than the tick's target";
	assert ticks.asked === 2, "the frame the first program asked for within its frame is not on the next tick";
	ticks.tick(target + 8);
	assert parseFloat(logOf(p)) === target + 8 - p.origin, "the next frame";
	turnFor(20);
	assert ticks.asked === 2 && ticks.fire === null, "a tick is asked for while no program wants a frame";
	assert errors.length === 0, errors.join("\n");
	setFrameDriver(null);
}

test "a live program's frame waits while no display ticks, as behind another window, and its timers go on" {
	const p = opened();
	const ticks = displayTicks([p]);
	call(p, "startFrames", 1);
	call(p, "startTimeout", 5);
	turnFor(150);
	const covered = logOf(p);
	assert covered === "-1", `only the timer runs without a tick: ${covered}`;
	const target = performance.now() + TICK_AHEAD_MS;
	ticks.tick(target);
	assert parseFloat(logOf(p)) === target - p.origin, "the first tick brings the frame that waited";
	setFrameDriver(null);
}

test "a transition cut off while no display ticks stands still, and the first tick after its end shows its end value and asks for no more" {
	const p = opened();
	const ticks = displayTicks([p]);
	call(p, "glide", 100);
	ticks.tick(performance.now() + 8);
	const cut = logOf(p);
	turnFor(300);
	const covered = logOf(p);
	assert covered === "", `it moved without a tick, from ${cut} to ${covered}`;
	ticks.tick(performance.now() + 8);
	ticks.tick(performance.now() + 16);
	const shown = logOf(p).split(",");
	assert parseFloat(shown[shown.length - 1]) === 100, `it ended at ${shown.join(",")} after ${cut}`;
	assert ticks.fire === null, "a tick is asked for after the transition ended";
	setFrameDriver(null);
}

test "a program held between asking for a frame and the display's tick keeps that frame for its held clock" {
	const p = opened();
	const ticks = displayTicks([p]);
	call(p, "startFrames", 1);
	const at = held(p);
	ticks.tick(performance.now() + 8);
	assert logOf(p) === "", "the tick ran a held program's frame";
	const advanced = advanceGuestClock(p, at + 20);
	assert advanced.ok, advanced.ok ? "" : advanced.error;
	assert advanced.value.frames === 1, `${advanced.value.frames} frames`;
	const shown = logOf(p);
	assert shown === `${at + 1000.0 / 60}`, `the held frame is off the grid from ${at}: ${shown}`;
	releaseGuestClock(p);
	setFrameDriver(null);
}
