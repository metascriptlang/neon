import { element } from "../../src/macros/ui/element";
import { TextInput, View, Void } from "../../src/components/primitives";
import { AreaKeyAction, AreaKeyMod, AreaPointerDevice, AreaPointerKind } from "../../src/render/voidAreaHandle";
import { GuestProgram, GuestSlot, openGuest, loadGuest, callGuest } from "../../src/platform/raiser/native";
import { WindowArea, deliverKey, deliverPointer, drainInput } from "../../src/platform/void/windowHost";
import { FakeLock, openLockable } from "./lockWindow";
import { sleepAsync } from "std/core/promise";

// What went wrong outside the test's own body, where a throw would end it without its message.
const errors: string[] = [];
let shared: GuestProgram | null = null;

function program(): GuestProgram | null {
	if (shared !== null) { return shared; }
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) {
		errors.push(opened.error);
		return null;
	}
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/pointer.ms");
	if (!loaded.ok) {
		errors.push(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n"));
		return null;
	}
	shared = p;
	return p;
}

function call(p: GuestProgram, name: string): void {
	const got = callGuest(p, name, []);
	if (!got.ok) { errors.push(`${name}: ${got.error}`); }
}

function heard(p: GuestProgram): string {
	const got = callGuest(p, "heardSoFar", []);
	return got.ok ? got.value.text() : got.error;
}

async function waited(p: GuestProgram): Promise<string> {
	await sleepAsync(20);
	return heard(p);
}

function goBy(area: WindowArea, x: float64, dx: float64, dy: float64): void {
	deliverPointer(area, { kind: AreaPointerKind.Motion, pixelX: x, pixelY: 20.0, button: 0 as int32, pressed: false, dx, dy });
	drainInput(area);
}

function press(area: WindowArea, x: float64, y: float64, device: AreaPointerDevice = AreaPointerDevice.Mouse): void {
	for (const pressed of [true, false]) {
		deliverPointer(area, { kind: AreaPointerKind.Button, pixelX: x, pixelY: y, button: 1 as int32, pressed, dx: 0.0, dy: 0.0, device });
	}
}

test "an app that runs as a guest locks its host's pointer to a View and to a <Void>, and hears why it cannot" {
	const lock = new FakeLock();
	const p = program();
	assert p !== null, errors.join(" | ");
	const area = openLockable(element(<Void><GuestSlot program={p} view="panes" /></Void>), lock);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());

	goBy(area, 20.0, 3.0, -2.0);
	const free = heard(p);
	assert free === "field 20 went 3,-2", `${free} ${errors.join(" | ")}`;

	call(p, "askField");
	assert lock.held && lock.raw.length === 1 && lock.raw[0], `the guest's options reach the window: ${errors.join(" | ")}`;
	goBy(area, 150.0, 400.0, 0.0);
	const locked = await waited(p);
	assert locked === "field holds true field 150 went 400,0 given" || locked === "field holds true given field 150 went 400,0", locked;
	call(p, "leaveField");
	const left = await waited(p);
	assert !lock.held && left === "field holds false", left;

	call(p, "lockScene");
	goBy(area, 20.0, 70.0, 0.0);
	call(p, "leaveScene");
	const scene = await waited(p);
	assert scene === "scene holds true scene went 70 scene holds false", scene;

	lock.refusal = "the window does not have the focus";
	call(p, "askField");
	const refused = await waited(p);
	assert refused === "the window does not have the focus", refused;
	assert errors.length === 0, errors.join(" | ");
}

test "a guest's press leaves its host's focus where it is when the guest says so" {
	const p = program();
	assert p !== null, errors.join(" | ");
	const area = openLockable(element(<Void>
		<View style={{ height: 100 }}><GuestSlot program={p} view="bar" /></View>
		<TextInput autoFocus={true} style={{ width: 100, height: 40 }} />
	</Void>), null);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	const field = area.vh.focused();
	assert field !== null, "the field has the keys";
	press(area, 20.0, 20.0);
	const kept = heard(p);
	assert kept === "around true" && area.vh.focused() === field, `${kept} ${errors.join(" | ")}`;
	press(area, 20.0, 70.0);
	const lost = heard(p);
	assert lost === "around false" && area.vh.focused() !== field, lost;
	assert errors.length === 0, errors.join(" | ");
}

test "a key a guest's onKeyDown prevents does not type into the guest's field" {
	const p = program();
	assert p !== null, errors.join(" | ");
	const area = openLockable(element(<Void>
		<View style={{ height: 100 }}><GuestSlot program={p} view="typing" /></View>
	</Void>), null);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	press(area, 20.0, 20.0);
	const none = 0 as BitSet<AreaKeyMod>;
	for (const text of ["a", "x", "b"]) {
		deliverKey(area, { action: AreaKeyAction.Press, key: 0 as int32, scancode: 0 as int32, mods: none, consumedMods: none, unshifted: 0 as int32, text, imeHandled: false }, "");
		drainInput(area);
	}
	const typed = heard(p);
	assert typed === "a ab", `${typed} ${errors.join(" | ")}`;
	assert errors.length === 0, errors.join(" | ");
}

test "a touch on a guest's Pressable presses it and hovers nothing" {
	const p = program();
	assert p !== null, errors.join(" | ");
	const area = openLockable(element(<Void><GuestSlot program={p} view="button" /></Void>), null);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	press(area, 20.0, 20.0, AreaPointerDevice.Touch);
	const touched = heard(p);
	assert touched === "press touch", `${touched} ${errors.join(" | ")}`;
	press(area, 20.0, 20.0);
	const clicked = heard(p);
	assert clicked === "in mouse press mouse", `${clicked} ${errors.join(" | ")}`;
}
