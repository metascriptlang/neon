// A one-line TextInput of an Ion window's <Void>, typed in and edited with a keyboard's and a mouse's own events and
// with Ion's Edit menu. It writes the clipboard and puts its text back.
//   msc build tests/device/textField.ms --output=out/textField && out/textField
// Exits 0 once every step ended as it should.

import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { Void, TextInput, TextSelection } from "../../src/components/primitives";
import { runWindow, desktopOptions, DesktopOptions } from "../../src/platform/ion/window";
import { readClipboardText, writeClipboardText } from "../../../ion/src/clipboard";
import { exit } from "std/process";

when (macos) {
	@compile("./deviceInput.m", "-fobjc-arc");
	@passL("-framework Carbon");
}
@include("./deviceInput.h");

extern function diActive(): int32;
extern function diActivate(): void;
extern function diKey(keyCode: int32, mods: int32): void;
extern function diPress(x: float64, y: float64, mods: int32): void;
extern function diMenuEnabled(menu: cstring, title: cstring): int32;
extern function diMenuClick(menu: cstring, title: cstring): void;

const SHIFT: int32 = 1;
const OPTION: int32 = 4;
const COMMAND: int32 = 8;
const LEFT: int32 = 0x7b;
const RIGHT: int32 = 0x7c;
const ENTER: int32 = 0x24;
const A: int32 = 0x00;
const C: int32 = 0x08;
const V: int32 = 0x09;
const X: int32 = 0x07;
const Z: int32 = 0x06;
const HELLO_WORLD: int32[] = [0x04, 0x0e, 0x25, 0x25, 0x1f, 0x31, 0x0d, 0x1f, 0x0f, 0x25, 0x02];

let shown = "";
let selection = "";
let submitted = "";
let blurred = false;

interface Step {
	name: string;
	act: () => void;
	state: () => string;
	want: string;
}

const text = (): string => shown;

const steps: Step[] = [
	{ name: "typed", act: (): void => { for (const code of HELLO_WORLD) { diKey(code, 0); } }, state: text, want: "hello world" },
	{ name: "Shift+Option+Left selects a word", act: (): void => { diKey(LEFT, SHIFT | OPTION); }, state: (): string => selection, want: "6-11" },
	{ name: "Command+C copies it", act: (): void => { diKey(C, COMMAND); }, state: (): string => readClipboardText(), want: "world" },
	{ name: "Command+V pastes after it", act: (): void => { diKey(RIGHT, 0); diKey(V, COMMAND); }, state: text, want: "hello worldworld" },
	{ name: "Command+Z takes the paste back", act: (): void => { diKey(Z, COMMAND); }, state: text, want: "hello world" },
	{ name: "Shift+Command+Z does it again", act: (): void => { diKey(Z, COMMAND | SHIFT); }, state: text, want: "hello worldworld" },
	{ name: "Command+A and Command+X cut all", act: (): void => { diKey(A, COMMAND); diKey(X, COMMAND); }, state: (): string => `${shown}|${readClipboardText()}`, want: "|hello worldworld" },
	{ name: "the menu greys what an empty field cannot do", act: (): void => {}, state: menu, want: "Undo Paste" },
	{ name: "Edit > Paste", act: (): void => { diMenuClick("Edit", "Paste"); }, state: text, want: "hello worldworld" },
	{ name: "two presses select the word under them", act: (): void => { diPress(24.0, 30.0, 0); diPress(24.0, 30.0, 0); }, state: (): string => selection, want: "0-5" },
	{ name: "Option+A types its letter over it", act: (): void => { diKey(A, OPTION); }, state: text, want: "å worldworld" },
	{ name: "the menu offers all but a copy and a redo", act: (): void => {}, state: menu, want: "Undo Paste Select All" },
	{ name: "Enter submits and leaves the field", act: (): void => { diKey(ENTER, 0); }, state: (): string => `${submitted} ${blurred}`, want: "å worldworld true" },
];

function menu(): string {
	return ["Undo", "Redo", "Cut", "Copy", "Paste", "Select All"].filter((t: string): boolean => diMenuEnabled("Edit", t) === 1).join(" ");
}

const POLL_MS = 50;
const PATIENCE = 60;
// Longer than an undo step, so that no two steps here are one to undo.
const BETWEEN_MS = 600;

let failures = 0;
let kept = "";

function run(at: int32): void {
	if (at === steps.length) {
		writeClipboardText(kept);
		console.log(failures === 0 ? "PASS text field device: a keyboard, a mouse and the Edit menu edit a TextInput on Void" : `FAIL text field device: ${failures} steps`);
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
		kept = readClipboardText();
		run(0);
		return;
	}
	if (tries === 0) {
		console.log("FAIL text field device: the window did not become the key window");
		exit(1);
	}
	setTimeout((): void => { begin(tries - 1); }, 100);
}

function App(): NeonNode {
	setTimeout((): void => { begin(50); }, 500);
	return element(<Void style={{ backgroundColor: "#ffffff", padding: 10 }}>
		<TextInput autoFocus={true} style={{ height: 40, width: 360, color: "#000000" }}
			onChangeText={(t: string): void => { shown = t; }}
			onSelectionChange={(s: TextSelection): void => { selection = `${s.start}-${s.end as number}`; }}
			onSubmitEditing={(): void => { submitted = shown; }}
			onBlur={(): void => { blurred = true; }} />
	</Void>);
}

const options: DesktopOptions = { ...desktopOptions("text field", 400, 200), font: "../void/assets/font.ttf" };
exit(runWindow(options, App));
