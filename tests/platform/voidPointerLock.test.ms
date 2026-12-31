import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { flush } from "../../src/core/runtime";
import { Host, HostNode, VoidArea } from "../../src/render/host";
import { useContext } from "../../src/render/context";
import { getVoidAreaContext } from "../../src/render/voidScope";
import { layerAnchor } from "../../src/render/voidLayer";
import { NeonEvent } from "../../src/render/event";
import { NeonNode } from "../../src/render/node";
import { AreaKeyAction, AreaKeyMod, AreaPointerEvent, AreaPointerKind, VoidAreaHandle } from "../../src/render/voidAreaHandle";
import { Void, View, ViewHandle } from "../../src/components/primitives";
import { requestPointerLock, exitPointerLock, hasPointerLock } from "../../src/components/pointerLock";
import { FakeLock, openLockable } from "./lockWindow";
import { WindowArea, deliverFocus, deliverKey, deliverPointer, drainInput } from "../../src/platform/void/windowHost";
import { addEvent } from "../../src/render/hostEvents";

const ESCAPE: int32 = 27;

function send(area: WindowArea, kind: AreaPointerKind, x: float64, y: float64, pressed: boolean, dx: float64, dy: float64): void {
	const e: AreaPointerEvent = { kind, pixelX: x, pixelY: y, button: kind === AreaPointerKind.Button ? 1 as int32 : 0 as int32, pressed, dx, dy };
	deliverPointer(area, e);
}

function moveBy(area: WindowArea, x: float64, y: float64, dx: float64, dy: float64): void {
	send(area, AreaPointerKind.Motion, x, y, false, dx, dy);
	drainInput(area);
}

function press(area: WindowArea, x: float64, y: float64, pressed: boolean): void {
	send(area, AreaPointerKind.Button, x, y, pressed, 0.0, 0.0);
}

function escape(area: WindowArea, mods: BitSet<AreaKeyMod>): void {
	deliverKey(area, { action: AreaKeyAction.Press, key: ESCAPE, scancode: 0 as int32, mods, consumedMods: 0 as BitSet<AreaKeyMod>, unshifted: 0 as int32, text: "", imeHandled: false }, "Escape");
}

function said(log: string[]): string {
	const all = log.join(" ");
	log.splice(0, log.length);
	return all;
}

function moved(name: string, e: NeonEvent): string {
	return `${name}:${e.x},${e.y}${e.movementX < 0 ? "" : "+"}${e.movementX}${e.movementY < 0 ? "" : "+"}${e.movementY}`;
}

interface Panes {
	area: WindowArea;
	left: ViewHandle;
	right: ViewHandle;
	log: string[];
}

function panes(lock: FakeLock | null, scale: float64 = 1.0): Panes {
	const log: string[] = [];
	const handles: ViewHandle[] = [];
	const pane = (name: string): NeonNode => element(
		<View
			style={{ width: 100, height: 100 }}
			ref={(h: ViewHandle): void => { handles.push(h); }}
			onPointerMove={(e: NeonEvent): void => { log.push(moved(name, e)); }}
			onPointerDown={(e: NeonEvent): void => { log.push(`${name}:down`); }}
			onPointerUp={(e: NeonEvent): void => { log.push(`${name}:up`); }}
			onWheel={(e: NeonEvent): void => { log.push(`${name}:wheel`); }}
			onPointerLockChange={(e: NeonEvent): void => { log.push(`${name}:lock=${handles[name === "left" ? 0 : 1].hasPointerLock()}`); }}
		/>
	);
	const area = openLockable(element(
		<Void><View style={{ flexDirection: "row", width: 200, height: 100 }} onKeyDown={(e: NeonEvent): void => { log.push(`key:${e.code}`); }}>{pane("left")}{pane("right")}</View></Void>
	), lock, scale);
	for (const [name, handle] of [["left", handles[0]], ["right", handles[1]]] as [string, ViewHandle][]) {
		addEvent(area.vh.host, handle.node, "onPointerEnter", (e: NeonEvent): void => { log.push(`${name}:enter`); });
		addEvent(area.vh.host, handle.node, "onPointerLeave", (e: NeonEvent): void => { log.push(`${name}:leave`); });
	}
	return { area, left: handles[0], right: handles[1], log };
}

