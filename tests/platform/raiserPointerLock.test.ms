import { element } from "../../src/macros/ui/element";
import { Void } from "../../src/components/primitives";
import { AreaPointerKind } from "../../src/render/voidAreaHandle";
import { GuestProgram, GuestSlot, openGuest, loadGuest, callGuest } from "../../src/platform/raiser/native";
import { WindowArea, deliverPointer, drainInput } from "../../src/platform/void/windowHost";
import { FakeLock, openLockable } from "./lockWindow";
import { sleepAsync } from "std/core/promise";

const errors: string[] = [];

function program(): GuestProgram {
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/lock.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return p;
}

function call(p: GuestProgram, name: string): void {
	const got = callGuest(p, name, []);
	if (!got.ok) { throw new Error(got.error); }
}

function heard(p: GuestProgram): string {
	const got = callGuest(p, "heardSoFar", []);
	if (!got.ok) { throw new Error(got.error); }
	return got.value.text();
}

async function waited(p: GuestProgram): Promise<string> {
	await sleepAsync(20);
	return heard(p);
}

function goBy(area: WindowArea, x: float64, dx: float64, dy: float64): void {
	deliverPointer(area, { kind: AreaPointerKind.Motion, pixelX: x, pixelY: 20.0, button: 0 as int32, pressed: false, dx, dy });
	drainInput(area);
}

test "an app that runs as a guest locks its host's pointer to a View and to a <Void>, and hears why it cannot" {
	const lock = new FakeLock();
	const p = program();
	const area = openLockable(element(<Void><GuestSlot program={p} view="Panes" /></Void>), lock);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());

	goBy(area, 20.0, 3.0, -2.0);
	const free = heard(p);
	assert free === "field 20 went 3,-2", free;

	call(p, "askField");
	assert lock.held && lock.raw.length === 1 && lock.raw[0], "the guest's options reach the window";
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
