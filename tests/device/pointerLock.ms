// A View of an Ion window holds the pointer: a drag goes on past any edge, Esc and a release end it, and the window goes full
// screen and back. The mouse and the keyboard are the device's own events.
//   msc build tests/device/pointerLock.ms --output=out/pointerLock && out/pointerLock
// Exits 0 once every step ended as it should.

import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { NeonEvent } from "../../src/render/event";
import { Void, View, ViewHandle } from "../../src/components/primitives";
import { requestPointerLock, exitPointerLock, hasPointerLock } from "../../src/components/pointerLock";
import { runWindow, desktopOptions, setWindowFullscreen, isWindowFullscreen } from "../../src/platform/ion/window";
import { exit } from "std/process";

when (macos) {
	@compile("./deviceInput.m", "-fobjc-arc");
	@passL("-framework Carbon");
}
@include("./deviceInput.h");

extern function diActive(): int32;
extern function diActivate(): void;
extern function diKey(keyCode: int32, mods: int32): void;
extern function diButton(x: float64, y: float64, down: int32): void;
extern function diMoveBy(dx: int32, dy: int32): void;

const ESCAPE: int32 = 0x35;
const X: float64 = 60.0;
const Y: float64 = 50.0;

let field: ViewHandle | null = null;
let went = 0.0;
let pressed = "";
let moved = "";
let keys = "";
let refused = "";

interface Step {
	name: string;
	act: () => void;
	state: () => string;
	want: string;
}

function lockState(): string { return `${(field as ViewHandle).hasPointerLock()} ${refused}`; }

function dragged(): string { return `${went} ${moved === pressed ? "stays" : `goes from ${pressed} to ${moved}`}`; }

const steps: Step[] = [
	{ name: "a press locks the pointer", act: (): void => { diButton(X, Y, 1); }, state: lockState, want: "true " },
	{ name: "the drag goes on past the window and the pointer stays", act: (): void => { for (let i = 0; i < 10; i += 1) { diMoveBy(300, 0); } }, state: dragged, want: "3000 stays" },
	{ name: "the release gives it back", act: (): void => { diButton(X, Y, 0); }, state: lockState, want: "false " },
	{ name: "a press locks it again", act: (): void => { diButton(X, Y, 1); }, state: lockState, want: "true " },
	{ name: "Esc ends the lock and the View does not hear it", act: (): void => { diKey(ESCAPE, 0); }, state: (): string => `${lockState()}${keys}`, want: "false " },
	{ name: "the next Esc is the View's", act: (): void => { diKey(ESCAPE, 0); }, state: (): string => keys, want: "Escape" },
	{ name: "the window goes full screen", act: (): void => { setWindowFullscreen(true); }, state: (): string => `${isWindowFullscreen()}`, want: "true" },
	{ name: "and comes back", act: (): void => { setWindowFullscreen(false); }, state: (): string => `${isWindowFullscreen()}`, want: "false" },
];

const POLL_MS = 50;
const PATIENCE = 80;
const BETWEEN_MS = 200;

let failures = 0;

function run(at: int32): void {
	if (at === steps.length) {
		console.log(failures === 0 ? "PASS pointer lock device: a View holds the pointer of an Ion window, and the window goes full screen" : `FAIL pointer lock device: ${failures} steps`);
		exit(failures === 0 ? 0 : 1);
	}
	const step = steps[at];
	step.act();
	let polls = 0;
	const poll = (): void => {
		polls += 1;
		const now = step.state();
		if (now !== step.want && polls < PATIENCE) {
			setTimeout(poll, POLL_MS);
			return;
		}
		if (now !== step.want) { failures += 1; }
		console.log(`${now === step.want ? "ok  " : "FAIL"} ${step.name}: "${now}"${now === step.want ? "" : `, want "${step.want}"`}`);
		setTimeout((): void => { run(at + 1); }, BETWEEN_MS);
	};
	setTimeout(poll, POLL_MS);
}

function begin(tries: int32): void {
	diActivate();
	if (diActive() === 1) {
		(field as ViewHandle).focus();
		run(0);
		return;
	}
	if (tries === 0) {
		console.log("FAIL pointer lock device: the window did not become the key window");
		exit(1);
	}
	setTimeout((): void => { begin(tries - 1); }, 100);
}

async function lock(): Promise<void> {
	try {
		await (field as ViewHandle).requestPointerLock();
	} catch (e) {
		refused = (e as Error).message;
	}
}

function App(): NeonNode {
	setTimeout((): void => { begin(50); }, 500);
	return element(<Void style={{ backgroundColor: "#ffffff", padding: 10 }}>
		<View focusable={true} style={{ height: 100, width: 200, backgroundColor: "#dddddd" }}
			ref={(h: ViewHandle): void => { field = h; }}
			onPointerDown={(e: NeonEvent): void => {
				pressed = `${e.x},${e.y}`;
				const _asked = lock();
			}}
			onPointerMove={(e: NeonEvent): void => {
				if (!(field as ViewHandle).hasPointerLock()) { return; }
				went += e.movementX;
				moved = `${e.x},${e.y}`;
			}}
			onPointerUp={(e: NeonEvent): void => { (field as ViewHandle).exitPointerLock(); }}
			onKeyDown={(e: NeonEvent): void => { keys += e.key; }} />
	</Void>);
}

exit(runWindow({ ...desktopOptions("pointer lock", 400, 200), font: "../void/assets/font.ttf" }, App));