test "a move says how far the pointer went, in layout points, and a frame's moves add up" {
	const p = panes(null, 2.0);
	send(p.area, AreaPointerKind.Motion, 20.0, 40.0, false, 6.0, 2.0);
	send(p.area, AreaPointerKind.Motion, 28.0, 40.0, false, 8.0, -4.0);
	drainInput(p.area);
	assert said(p.log) === "left:enter left:14,20+7-1", said(p.log);
}

test "the View that holds the lock hears the pointer alone, and nobody hears it enter or leave" {
	const p = panes(new FakeLock());
	moveBy(p.area, 150.0, 50.0, 1.0, 0.0);
	said(p.log);
	const asked = p.left.requestPointerLock();
	assert said(p.log) === "left:lock=true", "the View that gets the pointer hears so";
	moveBy(p.area, 150.0, 50.0, 900.0, -3.0);
	press(p.area, 150.0, 50.0, true);
	press(p.area, 150.0, 50.0, false);
	send(p.area, AreaPointerKind.Wheel, 150.0, 50.0, false, 0.0, 1.0);
	drainInput(p.area);
	const heard = said(p.log);
	assert heard === "left:150,50+900-3 left:down left:up left:wheel", heard;
	p.left.exitPointerLock();
	assert said(p.log) === "left:lock=false";
	moveBy(p.area, 150.0, 50.0, 0.0, 0.0);
	assert said(p.log) === "right:150,50+0+0", "the pointer is where it was";
	await asked;
}

test "a drag asks for the lock on its press and gives it back on its release" {
	const lock = new FakeLock();
	const p = panes(lock);
	press(p.area, 10.0, 10.0, true);
	const asked = p.left.requestPointerLock({ unadjustedMovement: true });
	moveBy(p.area, 10.0, 10.0, 500.0, 0.0);
	press(p.area, 10.0, 10.0, false);
	p.left.exitPointerLock();
	const heard = said(p.log);
	assert heard === "left:enter left:down left:lock=true left:10,10+500+0 left:up left:lock=false", heard;
	assert lock.raw.length === 1 && lock.raw[0] && !lock.held, "the window was asked for unadjusted movement once, and let go";
	await asked;
}

test "Escape alone ends the lock and the content does not hear it" {
	const p = panes(new FakeLock());
	const asked = p.left.requestPointerLock();
	p.left.focus();
	said(p.log);
	escape(p.area, (0 as BitSet<AreaKeyMod>).incl(AreaKeyMod.Shift));
	assert said(p.log) === "key:Escape", "with a modifier it is the app's";
	assert p.left.hasPointerLock();
	escape(p.area, 0 as BitSet<AreaKeyMod>);
	assert said(p.log) === "left:lock=false";
	escape(p.area, 0 as BitSet<AreaKeyMod>);
	assert said(p.log) === "key:Escape", "with no lock to end it is the app's again";
	await asked;
}

test "a window that lost its focus let the pointer go, and the View hears so" {
	const lock = new FakeLock();
	const p = panes(lock);
	const asked = p.left.requestPointerLock();
	said(p.log);
	lock.held = false;
	deliverFocus(p.area, false);
	assert said(p.log) === "left:lock=false";
	deliverFocus(p.area, true);
	assert !p.left.hasPointerLock() && said(p.log) === "", "it does not come back by itself";
	await asked;
}

test "a View that leaves the tree gives the pointer back to the window" {
	const lock = new FakeLock();
	const [shown, setShown] = createSignal(true);
	const handles: ViewHandle[] = [];
	const area = openLockable(element(
		<Void><Show when={shown()}><View style={{ width: 50, height: 50 }} ref={(h: ViewHandle): void => { handles.push(h); }} /></Show></Void>
	), lock);
	const asked = handles[0].requestPointerLock();
	assert lock.held;
	flush((): void => { setShown(false); });
	assert !lock.held && area.vh.pointerLock() === null;
	await asked;
}

test "a window whose content is taken down keeps no pointer" {
	const lock = new FakeLock();
	const handles: VoidAreaHandle[] = [];
	const [shown, setShown] = createSignal(true);
	openLockable(element(<Show when={shown()}><Void ref={(h: VoidAreaHandle): void => { handles.push(h); }} /></Show>), lock);
	const asked = handles[0].requestPointerLock();
	assert lock.held && handles[0].hasPointerLock();
	flush((): void => { setShown(false); });
	assert !lock.held;
	await asked;
}

