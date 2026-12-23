import { createSignal, Accessor } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { flush } from "../../src/core/runtime";
import { render } from "../../src/render/host";
import { NeonEvent, neonEvent } from "../../src/render/event";
import { View, TextInput, TextInputHandle } from "../../src/components/primitives";
import { Show } from "../../src/macros/ui/flow";
import { createVoidHostWith, VoidHost, VoidNode } from "../../src/platform/void/host";
import { Scene2D, NodeRef, text, getChildAt } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { labelTexts } from "../../../void/src/void2d/labelText";
import { rgba, Color } from "../../../void/src/void2d/types";
import { FontId, addFont } from "../../../void/src/void2d/font";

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
	return n.ref.getChildAt(0);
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
