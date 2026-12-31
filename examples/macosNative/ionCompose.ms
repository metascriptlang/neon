// Apple's Vietnamese Telex in an Ion window: with an imeRect the focused View composes, without one each key comes plain, and
// a rect that comes back composes again. It selects Telex for the run and puts the person's input source back.
//   msc build examples/macosNative/ionCompose.ms --output=out/macosIonCompose
//   out/macosIonCompose            (from the neon checkout) exits 0 when all three match, 2 when it cannot check

import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { NeonEvent } from "../../src/render/event";
import { Void, View } from "../../src/components/primitives";
import { runWindow, desktopOptions } from "../../src/platform/ion/window";
import { getWindow, windowRoot, Window } from "../../../ion/src/index";
import { exit } from "std/process";

when (macos) {
	@compile("../../../ion/examples/inputProbeMacos.m", "-fobjc-arc");
	@passL("-framework WebKit -framework Carbon");
}
@include("../../../ion/examples/inputProbeMacos.h");
extern function ipActivate(root: Ptr<void>): void;
extern function ipAppActive(root: Ptr<void>): int32;
extern function ipClick(root: Ptr<void>, x: int32, y: int32, button: int32, mods: int32): void;
extern function ipSelectInputSource(id: cstring): int32;
extern function ipRestoreInputSource(): void;
extern function ipDeviceKey(root: Ptr<void>, keyCode: int32, mods: int32): void;

const TELEX = "com.apple.inputmethod.VietnameseIM.VietnameseSimpleTelex";
const KEY_D: int32 = 0x02;
const STEP_MS = 500;
const INPUT_METHOD_START_MS = 3000;

const [insert, setInsert] = createSignal(true);
const log: string[] = [];
let failures: int32 = 0;

function App(): NeonNode {
	setTimeout(start, 700);
	return element(
		<Void style={{ backgroundColor: "#1e1e2e" }}>
			<View style={{ flexGrow: 1 }} focusable imeRect={insert() ? { x: 0, y: 0, width: 8, height: 16 } : null}
				onKeyDown={(e: NeonEvent): void => { log.push(`key ${e.text}`); }}
				onTextInput={(e: NeonEvent): void => { log.push(`text ${e.text}`); }}
				onPreedit={(e: NeonEvent): void => { log.push(`preedit ${e.text}`); }} />
		</Void>
	);
}

function root(): Ptr<void> { return windowRoot(getWindow("main") as Window); }

function leave(code: int32): void {
	ipRestoreInputSource();
	exit(code);
}

function start(): void {
	ipActivate(root());
	ipClick(root(), 200, 200, 1, 0);
	if (ipSelectInputSource(TELEX) === 0) { console.log("SKIP Telex is not installed"); leave(2); }
	setTimeout((): void => {
		if (ipAppActive(root()) === 0) { console.log("SKIP the window is not in front, so no input method serves it"); leave(2); }
		ipDeviceKey(root(), KEY_D, 0);
		setInsert(false);
		setTimeout((): void => { setInsert(true); }, INPUT_METHOD_START_MS / 2);
		setTimeout(check, INPUT_METHOD_START_MS);
	}, INPUT_METHOD_START_MS);
}

// The first key after Telex is selected starts its process, so one is typed and dropped before this.
function check(): void {
	typed("composes", true, (): void => {
		setInsert(false);
		typed("plain", false, (): void => {
			setInsert(true);
			typed("composes again", true, (): void => { leave(failures); });
		});
	});
}

function typed(what: string, composes: boolean, next: () => void): void {
	setTimeout((): void => {
		log.length = 0;
		ipDeviceKey(root(), KEY_D, 0);
		ipDeviceKey(root(), KEY_D, 0);
		setTimeout((): void => {
			const got = log.join("|");
			const ok = composes ? got.includes("đ") : got === "key d|key d";
			if (!ok) { failures += 1; }
			console.log(`${ok ? "ok  " : "FAIL"} ${what}: ${got}`);
			next();
		}, STEP_MS);
	}, STEP_MS);
}

exit(runWindow(desktopOptions("Neon compose", 480, 320), App));
