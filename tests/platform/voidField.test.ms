import { createSignal, Accessor } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { flush } from "../../src/core/runtime";
import { render } from "../../src/render/host";
import { NeonEvent, neonEvent, preventDefault, DOM_DELTA_PIXEL } from "../../src/render/event";
import { NeonNode } from "../../src/render/node";
import { View, TextInput, TextInputHandle, TextSelection } from "../../src/components/primitives";
import { Show } from "../../src/macros/ui/flow";
import { EditAction } from "../../src/render/editKeys";
import { targetPlatform, TargetPlatform } from "../../src/scroll/platform";
import { createVoidHostWith, VoidHost, VoidNode, CaretRect, TextClipboard, familyFont } from "../../src/platform/void/host";
import { Scene2D, NodeRef, text, getChildAt, content, local, scroll, localToGlobal, textStyle } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { xForIndex, lineBoxAt, textHeight, textLayout } from "../../../void/src/void2d/render";
import { LineBox } from "../../../void/src/void2d/textLayout";
import { labelTexts } from "../../../void/src/void2d/labelText";
import { rgba, Color, vec2, Vec2 } from "../../../void/src/void2d/types";
import { FontId, addFont, registerFace, FontStyle as FaceStyle } from "../../../void/src/void2d/font";

const FONT_PATH = "../void/assets/font.ttf";

function loadedFont(): FontId {
	const r = addFont(FONT_PATH);
	if (!r.ok) { throw new Error("the test font did not load from " + FONT_PATH + "; run from the Neon checkout root beside ../void"); }
	return r.value;
}

function host(): VoidHost {
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), loadedFont());
}

function top(vh: VoidHost): VoidNode {
	return vh.tree.childrenOf(vh.root as VoidNode)[0];
}

function field(vh: VoidHost, at: int32): VoidNode {
	return vh.tree.childrenOf(top(vh))[at];
}

function labelOf(n: VoidNode): NodeRef {
	return n.ref.getChildAt(0).getChildAt(0);
}

function shown(n: VoidNode): string {
	return labelOf(n).text();
}

function key(k: string): NeonEvent {
	const e = neonEvent("keydown");
	e.key = k;
	e.code = k;
	return e;
}

function shifted(k: string): NeonEvent {
	const e = key(k);
	e.shiftKey = true;
	return e;
}

// A key held with the modifier this platform edits with.
function command(k: string): NeonEvent {
	const e = key(k);
	if (targetPlatform() === TargetPlatform.MacOS) { e.metaKey = true; } else { e.ctrlKey = true; }
	return e;
}

function rowStart(): NeonEvent {
	return targetPlatform() === TargetPlatform.MacOS ? command("ArrowLeft") : key("Home");
}

function lit(vh: VoidHost, n: VoidNode): string {
	const t = labelTexts[vh.scene.payloads[labelOf(n).id.index]];
	return `${t.selection.start}+${t.selection.length} caret ${t.cursorIndex}`;
}

test "a secure field draws a bullet for each character and reports the text itself" {
	const vh = host();
	const [secure, setSecure] = createSignal(true);
	const seen: string[] = [];
	render(element(<TextInput defaultValue="pin" secureTextEntry={secure()} onChangeText={(t: string): void => { seen.push(t); }} />), vh.host, vh.root);
	flush();
	assert shown(top(vh)) === "•••", "the value is hidden: " + shown(top(vh));
	vh.focus(top(vh));
	vh.commitText("7");
	assert shown(top(vh)) === "••••", "what is typed is hidden: " + shown(top(vh));
	assert seen.join(",") === "pin7", "the app gets the text: " + seen.join(",");
	setSecure(false);
	flush();
	assert shown(top(vh)) === "pin7", "the app shows it when it asks to: " + shown(top(vh));
}

test "an empty secure field still draws its placeholder" {
	const vh = host();
	render(element(<TextInput secureTextEntry={true} placeholder="Password" />), vh.host, vh.root);
	flush();
	assert shown(top(vh)) === "Password", "the placeholder is not a secret: " + shown(top(vh));
}

test "defaultValue starts a field the app does not control, and never replaces a value or what was typed" {
	const vh = host();
	const [initial, setInitial] = createSignal("first");
	render(element(<View>
		<TextInput defaultValue={initial()} />
		<TextInput value="given" defaultValue={initial()} />
	</View>), vh.host, vh.root);
	flush();
	assert shown(field(vh, 0)) === "first", "the default is drawn: " + shown(field(vh, 0));
	assert shown(field(vh, 1)) === "given", "a value wins over the default: " + shown(field(vh, 1));
	vh.focus(field(vh, 0));
	vh.commitText("!");
	assert shown(field(vh, 0)) === "first!", "typing goes on from the default: " + shown(field(vh, 0));
	setInitial("second");
	flush();
	assert shown(field(vh, 0)) === "first!", "a later default leaves what was typed: " + shown(field(vh, 0));
}

