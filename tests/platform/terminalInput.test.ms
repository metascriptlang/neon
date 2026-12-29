import { createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { NeonEvent, stopPropagation, preventDefault } from "../../src/render/event";
import { View, Text, TextInput, Pressable } from "../../src/components/primitives";
import { framePending, setFrameDriver } from "../../src/animation/frame";
import { TerminalRun, runTerminal } from "../../src/platform/terminal/run";
import { ENTER_INPUT, RESTORE_INPUT, ENTER, RESTORE } from "../../src/platform/terminal/screen";
import { FakeSurface, ManualTerminal } from "./terminalHarness";

const FRAME_MS = 16;
const ESCAPE_MS = 50;
const TAB = "\t";
const BACK_TAB = "\x1b[Z";
const LEFT = "\x1b[D";
const RIGHT = "\x1b[C";
const HOME = "\x1b[H";
const END = "\x1b[F";
const DELETE = "\x1b[3~";

class Log {
	lines: string[] = [];
}

function start(app: NeonNode, columns: int32 = 30, rows: int32 = 8): [TerminalRun, FakeSurface, ManualTerminal] {
	setFrameDriver(null);
	const fake = new FakeSurface(columns, rows);
	const terminal = new ManualTerminal();
	const run = runTerminal(app, { surface: fake.surface(), clock: terminal.clock(), frameMs: FRAME_MS });
	return [run, fake, terminal];
}

function press(fake: FakeSurface, terminal: ManualTerminal, text: string): void {
	fake.type(text);
	terminal.advance(FRAME_MS);
}

function marked(fake: FakeSurface, row: int32): boolean {
	return fake.screen.snapshot().split("\n")[row].startsWith("<7>");
}

function Buttons(log: Log): NeonNode {
	return <View>
		<Pressable onPress={(e: NeonEvent): void => { log.lines.push("press A"); }}><Text>A</Text></Pressable>
		<Pressable onPress={(e: NeonEvent): void => { log.lines.push("press B"); }}><Text>B</Text></Pressable>
	</View>;
}

test "tab walks the focusable nodes in tree order, shows the focus, and wraps both ways" {
	const log = new Log();
	const [run, fake, terminal] = start(Buttons(log));
	assert !marked(fake, 0) && !marked(fake, 1), "nothing is focused at the start";
	press(fake, terminal, TAB);
	assert marked(fake, 0) && !marked(fake, 1), "the first Tab focuses the first Pressable: " + fake.screen.snapshot();
	press(fake, terminal, TAB);
	assert !marked(fake, 0) && marked(fake, 1), "the second Tab moves to the next";
	press(fake, terminal, TAB);
	assert marked(fake, 0), "it wraps to the first";
	press(fake, terminal, BACK_TAB);
	assert marked(fake, 1), "shift-Tab wraps back to the last";
	press(fake, terminal, BACK_TAB);
	assert marked(fake, 0), "and walks backwards";
	assert terminal.pending() === 0, "an idle app sleeps";
	run.stop();
}

test "enter and space press the focused Pressable, and nothing else does" {
	const log = new Log();
	const [run, fake, terminal] = start(Buttons(log));
	press(fake, terminal, "\r");
	assert log.lines.length === 0, "Enter with nothing focused presses nothing";
	press(fake, terminal, TAB);
	press(fake, terminal, "\r");
	press(fake, terminal, " ");
	press(fake, terminal, TAB);
	press(fake, terminal, "\r");
	press(fake, terminal, "x");
	assert log.lines.join(",") === "press A,press A,press B", log.lines.join(",");
	run.stop();
}

test "a left click presses the Pressable under the cell and focuses it" {
	const log = new Log();
	const [run, fake, terminal] = start(Buttons(log));
	press(fake, terminal, "\x1b[<0;1;2M");
	assert log.lines.join(",") === "press B", "row 2 is the second button: " + log.lines.join(",");
	assert marked(fake, 1), "the click focused it";
	press(fake, terminal, "\x1b[<0;1;2m");
	press(fake, terminal, "\x1b[<0;20;7M");
	press(fake, terminal, "\x1b[<2;1;1M");
	assert log.lines.length === 1, "a release, a click on nothing and a right click press nothing";
	run.stop();
}

function Form(log: Log): NeonNode {
	const [name, setName] = createSignal<string>("");
	return <View>
		<TextInput
			value={name}
			placeholder="your name"
			onChangeText={(t: string): void => { log.lines.push("text " + t); setName(t); }}
			onSubmitEditing={(e: NeonEvent): void => { log.lines.push("submit " + e.value); }}
			onFocus={(e: NeonEvent): void => { log.lines.push("focus"); }}
			onBlur={(e: NeonEvent): void => { log.lines.push("blur"); }}
			onSelectionChange={(s: { start: number; end?: number | null }): void => { log.lines.push("caret " + s.start.toString()); }}
		/>
		<Pressable onPress={(e: NeonEvent): void => { log.lines.push("press"); }}><Text>go</Text></Pressable>
	</View>;
}

test "typing reaches a focused TextInput: insert, caret moves, backspace and delete, with the events" {
	const log = new Log();
	const [run, fake, terminal] = start(Form(log));
	assert fake.screen.text(0) === "your name", "an empty input shows its placeholder: " + fake.screen.text(0);
	press(fake, terminal, "abc");
	assert fake.screen.text(0) === "your name", "keys go nowhere before the input is focused";
	press(fake, terminal, TAB);
	assert log.lines.join(",") === "focus", log.lines.join(",");
	assert fake.screen.snapshot().split("\n")[0].startsWith("<7> <2>your name"), "the empty focused input shows a caret before the placeholder: " + fake.screen.snapshot().split("\n")[0];
	press(fake, terminal, "héy");
	assert fake.screen.text(0) === "h\u00e9y", "typed text appears: [" + fake.screen.text(0) + "]";
	assert fake.screen.snapshot().split("\n")[0].indexOf("<7> ") >= 0, "with the caret drawn as a reversed cell";
	assert log.lines.slice(1).filter((l: string): boolean => l.startsWith("text ")).join(",") === "text h,text hé,text héy", log.lines.join(",");
	press(fake, terminal, LEFT);
	press(fake, terminal, LEFT);
	press(fake, terminal, "X");
	assert fake.screen.text(0).startsWith("hXéy"), "insertion lands at the caret: " + fake.screen.text(0);
	press(fake, terminal, "\x7f");
	press(fake, terminal, "\x7f");
	assert fake.screen.text(0).startsWith("éy"), "backspace removes before the caret: " + fake.screen.text(0);
	press(fake, terminal, HOME);
	press(fake, terminal, DELETE);
	assert fake.screen.text(0).startsWith("y"), "delete removes under the caret: " + fake.screen.text(0);
	press(fake, terminal, END);
	press(fake, terminal, "!");
	press(fake, terminal, RIGHT);
	assert fake.screen.text(0).startsWith("y!"), "right at the end stays put: " + fake.screen.text(0);
	assert log.lines.indexOf("caret 0") >= 0, "caret moves report onSelectionChange";
	press(fake, terminal, "\r");
	assert log.lines[log.lines.length - 1] === "submit y!", "Enter submits the text: " + log.lines[log.lines.length - 1];
	press(fake, terminal, TAB);
	assert log.lines[log.lines.length - 1] === "blur", "Tab leaves the input with a blur";
	run.stop();
}

test "an emoji is one character to backspace and to the arrows" {
	const log = new Log();
	const [run, fake, terminal] = start(Form(log));
	press(fake, terminal, TAB);
	press(fake, terminal, "a😀b");
	press(fake, terminal, LEFT);
	press(fake, terminal, "\x7f");
	assert fake.screen.text(0).startsWith("ab"), "one backspace takes the whole emoji: " + fake.screen.text(0);
	run.stop();
}

test "a bracketed paste inserts verbatim, newlines become spaces in a single line" {
	const log = new Log();
	const [run, fake, terminal] = start(Form(log));
	press(fake, terminal, TAB);
	press(fake, terminal, "\x1b[200~one é\ntwo \x1b[A 😀\x1b[201~");
	const lastText = log.lines.filter((l: string): boolean => l.startsWith("text ")).pop() as string;
	assert lastText === "text one é two \x1b[A 😀", "the paste is one change, text kept as typed: " + JSON.stringify(lastText);
	assert log.lines.filter((l: string): boolean => l.startsWith("text ")).length === 1, "one onChangeText for the whole paste";
	run.stop();
}

test "an arrow split across two reads still moves the caret, and a lone escape settles after the timeout" {
	const log = new Log();
	const [run, fake, terminal] = start(
		<TextInput
			defaultValue="abc"
			onKeyDown={(e: NeonEvent): void => { log.lines.push("down " + e.key); }}
			onSelectionChange={(s: { start: number; end?: number | null }): void => { log.lines.push("caret " + s.start.toString()); }}
		/>
	);
	press(fake, terminal, TAB);
	fake.typeBytes([0x1b]);
	terminal.advance(10);
	assert log.lines.length === 0, "an escape alone waits: " + log.lines.join(",");
	fake.typeBytes([0x5b, 0x44]);
	terminal.advance(FRAME_MS);
	assert log.lines.join(",") === "down ArrowLeft,caret 2", log.lines.join(",");
	assert terminal.pending() === 0, "the escape timer was cancelled once the sequence completed";
	fake.typeBytes([0x1b]);
	terminal.advance(ESCAPE_MS - 1);
	assert log.lines.length === 2, "not yet at 49 ms";
	terminal.advance(1);
	assert log.lines[2] === "down Escape", "a lone escape arrives after the timeout: " + log.lines.join(",");
	run.stop();
}

test "ctrl-c takes the interrupt path and reaches no handler" {
	const log = new Log();
	const [run, fake, terminal] = start(
		<TextInput onKeyDown={(e: NeonEvent): void => { log.lines.push("down " + e.key); }} />
	);
	press(fake, terminal, TAB);
	press(fake, terminal, "\x03");
	assert fake.interrupts === 1, "the surface was asked to interrupt once";
	assert log.lines.length === 0, "the app never sees the key";
	run.stop();
}

test "a handler that stops the key keeps Tab from moving the focus" {
	const [run, fake, terminal] = start(
		<View>
			<TextInput onKeyDown={(e: NeonEvent): void => { stopPropagation(e); }} />
			<Pressable><Text>go</Text></Pressable>
		</View>
	);
	press(fake, terminal, TAB);
	press(fake, terminal, TAB);
	assert !marked(fake, 1), "the Pressable stays unfocused";
	run.stop();
}

test "maxLength cuts typed and pasted text at a character, and secureTextEntry paints bullets" {
	const [run, fake, terminal] = start(
		<View>
			<TextInput maxLength={4} />
			<TextInput secureTextEntry={true} defaultValue="pwé" />
		</View>
	);
	press(fake, terminal, TAB);
	press(fake, terminal, "\x1b[200~ab😀😀z\x1b[201~");
	assert fake.screen.text(0).startsWith("ab😀"), "the paste stops before a character that does not fit: " + fake.screen.text(0);
	press(fake, terminal, "q");
	press(fake, terminal, "r");
	assert fake.screen.text(0).startsWith("ab😀"), "typing past the limit adds nothing: " + fake.screen.text(0);
	assert fake.screen.text(1) === "•••", "a secret input paints one bullet per character: " + fake.screen.text(1);
	run.stop();
}

test "a multiline input takes Enter as a newline and paints each line" {
	const [run, fake, terminal] = start(<TextInput multiline={true} />);
	press(fake, terminal, TAB);
	press(fake, terminal, "ab\rcd");
	assert fake.screen.text(0) === "ab" && fake.screen.text(1).startsWith("cd"), fake.screen.text(0) + "|" + fake.screen.text(1);
	run.stop();
}

test "the input modes are on while the app runs and off after, and input false leaves them alone" {
	const log = new Log();
	const [run, fake, terminal] = start(Buttons(log));
	assert fake.writes[0] === ENTER_INPUT && fake.restore === RESTORE_INPUT, "input apps enter and restore with paste and mouse modes";
	assert fake.screen.bracketedPaste && fake.screen.mouseButtons && fake.screen.mouseSgr && fake.inputOn, "the terminal reports clicks and pastes, and the keyboard is read";
	run.stop();
	assert fake.writes[fake.writes.length - 1] === RESTORE_INPUT, "stop restores last";
	assert !fake.screen.bracketedPaste && !fake.screen.mouseButtons && !fake.screen.mouseSgr && !fake.inputOn, "all input modes are off and the keyboard is released";

	setFrameDriver(null);
	const quiet = new FakeSurface(30, 8);
	const clock = new ManualTerminal();
	const display = runTerminal(<Text>hi</Text>, { surface: quiet.surface(), clock: clock.clock(), input: false });
	assert quiet.writes[0] === ENTER && quiet.restore === RESTORE, "a display-only app leaves paste and mouse modes alone";
	assert !quiet.inputOn && !quiet.screen.bracketedPaste, "and reads no keyboard";
	display.stop();
}

test "an error in a handler gives the terminal back and reports the error" {
	const [run, fake, terminal] = start(
		<Pressable onPress={(e: NeonEvent): void => { throw new Error("boom in a press"); }}><Text>go</Text></Pressable>
	);
	press(fake, terminal, TAB);
	let thrown = "";
	try { fake.type("\r"); } catch (e) { thrown = String(e); }
	assert thrown.indexOf("boom in a press") >= 0, "the surface was told the error: " + thrown;
	assert fake.writes[fake.writes.length - 1] === RESTORE_INPUT && !fake.inputOn && !fake.attached, "the terminal was restored and the keyboard released";
	assert terminal.pending() === 0 && !framePending(), "no timer survives";
	run.stop();
}

test "readline's keys move and erase by word and by row, and a letter goes with its accent" {
	let text = "";
	const [run, fake, terminal] = start(<TextInput onChangeText={(t: string): void => { text = t; }} />);
	press(fake, terminal, TAB);
	press(fake, terminal, "one two three");
	press(fake, terminal, "\x1bb");
	press(fake, terminal, "\x17");
	assert text === "one three", "Alt+B, then Ctrl+W takes the word before: " + text;
	press(fake, terminal, "\x1b[1;5D");
	press(fake, terminal, "\x04");
	assert text === "ne three", "Ctrl+Left, then Ctrl+D takes the letter after: " + text;
	press(fake, terminal, "\x1bf");
	press(fake, terminal, "\x0b");
	assert text === "ne", "Alt+F, then Ctrl+K takes the rest of the row: " + text;
	press(fake, terminal, "e\u0301");
	press(fake, terminal, "\x7f");
	assert text === "ne", "Backspace takes the letter with its accent: " + text;
	press(fake, terminal, "\x15");
	assert text === "", "Ctrl+U takes what is before: " + text;
	run.stop();
}

test "Up and Down of a multiline input keep their column across a shorter row, and a one-line input leaves them alone" {
	const carets: number[] = [];
	const [run, fake, terminal] = start(<TextInput multiline={true} defaultValue={"abcdef\nab\nabcdef"}
		onSelectionChange={(s: { start: number; end?: number | null }): void => { carets.push(s.start); }} />);
	press(fake, terminal, TAB);
	for (const k of ["\x1b[A", "\x1b[A", "\x1b[A", "\x1b[B", "\x01"]) { press(fake, terminal, k); }
	assert carets.join(",") === "9,6,0,9,7", "short row, full row, the start, the same column again, the row's start: " + carets.join(",");
	run.stop();
	const heard: number[] = [];
	const [one, screen, clock] = start(<TextInput defaultValue="abc" onSelectionChange={(s: { start: number; end?: number | null }): void => { heard.push(s.start); }} />);
	press(screen, clock, TAB);
	press(screen, clock, "\x1b[A");
	assert heard.length === 0, "Up is the app's: " + heard.join(",");
	one.stop();
}

test "an input that is not editable takes no text and loses none" {
	const changes: string[] = [];
	const [run, fake, terminal] = start(<TextInput defaultValue="keep" editable={false} onChangeText={(t: string): void => { changes.push(t); }} />);
	press(fake, terminal, TAB);
	press(fake, terminal, "x");
	press(fake, terminal, "\x7f");
	press(fake, terminal, "\x1b[200~paste\x1b[201~");
	assert changes.length === 0 && fake.screen.text(0).startsWith("keep"), changes.join(",");
	run.stop();
}

test "onKeyDown that prevents the default keeps a key from the field, and Tab from moving the focus" {
	const log = new Log();
	let prevents = false;
	const [run, fake, terminal] = start(<View>
		<TextInput onKeyDown={(e: NeonEvent): void => { if (prevents) { e.preventDefault(); } }}
			onKeyPress={(e: NeonEvent): void => { log.lines.push("key " + e.key); }}
			onChangeText={(t: string): void => { log.lines.push("text " + t); }}
			onBlur={(e: NeonEvent): void => { log.lines.push("blur"); }} />
		<Pressable><Text>go</Text></Pressable>
	</View>);
	press(fake, terminal, TAB);
	press(fake, terminal, "a");
	prevents = true;
	press(fake, terminal, "b");
	press(fake, terminal, TAB);
	prevents = false;
	press(fake, terminal, "c");
	press(fake, terminal, TAB);
	assert log.lines.join(",") === "key a,text a,key c,text ac,key Tab,blur", log.lines.join(",");
	run.stop();
}