test "a second View takes the lock over without the window letting go" {
	const lock = new FakeLock();
	const p = panes(lock);
	const first = p.left.requestPointerLock();
	const second = p.right.requestPointerLock();
	assert said(p.log) === "left:lock=true left:lock=false right:lock=true";
	assert lock.raw.length === 1, "one lock, asked once";
	p.left.exitPointerLock();
	assert lock.held && p.right.hasPointerLock(), "the one that lost it cannot end it";
	await first;
	await second;
}

async function refusal(asked: Promise<void>): Promise<string> {
	try { await asked; } catch (e) { return (e as Error).message; }
	return "";
}

test "a refusal says why, and a host with no pointer refuses by name" {
	const lock = new FakeLock();
	lock.refusal = "lockPointer: the window 'main' does not have the focus";
	const p = panes(lock);
	assert (await refusal(p.left.requestPointerLock())) === lock.refusal;
	assert !p.left.hasPointerLock() && said(p.log) === "";
	const none = panes(null);
	assert (await refusal(none.left.requestPointerLock())) === "requestPointerLock: this host has no pointer to lock";
	none.left.exitPointerLock();
}

test "a window that answers later gives the lock then, unless the View let go first" {
	const lock = new FakeLock();
	lock.later = true;
	const p = panes(lock);
	const asked = p.left.requestPointerLock();
	assert !p.left.hasPointerLock() && said(p.log) === "";
	lock.held = true;
	p.area.vh.pointerLock();
	assert said(p.log) === "left:lock=true";
	await asked;
	p.left.exitPointerLock();
	said(p.log);
	const dropped = p.left.requestPointerLock();
	p.left.exitPointerLock();
	const why = await refusal(dropped);
	assert why === "requestPointerLock: exitPointerLock was called before the window gave the pointer", why;
	assert said(p.log) === "";
}

test "a window that says no later refuses the request then, once, and the next one is asked anew" {
	const lock = new FakeLock();
	lock.later = true;
	const p = panes(lock);
	const asked = p.left.requestPointerLock();
	p.area.vh.pointerLock();
	lock.refused = true;
	p.area.vh.pointerLock();
	const why = await refusal(asked);
	assert why.startsWith("requestPointerLock: the browser kept the pointer"), why;
	assert !p.left.hasPointerLock() && said(p.log) === "";
	lock.refused = false;
	const again = p.left.requestPointerLock();
	lock.held = true;
	p.area.vh.pointerLock();
	await again;
	assert said(p.log) === "left:lock=true" && lock.raw.length === 2;
}

test "a locked <Void> hears the pointer with what is drawn in it, wherever the lock found it" {
	const lock = new FakeLock();
	const handles: VoidAreaHandle[] = [];
	const log: string[] = [];
	const hits: string[] = [];
	const drawn = (name: string): NeonNode => (host: Host, parent: HostNode, before: HostNode | null): void => {
		const area = useContext(getVoidAreaContext()) as VoidArea;
		area.hub.addLayer({
			anchor: layerAnchor(area, host, parent, before),
			layout: (w: int32, h: int32): void => {},
			prepare: (w: int32, h: int32): void => {},
			draw: (): void => {},
			hit: (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent): boolean => {
				if (kind === AreaPointerKind.Motion) { hits.push(`${name}:${x},${y}`); }
				return true;
			},
		});
	};
	const pane = (name: string): NeonNode => element(
		<Void style={{ width: 100, height: 100 }} ref={(h: VoidAreaHandle): void => {
			handles.push(h);
			h.onPointer((e: AreaPointerEvent): void => { log.push(`${name}:${e.dx}`); });
			h.onPointerLockChange((locked: boolean): void => { log.push(`${name}:lock=${locked}`); });
		}}>{drawn(name)}</Void>
	);
	const area = openLockable(element(<Void><View style={{ flexDirection: "row" }}>{pane("a")}{pane("b")}</View></Void>), lock);
	moveBy(area, 150.0, 20.0, 1.0, 0.0);
	const free = said(log) + " " + said(hits);
	assert free === "b:1 b:50,20", "free, the area under the pointer hears it: " + free;
	const asked = handles[0].requestPointerLock();
	assert said(log) === "a:lock=true" && handles[0].hasPointerLock();
	moveBy(area, 150.0, 20.0, 7.0, 0.0);
	assert said(log) === "a:7", "only the locked area hears it";
	const middle = said(hits);
	assert middle === "a:50,50", "what is drawn in it hears it from the middle, for the lock found the pointer outside: " + middle;
	handles[0].exitPointerLock();
	assert said(log) === "a:lock=false";
	await asked;
}