test "a field that is not editable keeps its text, takes the focus and asks for no keyboard" {
	const vh = host();
	const seen: string[] = [];
	const [editable, setEditable] = createSignal(false);
	render(element(<TextInput defaultValue="keep" editable={editable()} onChangeText={(t: string): void => { seen.push(t); }} />), vh.host, vh.root);
	flush();
	vh.layout(300.0, 100.0);
	vh.focus(top(vh));
	assert vh.focused() === top(vh), "a read-only field can be focused, to select and copy";
	vh.commitText("x");
	vh.composeText("ni", 2);
	vh.textInput("y");
	vh.keyDown(key("Backspace"));
	vh.keyDown(key("Delete"));
	assert shown(top(vh)) === "keep" && seen.length === 0, "nothing changed it: " + shown(top(vh)) + " " + seen.join(",");
	assert vh.imeRect() === null, "it asks for no input method";
	setEditable(true);
	flush();
	vh.commitText("x");
	assert shown(top(vh)) === "keepx", "it takes text again: " + shown(top(vh));
	assert vh.imeRect() !== null, "and an input method";
}

test "maxLength stops what is typed at a whole character, and lets a composition finish first" {
	const vh = host();
	const seen: string[] = [];
	render(element(<TextInput maxLength={4} onChangeText={(t: string): void => { seen.push(t); }} />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	vh.commitText("abc👍");
	assert shown(top(vh)) === "abc", "an emoji that does not fit whole is left out: " + shown(top(vh));
	vh.composeText("viêt", 4);
	assert shown(top(vh)) === "abcviêt", "a composition is not cut while it is open: " + shown(top(vh));
	vh.composeText("", 0);
	vh.commitText("việt");
	assert shown(top(vh)) === "abcv", "its commit is cut: " + shown(top(vh));
	vh.commitText("z");
	assert shown(top(vh)) === "abcv", "a full field takes no more: " + shown(top(vh));
	assert seen.join(",") === "abc,abcv", "only real changes are reported: " + seen.join(",");
}

test "a maxLength past what an int32 holds cuts nothing" {
	const vh = host();
	render(element(<TextInput maxLength={Number.MAX_SAFE_INTEGER} />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	vh.commitText("abcdef");
	assert shown(top(vh)) === "abcdef", shown(top(vh));
}

test "Enter leaves a one-line field after the submit, unless blurOnSubmit is false or the submit moved the focus" {
	const vh = host();
	let log = "";
	render(element(<View>
		<TextInput value="a" onSubmitEditing={(e: NeonEvent): void => { log = log + "submit:" + e.value + " "; }} onBlur={(): void => { log = log + "blur "; }} />
		<TextInput value="b" blurOnSubmit={false} onSubmitEditing={(e: NeonEvent): void => { log = log + "submit:" + e.value + " "; }} />
		<TextInput value="c" onSubmitEditing={(e: NeonEvent): void => { vh.focus(field(vh, 0)); }} />
	</View>), vh.host, vh.root);
	flush();
	vh.focus(field(vh, 0));
	vh.keyDown(key("Enter"));
	assert log === "submit:a blur ", "submit, then blur: " + log;
	assert vh.focused() === null, "the field let the focus go";
	vh.focus(field(vh, 1));
	vh.keyDown(key("Enter"));
	assert vh.focused() === field(vh, 1), "blurOnSubmit={false} keeps it";
	vh.focus(field(vh, 2));
	vh.keyDown(key("Enter"));
	assert vh.focused() === field(vh, 0), "a submit that moves the focus is not undone";
}

test "Enter that belongs to an open composition submits nothing" {
	const vh = host();
	let submits = 0;
	render(element(<TextInput onSubmitEditing={(e: NeonEvent): void => { submits = submits + 1; }} />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	vh.composeText("ni", 2);
	const enter = key("Enter");
	enter.isComposing = true;
	vh.keyDown(enter);
	assert submits === 0 && vh.focused() === top(vh), "the input method is composing with that Enter";
	vh.composeText("", 0);
	const commits = key("Enter");
	commits.imeHandled = true;
	vh.keyDown(commits);
	vh.commitText("你");
	assert submits === 0 && shown(top(vh)) === "你", "the Enter that ends a composition submits nothing either: " + shown(top(vh));
	vh.keyDown(key("Enter"));
	assert submits === 1, "the next one does";
}

test "autoFocus takes the focus once the field is on screen, at the start and in content shown later" {
	const vh = host();
	const [open, setOpen] = createSignal(false);
	const seen: string[] = [];
	render(element(<View>
		<TextInput autoFocus={true} />
		<Show when={open()}><View><TextInput autoFocus={true} onChangeText={(t: string): void => { seen.push(t); }} /></View></Show>
	</View>), vh.host, vh.root);
	flush();
	assert vh.focused() === field(vh, 0), "the first field has the focus";
	setOpen(true);
	flush();
	vh.commitText("u");
	assert seen.join(",") === "u", "the field shown later took the focus: " + seen.join(",");
}

test "a focus asked for in a ref, before the field is on screen, is kept" {
	const vh = host();
	const [open, setOpen] = createSignal(false);
	const seen: string[] = [];
	let handle: TextInputHandle | null = null;
	render(element(<View>
		<Show when={open()}><TextInput ref={(f: TextInputHandle): void => { handle = f; f.focus(); }} onChangeText={(t: string): void => { seen.push(t); }} /></Show>
	</View>), vh.host, vh.root);
	setOpen(true);
	flush();
	assert (handle as TextInputHandle).isFocused(), "the handle says so";
	vh.commitText("u");
	assert seen.join(",") === "u", "typed text reaches it: " + seen.join(",");
	setOpen(false);
	flush();
	assert vh.focused() === null, "a field that is gone holds no focus";
}

test "the caret takes the text's colour" {
	const vh = host();
	const [color, setColor] = createSignal("#112233");
	render(element(<TextInput style={{ color: color() }} />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	const caret = (): Color => labelTexts[vh.scene.payloads[labelOf(top(vh)).id.index]].cursorColor;
	assert Math.round(caret().r * 255.0) === 17 && Math.round(caret().b * 255.0) === 51, "the caret is #112233, not white: " + caret().r.toString();
	setColor("#ff0000");
	flush();
	assert caret().r === 1.0 && caret().g === 0.0, "and follows it";
}

test "Shift and the arrows select, the selection is drawn in place of the caret, and typing replaces it" {
	const vh = host();
	let log = "";
	render(element(<TextInput defaultValue="abc" onChangeText={(t: string): void => { log = log + t + " "; }}
		onSelectionChange={(s: TextSelection): void => { log = log + `${s.start}-${s.end as number} `; }} />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	assert lit(vh, top(vh)) === "3+0 caret 3", "a caret at the end: " + lit(vh, top(vh));
	vh.keyDown(shifted("ArrowLeft"));
	vh.keyDown(shifted("ArrowLeft"));
	assert lit(vh, top(vh)) === "1+2 caret -1", "bc is selected: " + lit(vh, top(vh));
	vh.setWindowFocus(false);
	assert lit(vh, top(vh)) === "1+0 caret -1", "a window behind shows neither: " + lit(vh, top(vh));
	vh.setWindowFocus(true);
	vh.commitText("X");
	assert shown(top(vh)) === "aX", "typing replaced it: " + shown(top(vh));
	assert log === "2-3 1-3 aX 2-2 ", "the app hears each change once: " + log;
}

test "select all with this platform's key, then typing, renames" {
	const vh = host();
	render(element(<TextInput value="hello" />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	vh.keyDown(command("a"));
	assert lit(vh, top(vh)) === "0+5 caret -1", "all of it: " + lit(vh, top(vh));
	vh.commitText("greeting");
	assert shown(top(vh)) === "greeting", shown(top(vh));
}

test "an app's selection is shown and typed over, and is not reported back to it" {
	const vh = host();
	const [selection, setSelection] = createSignal<TextSelection>({ start: 0, end: 5 });
	let heard = "";
	render(element(<TextInput value="hello" selection={selection()}
		onSelectionChange={(s: TextSelection): void => { heard = heard + `${s.start}-${s.end as number} `; }} />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	assert lit(vh, top(vh)) === "0+5 caret -1", "the whole name: " + lit(vh, top(vh));
	setSelection({ start: 1, end: 3 });
	flush();
	assert lit(vh, top(vh)) === "1+2 caret -1" && heard === "", "follows the app in silence: " + lit(vh, top(vh)) + " " + heard;
	vh.commitText("i");
	assert shown(top(vh)) === "hilo" && heard === "2-2 ", "then the user moves it: " + heard;
}

test "a value the app rewrites leaves the caret as far from the end" {
	const vh = host();
	const [value, setValue] = createSignal("abcd");
	render(element(<TextInput value={value()} />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	vh.keyDown(key("ArrowLeft"));
	setValue("ABCD-X");
	flush();
	assert lit(vh, top(vh)) === "5+0 caret 5", "one before the end, still: " + lit(vh, top(vh));
}

test "text longer than its field scrolls to show the caret, and is cut at the padding" {
	const vh = host();
	render(element(<TextInput style={{ width: 80, height: 24, paddingLeft: 10, paddingRight: 10 }} />), vh.host, vh.root);
	flush();
	vh.layout(300.0, 100.0);
	vh.focus(top(vh));
	vh.commitText("a long line that does not fit");
	const at = vh.imeRect() as CaretRect;
	assert at.x <= 70.0 && at.x > 60.0, "the caret is at the right edge: " + at.x.toString();
	const box = top(vh).ref.getChildAt(0);
	assert box.content().w === 60.0 && box.local().x === 10.0, "cut to the room between the paddings: " + box.content().w.toString();
	vh.keyDown(rowStart());
	assert (vh.imeRect() as CaretRect).x === 10.0, "the start is shown again: " + (vh.imeRect() as CaretRect).x.toString();
	vh.keyDown(command("a"));
	vh.commitText("ab");
	assert box.scroll().x === 0.0, "a text that fits is not scrolled: " + box.scroll().x.toString();
}

test "a read-only field selects and stays as it is, and a secure one is one word" {
	const vh = host();
	render(element(<View>
		<TextInput value="keep" editable={false} />
		<TextInput defaultValue="two words" secureTextEntry={true} />
	</View>), vh.host, vh.root);
	flush();
	vh.focus(field(vh, 0));
	vh.keyDown(command("a"));
	vh.keyDown(key("Backspace"));
	assert shown(field(vh, 0)) === "keep" && lit(vh, field(vh, 0)) === "0+4 caret -1", "selected, not deleted: " + lit(vh, field(vh, 0));
	vh.focus(field(vh, 1));
	const word = key("Backspace");
	if (targetPlatform() === TargetPlatform.MacOS) { word.altKey = true; } else { word.ctrlKey = true; }
	vh.keyDown(word);
	assert shown(field(vh, 1)) === "", "nothing tells where its words end: " + shown(field(vh, 1));
}

test "copy, cut and paste go through the window's clipboard, with this platform's keys" {
	const vh = host();
	let held = "";
	vh.useClipboard({ write: (t: string): boolean => { held = t; return true; }, read: (): string => held });
	const seen: string[] = [];
	render(element(<TextInput defaultValue="one" onChangeText={(t: string): void => { seen.push(t); }} />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	vh.keyDown(command("c"));
	assert held === "", "nothing selected, nothing copied";
	vh.keyDown(command("a"));
	vh.keyDown(command("c"));
	assert held === "one" && seen.length === 0, "a copy leaves the text: " + held;
	vh.keyDown(shifted("ArrowLeft"));
	vh.keyDown(command("x"));
	assert held === "on" && shown(top(vh)) === "e", "a cut takes it: " + held + " " + shown(top(vh));
	vh.keyDown(command("v"));
	vh.keyDown(command("v"));
	assert shown(top(vh)) === "onone", "a paste puts it at the caret: " + shown(top(vh));
	assert seen.join(",") === "e,one,onone", "each change is reported once: " + seen.join(",");
}

test "a pasted text of several rows is joined into one, and cut at maxLength" {
	const vh = host();
	render(element(<View>
		<TextInput />
		<TextInput maxLength={5} />
		<TextInput value="keep" editable={false} />
	</View>), vh.host, vh.root);
	flush();
	vh.focus(field(vh, 0));
	vh.pasteText("a\r\nb\nc");
	assert shown(field(vh, 0)) === "a b c", shown(field(vh, 0));
	vh.focus(field(vh, 1));
	vh.pasteText("abcdefgh");
	assert shown(field(vh, 1)) === "abcde", shown(field(vh, 1));
	vh.focus(field(vh, 2));
	vh.pasteText("x");
	assert shown(field(vh, 2)) === "keep", "a read-only field takes no paste";
}

test "a secure field gives nothing to the clipboard, and a cut the system refuses keeps the text" {
	const vh = host();
	let held = "before";
	let takes = true;
	vh.useClipboard({ write: (t: string): boolean => { if (takes) { held = t; } return takes; }, read: (): string => held });
	render(element(<View>
		<TextInput defaultValue="secret" secureTextEntry={true} />
		<TextInput defaultValue="text" />
	</View>), vh.host, vh.root);
	flush();
	vh.focus(field(vh, 0));
	vh.keyDown(command("a"));
	vh.keyDown(command("c"));
	vh.keyDown(command("x"));
	assert held === "before" && shown(field(vh, 0)) === "••••••", "no copy and no cut: " + held;
	takes = false;
	vh.focus(field(vh, 1));
	vh.keyDown(command("a"));
	vh.keyDown(command("x"));
	assert shown(field(vh, 1)) === "text", "what was not copied is not lost: " + shown(field(vh, 1));
}

test "undo and redo bring back what was typed, and the app hears both" {
	const vh = host();
	const seen: string[] = [];
	const [value, setValue] = createSignal("start");
	render(element(<TextInput value={value()} onChangeText={(t: string): void => { seen.push(t); setValue(t); }} />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	vh.keyDown(command("z"));
	assert shown(top(vh)) === "start" && seen.length === 0, "the app's first text is not a step: " + shown(top(vh));
	vh.commitText("!");
	flush();
	vh.keyDown(command("z"));
	flush();
	assert shown(top(vh)) === "start", "typing undone: " + shown(top(vh));
	const redo = command("Z");
	redo.shiftKey = true;
	vh.keyDown(redo);
	flush();
	assert shown(top(vh)) === "start!", "and redone: " + shown(top(vh));
	assert seen.join(",") === "start!,start,start!", seen.join(",");
}

test "a composed word is one step, and a composition in progress is none" {
	const vh = host();
	render(element(<TextInput defaultValue="a " />), vh.host, vh.root);
	flush();
	vh.focus(top(vh));
	vh.composeText("viê", 3);
	vh.keyDown(command("z"));
	assert shown(top(vh)) === "a viê", "the input method has the keys: " + shown(top(vh));
	vh.composeText("", 0);
	vh.commitText("việt");
	vh.keyDown(command("z"));
	assert shown(top(vh)) === "a ", "the word goes whole: " + shown(top(vh));
}

// The window's point a third of the way into the character at `index`.
function pointAt(n: VoidNode, index: int32): Vec2 {
	const label = labelOf(n);
	const x = label.xForIndex(index);
	const next = label.xForIndex(index + 1);
	return label.localToGlobal(vec2(x + (next - x) * 0.3, 4.0));
}

const LEFT = 1 as int32;
const SHIFT = 1.0;

function press(vh: VoidHost, n: VoidNode, index: int32, mods: number = 0.0): void {
	const p = pointAt(n, index);
	const _took = vh.pointerDown(p.x, p.y, LEFT, mods);
}

function release(vh: VoidHost, n: VoidNode, index: int32): void {
	const p = pointAt(n, index);
	const _took = vh.pointerUp(p.x, p.y, LEFT);
}

test "a press puts the caret under the pointer, and a drag selects from there" {
	const vh = host();
	render(element(<TextInput defaultValue="hello there" style={{ width: 200, height: 24, paddingLeft: 10 }} />), vh.host, vh.root);
	flush();
	vh.layout(300.0, 100.0);
	const n = top(vh);
	press(vh, n, 3);
	assert lit(vh, n) === "3+0 caret 3", "before the second l: " + lit(vh, n);
	const to = pointAt(n, 7);
	const _moved = vh.pointerMove(to.x, to.y, LEFT, true);
	assert lit(vh, n) === "3+4 caret -1", "dragged on: " + lit(vh, n);
	const back = pointAt(n, 1);
	const _back = vh.pointerMove(back.x, back.y, LEFT, true);
	assert lit(vh, n) === "1+2 caret -1", "and back past where it began: " + lit(vh, n);
	release(vh, n, 1);
	const _after = vh.pointerMove(to.x, to.y, 0 as int32, false);
	assert lit(vh, n) === "1+2 caret -1", "a released button selects no more: " + lit(vh, n);
}

test "shift and a press select up to the pointer" {
	const vh = host();
	render(element(<TextInput defaultValue="hello there" style={{ width: 200, height: 24 }} />), vh.host, vh.root);
	flush();
	vh.layout(300.0, 100.0);
	const n = top(vh);
	press(vh, n, 2);
	release(vh, n, 2);
	press(vh, n, 8, SHIFT);
	release(vh, n, 8);
	assert lit(vh, n) === "2+6 caret -1", "from the caret to the press: " + lit(vh, n);
}

test "two quick presses select a secure field's one word" {
	const vh = host();
	render(element(<View>
		<TextInput defaultValue="two words" style={{ width: 200, height: 24 }} />
		<TextInput defaultValue="two words" secureTextEntry={true} style={{ width: 200, height: 24 }} />
	</View>), vh.host, vh.root);
	flush();
	vh.layout(300.0, 100.0);
	const secret = field(vh, 1);
	for (let i = 0; i < 2; i += 1) {
		press(vh, secret, 5);
		release(vh, secret, 5);
	}
	assert lit(vh, secret) === "0+9 caret -1", "nothing tells where its words end: " + lit(vh, secret);
}

test "a text field shows the text cursor, unless its style names another" {
	const vh = host();
	const shownCursors: string[] = [];
	vh.onCursor((c: string): void => { shownCursors.push(c); });
	render(element(<View>
		<TextInput style={{ width: 200, height: 24 }} />
		<TextInput style={{ width: 200, height: 24, cursor: "pointer" }} />
	</View>), vh.host, vh.root);
	flush();
	vh.layout(300.0, 100.0);
	const _first = vh.pointerMove(20.0, 10.0, 0 as int32, false);
	const _second = vh.pointerMove(20.0, 34.0, 0 as int32, false);
	const _out = vh.pointerMove(20.0, 90.0, 0 as int32, false);
	assert shownCursors.join(",") === "text,pointer,default", shownCursors.join(",");
}

test "two quick presses select a word, a drag goes on by words, and three select the row" {
	const vh = host();
	render(element(<TextInput defaultValue="one two three" style={{ width: 200, height: 24 }} />), vh.host, vh.root);
	flush();
	vh.layout(300.0, 100.0);
	const n = top(vh);
	press(vh, n, 6);
	release(vh, n, 6);
	press(vh, n, 6);
	assert lit(vh, n) === "4+3 caret -1", "two, pressed on its last letter: " + lit(vh, n);
	const on = pointAt(n, 9);
	const _on = vh.pointerMove(on.x, on.y, LEFT, true);
	assert lit(vh, n) === "4+9 caret -1", "to the end of three: " + lit(vh, n);
	const back = pointAt(n, 1);
	const _back = vh.pointerMove(back.x, back.y, LEFT, true);
	assert lit(vh, n) === "0+7 caret -1", "to the start of one, two still held: " + lit(vh, n);
	release(vh, n, 6);
	press(vh, n, 6);
	assert lit(vh, n) === "0+13 caret -1", "the whole row: " + lit(vh, n);
}

test "a menu hears what the focused field can do, and its items do it" {
	const vh = host();
	const told: string[] = [];
	let held = "";
	vh.useClipboard({ write: (t: string): boolean => { held = t; return true; }, read: (): string => held });
	vh.onEditCommands((commands: EditAction[]): void => { told.push(commands.map((a: EditAction): string => a.toString()).join(" ")); });
	render(element(<View>
		<TextInput defaultValue="one" />
		<TextInput defaultValue="secret" secureTextEntry={true} />
		<TextInput value="fixed" editable={false} />
	</View>), vh.host, vh.root);
	flush();
	vh.editCommand(EditAction.SelectAll);
	assert told.length === 0, "no field has the focus: " + told.join(",");
	vh.focus(field(vh, 0));
	vh.editCommand(EditAction.SelectAll);
	vh.editCommand(EditAction.Cut);
	assert held === "one" && shown(field(vh, 0)) === "", "cut from the menu: " + held;
	vh.editCommand(EditAction.Undo);
	assert shown(field(vh, 0)) === "one", "and undone: " + shown(field(vh, 0));
	assert told.join(",") === "Paste SelectAll,Cut Copy Paste SelectAll,Undo Paste,Redo Cut Copy Paste SelectAll", told.join(",");
	told.length = 0;
	vh.focus(field(vh, 1));
	vh.editCommand(EditAction.SelectAll);
	vh.focus(field(vh, 2));
	vh.editCommand(EditAction.SelectAll);
	vh.focus(null);
	assert told.join(",") === "Paste SelectAll,SelectAll,Copy SelectAll,", "a secure field copies nothing, a read-only one changes nothing: " + told.join(",");
}

test "a menu hears that the focused field is gone from the screen" {
	const vh = host();
	const [there, setThere] = createSignal(true);
	const told: string[] = [];
	vh.onEditCommands((commands: EditAction[]): void => { told.push(commands.map((a: EditAction): string => a.toString()).join(" ")); });
	render(element(<View><Show when={there()}><TextInput defaultValue="one" /></Show></View>), vh.host, vh.root);
	flush();
	vh.focus(field(vh, 0));
	setThere(false);
	flush();
	assert told.join(",") === "Paste SelectAll,", told.join(",");
}

function area(vh: VoidHost, app: NeonNode): VoidNode {
	render(app, vh.host, vh.root);
	flush();
	vh.layout(300.0, 200.0);
	return top(vh);
}

function rowsOf(n: VoidNode): string {
	const l = labelOf(n).textLayout();
	return l.lines.map((b: LineBox): string => `${b.indexStart}-${b.indexEnd}`).join(" ");
}

test "Enter begins a row in a multiline field, which submits and leaves only when blurOnSubmit asks" {
	const vh = host();
	let log = "";
	const n = area(vh, element(<TextInput multiline={true} style={{ width: 200 }} onChangeText={(t: string): void => { log += t + ";"; }}
		onSubmitEditing={(): void => { log += "submit;"; }} />));
	vh.focus(n);
	vh.commitText("a");
	vh.keyDown(key("Enter"));
	vh.commitText("b");
	assert shown(n) === "a\nb" && log === "a;a\n;a\nb;", "a row, no submit: " + log;
	const other = host();
	let done = "";
	const m = area(other, element(<TextInput multiline={true} blurOnSubmit={true} defaultValue="x" onSubmitEditing={(): void => { done += "submit;"; }}
		onBlur={(): void => { done += "blur;"; }} />));
	other.focus(m);
	other.keyDown(key("Enter"));
	assert shown(m) === "x" && done === "submit;blur;", "asked to: " + done;
}

test "a field without a height is as high as its text, one row at least, and a multiline one grows with its rows" {
	const vh = host();
	render(element(<View>
		<TextInput style={{ width: 200, paddingTop: 5, paddingBottom: 5 }} />
		<TextInput multiline={true} style={{ width: 200 }} />
	</View>), vh.host, vh.root);
	flush();
	vh.layout(300.0, 200.0);
	const row = labelOf(field(vh, 0)).lineBoxAt(0).height;
	const high = (at: int32): float32 => field(vh, at).ref.content().h;
	assert Math.abs(high(0) - row - 10.0) < 1.01, `one row and its padding: ${high(0)} for a row of ${row}`;
	assert Math.abs(high(1) - row) < 1.01, "one row while empty: " + high(1).toString();
	vh.focus(field(vh, 1));
	vh.pasteText("a\r\nb\rc");
	vh.layout(300.0, 200.0);
	assert shown(field(vh, 1)) === "a\nb\nc", "every kind of line end is a row's: " + shown(field(vh, 1));
	assert Math.abs(high(1) - row * 3.0) < 1.01, `three rows: ${high(1)} for rows of ${row}`;
}

test "Up and Down keep the place on the row across a shorter one, and end at the text's ends" {
	const vh = host();
	const n = area(vh, element(<TextInput multiline={true} defaultValue={"abcdef\nab\nabcdef"} style={{ width: 200, height: 100 }} />));
	vh.focus(n);
	vh.keyDown(key("ArrowUp"));
	assert lit(vh, n) === "9+0 caret 9", "the end of the short row: " + lit(vh, n);
	vh.keyDown(key("ArrowUp"));
	assert lit(vh, n) === "6+0 caret 6", "and where it began: " + lit(vh, n);
	vh.keyDown(key("ArrowUp"));
	assert lit(vh, n) === "0+0 caret 0", "above the first row, the start: " + lit(vh, n);
	vh.keyDown(shifted("ArrowDown"));
	assert lit(vh, n) === "0+9 caret -1", "Shift selects to the same place a row down: " + lit(vh, n);
	vh.keyDown(shifted("ArrowDown"));
	vh.keyDown(shifted("ArrowDown"));
	assert lit(vh, n) === "0+16 caret -1", "past the last row, the end: " + lit(vh, n);
}

test "at a wrap the caret is on the row it came along" {
	const vh = host();
	const n = area(vh, element(<TextInput multiline={true} defaultValue="abcdefghijklmnopqrstuvwxyz" style={{ width: 80, height: 100 }} />));
	vh.focus(n);
	const label = labelOf(n);
	const second = label.lineBoxAt(26).indexStart;
	assert label.textLayout().lines.length > 2, "a word wider than the field breaks: " + rowsOf(n);
	vh.keyDown(command(targetPlatform() === TargetPlatform.MacOS ? "ArrowUp" : "Home"));
	const end = targetPlatform() === TargetPlatform.MacOS ? command("ArrowRight") : key("End");
	const start = targetPlatform() === TargetPlatform.MacOS ? command("ArrowLeft") : key("Home");
	vh.keyDown(end);
	const upper = vh.imeRect() as CaretRect;
	assert upper.x > 40.0 && upper.y < label.lineBoxAt(0).height, `the end of the first row, not the start of the next: ${upper.x}, ${upper.y}`;
	vh.keyDown(start);
	assert (vh.imeRect() as CaretRect).x === 0.0 && (vh.imeRect() as CaretRect).y < 1.0, "back to its start";
	vh.keyDown(key("ArrowDown"));
	const lower = vh.imeRect() as CaretRect;
	assert lower.x === 0.0 && lower.y > 1.0, `the start of the second row: ${lower.x}, ${lower.y}`;
	assert second > 0, "the last row begins past the first: " + second.toString();
}

test "rows past a field's height scroll to show the caret, and by the wheel until its limit" {
	const vh = host();
	const n = area(vh, element(<TextInput multiline={true} defaultValue={"a\nb\nc\nd\ne\nf\ng\nh"} style={{ width: 200, height: 50 }} />));
	const box = n.ref.getChildAt(0);
	assert box.scroll().y === 0.0, "a field nobody types in shows its first rows";
	vh.focus(n);
	const last = labelOf(n).textHeight() - 50.0;
	assert Math.abs(box.scroll().y - last) < 0.01, `the caret's row is shown: ${box.scroll().y} of ${last}`;
	assert !vh.wheel(10.0, 10.0, 0.0, -10.0, DOM_DELTA_PIXEL), "at its limit the wheel goes on";
	assert vh.wheel(10.0, 10.0, 0.0, 10.0, DOM_DELTA_PIXEL) && Math.abs(box.scroll().y - last + 10.0) < 0.01, "back by ten: " + box.scroll().y.toString();
	vh.layout(300.0, 200.0);
	assert Math.abs(box.scroll().y - last + 10.0) < 0.01, "a layout leaves it there: " + box.scroll().y.toString();
}

test "a press lands on the row under it, and three take its paragraph with its line end" {
	const vh = host();
	const n = area(vh, element(<TextInput multiline={true} defaultValue={"one two\nthree"} style={{ width: 200, height: 100 }} />));
	const row = labelOf(n).lineBoxAt(0).height;
	const at = labelOf(n).localToGlobal(vec2(labelOf(n).xForIndex(9) + 1.0, row * 1.5));
	const click = (): void => {
		const _down = vh.pointerDown(at.x, at.y, LEFT);
		const _up = vh.pointerUp(at.x, at.y, LEFT);
	};
	click();
	assert lit(vh, n) === "9+0 caret 9", "in three: " + lit(vh, n);
	const first = pointAt(n, 1);
	for (let i = 0; i < 3; i += 1) {
		const _down = vh.pointerDown(first.x, first.y, LEFT);
		const _up = vh.pointerUp(first.x, first.y, LEFT);
	}
	assert lit(vh, n) === "0+8 caret -1", "the first paragraph: " + lit(vh, n);
}

test "a press in a field that was scrolled nowhere is placed on what was shown, not where the focus would scroll" {
	const vh = host();
	const n = area(vh, element(<TextInput defaultValue="a long line that does not fit in its field" style={{ width: 100, height: 24 }} />));
	press(vh, n, 3);
	release(vh, n, 3);
	assert lit(vh, n) === "3+0 caret 3" && n.ref.getChildAt(0).scroll().x === 0.0, "where it was pressed: " + lit(vh, n);
}

test "a field draws in its style's family and weight, and in the area's own face without them" {
	const vh = host();
	registerFace(FONT_PATH, "Field Family", 700, FaceStyle.Normal);
	const [named, setNamed] = createSignal(true);
	render(element(<TextInput defaultValue="a" style={named() ? { fontFamily: "Field Family", fontWeight: "bold" } : {}} />), vh.host, vh.root);
	flush();
	const font = labelOf(top(vh)).textStyle().font;
	const bold = familyFont("Field Family", 700, false);
	assert bold.ok && font === bold.value, "the family's bold";
	setNamed(false);
	flush();
	assert labelOf(top(vh)).textStyle().font !== font, "the area's face again";
}

test "onKeyDown that prevents the default keeps the key's edit, submit and paste from the field" {
	const vh = host();
	const log: string[] = [];
	let prevents = true;
	const _none = vh.useClipboard({ write: (t: string): boolean => true, read: (): string => "pasted" });
	render(element(<View onKeyDown={(e: NeonEvent): void => { if (prevents) { e.preventDefault(); } }}>
		<TextInput defaultValue="ab" onChangeText={(t: string): void => { log.push(t); }}
			onSubmitEditing={(): void => { log.push("submitted"); }} />
	</View>), vh.host, vh.root);
	vh.focus(field(vh, 0));
	const keys = (): void => {
		vh.keyDown(key("Backspace"));
		vh.keyDown(command("v"));
		vh.keyDown(key("Enter"));
	};
	keys();
	assert log.length === 0 && shown(field(vh, 0)) === "ab", log.join("|");
	prevents = false;
	keys();
	assert log.join("|") === "a|apasted|submitted", log.join("|");
}
