import { unboxFloat, implementRoutine, hostPromise, hostPromiseValue, resolveHostPromise, HostPromise, RaiserValue } from "msc/embed/index";
import {
	GuestProgram, openGuest, loadGuest, callGuest, hostValue, boxFloat,
	holdGuestClock, advanceGuestClock, releaseGuestClock, guestClockOf, refreshSavedGuest, landGuest, readGuest,
} from "../../src/platform/raiser/native";

const FIXTURE = "tests/platform/raiser/clock.ms";
const errors: string[] = [];
const asked: HostPromise[] = [];

function load(): GuestProgram {
	const made = openGuest({ projectRoot: "." });
	if (!made.ok) { throw new Error(made.error); }
	const p = made.value;
	implementRoutine(p.interp, "clockTest.ask", (a: RaiserValue[]): RaiserValue => {
		const promise = hostPromise();
		asked.push(promise);
		return hostPromiseValue(promise);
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

test "readGuest reads under a hold without firing a timer due now" {
	const p = opened();
	const at = held(p);
	const armed = readGuest(p, "startTimeout", [hostValue(boxFloat(0))]);
	assert armed.ok, armed.ok ? "" : armed.error;
	const read = readGuest(p, "logLength", []);
	assert read.ok && unboxFloat(read.value.root) === 0, "a read fired the timer due now";
	const landed = landGuest(p);
	const after = readGuest(p, "logLength", []);
	assert landed.ok && after.ok && unboxFloat(after.value.root) === 0, "landGuest fired the timer due now";
	assert guestClockOf(p).nowMs === at, "neither moves time";
	releaseGuestClock(p);
}

// Parked on .inbox/compiler/2026-12-11-a-host-call-runs-other-ready-strands-so-a-read-lands-a-settled-reply.md:
// a read under a hold still lands a reply answered before it, because the VM runs every ready strand inside callRoutine.
