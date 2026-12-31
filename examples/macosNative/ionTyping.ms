// What ionInput leaves out of a TextInput on macOS: autoFocus, the selection both ways, a composition past maxLength, a capped
// multiline input that scrolls, a padding that takes the click, Tab, and an input scrolled away while it is typed in.
//   out/macosIonTyping --check    exits 0 when every expectation holds; AppKit fails Tab and the composition past maxLength
import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";
import { createStyles } from "../../src/macros/ui/style";
import { createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { NeonEvent } from "../../src/render/event";
import { ScrollView, ScrollViewHandle, TextInput, TextInputHandle, TextSelection, View } from "../../src/components/primitives";
import { harnessIsCheck, harnessExpectCount, harnessSample, harnessPostKeys, harnessClick, harnessCompose, harnessCommit, harnessFocusedText, harnessAccessibility } from "./harness.h";
import { exit } from "std/process";

when (macos) {
	@compile("./harness.m", "-fobjc-arc");
}

const styles = createStyles({
	base: { flex: 1, backgroundColor: "#101820" },
	list: { flex: 1 },
	input: { width: 300, marginLeft: 20, marginTop: 20, backgroundColor: "#ffffff", color: "#101820", fontSize: 20, padding: 12 },
	right: { width: 300, marginLeft: 20, marginTop: 20, backgroundColor: "#ffffff", color: "#c0392b", fontSize: 20, padding: 12, textAlign: "right" },
	notes: { width: 300, marginLeft: 20, marginTop: 20, maxHeight: 80, backgroundColor: "#ffffff", color: "#101820", fontSize: 20, padding: 12 },
	gap: { height: 900 },
});

const TITLE = "Neon typing on Ion";
const said: string[] = [];
const texts: Map<string, string> = new Map();
let caret = "";
let notesHeight: number = 0;
let first: TextInputHandle | null = null;
let far: TextInputHandle | null = null;
let list: ScrollViewHandle | null = null;
const [chosen, setChosen] = createSignal<TextSelection>({ start: 0 });
const [kept, setKept] = createSignal("");

function hear(what: string): (e: NeonEvent) => void {
	return (e: NeonEvent): void => { said.push(what); };
}
function typed(name: string): (t: string) => void {
	return (t: string): void => { texts.set(name, t); };
}
function textOf(name: string): string { return texts.has(name) ? texts.get(name) as string : "<none>"; }

function App(): NeonNode {
	return <View style={styles.base}>
		<ScrollView style={styles.list} ref={(h: ScrollViewHandle): void => { list = h; }}>
			<TextInput style={styles.input} accessibilityLabel="First" autoFocus={true} autoCorrect={false} selection={chosen()} ref={(h: TextInputHandle): void => { first = h; }} onChangeText={typed("first")}
				onFocus={hear("first focus")} onBlur={hear("first blur")} onSelectionChange={(s: TextSelection): void => { caret = `${s.start},${s.end}`; }} />
			<TextInput style={styles.right} autoCorrect={false} maxLength={4} blurOnSubmit={false} onChangeText={typed("limited")} onFocus={hear("limited focus")} onBlur={hear("limited blur")} onSubmitEditing={hear("limited submit")} />
			<TextInput style={styles.notes} autoCorrect={false} multiline={true} value={kept()} onChangeText={(t: string): void => {
				typed("notes")(t);
				setKept(t);
			}} onLayout={(e: NeonEvent): void => { notesHeight = e.height; }} onFocus={hear("notes focus")} onBlur={hear("notes blur")} />
			<View style={styles.gap} />
			<TextInput style={styles.input} autoCorrect={false} ref={(h: TextInputHandle): void => { far = h; }} onChangeText={typed("far")} onFocus={hear("far focus")} onBlur={hear("far blur")} />
		</ScrollView>
	</View>;
}

const check = harnessIsCheck() !== 0;
let failures = 0;
function expect(what: string, ok: boolean, detail: string): void {
	console.log(`${ok ? "ok  " : "FAIL"} ${what}: ${detail}`);
	if (!ok) { failures += 1; }
}
function heard(): string {
	const all = said.join(" ");
	said.length = 0;
	return all;
}

const steps: (() => void)[] = [];
function run(at: number): void {
	if (at >= steps.length) {
		console.log(`failures ${failures}`);
		exit(failures);
		return;
	}
	steps[at]();
	setTimeout((): void => { run(at + 1); }, 500);
}

steps.push((): void => {
	expect("autoFocus", heard() === "first focus" && harnessFocusedText(TITLE) === 1, `focused text ${harnessFocusedText(TITLE)}`);
	harnessPostKeys(TITLE, "abcd");
});
steps.push((): void => {
	expect("typed", textOf("first") === "abcd" && caret === "4,4", `${textOf("first")} at ${caret}`);
	console.log(`spoken: ${harnessAccessibility(TITLE, "First") as string}`);
	setChosen({ start: 1, end: 3 });
});
steps.push((): void => { harnessPostKeys(TITLE, "x"); });
steps.push((): void => {
	expect("a key takes the place of the selection the program set", textOf("first") === "axd" && caret === "2,2", `${textOf("first")} at ${caret}`);
	harnessPostKeys(TITLE, "\t");
});
steps.push((): void => {
	const all = heard();
	expect("Tab goes to the next input", all === "first blur limited focus", all);
	harnessClick(TITLE, 200, 110);
});
steps.push((): void => {
	heard();
	harnessPostKeys(TITLE, "ab");
});
steps.push((): void => {
	harnessCompose(TITLE, "nhie");
	harnessCompose(TITLE, "nhiê");
	expect("a composition is not told or cut", textOf("limited") === "ab", textOf("limited"));
	harnessCommit(TITLE, "nhiều");
});
steps.push((): void => {
	expect("maxLength holds once it is over", textOf("limited") === "abnh", textOf("limited"));
	harnessExpectCount("aligned to the right", 220, 98, 98, 30, 192, 57, 43, 60, 20, 100000);
	harnessExpectCount("nothing at its left", 22, 98, 150, 30, 192, 57, 43, 60, 0, 0);
	failures += harnessSample(TITLE);
	harnessPostKeys(TITLE, "\n");
});
steps.push((): void => {
	const all = heard();
	expect("blurOnSubmit false keeps the focus", all === "limited submit" && harnessFocusedText(TITLE) === 1, all);
	harnessClick(TITLE, 24, 166);
});
steps.push((): void => {
	const all = heard();
	expect("a click on the padding", all === "limited blur notes focus", all);
	harnessPostKeys(TITLE, "1\n2\n3\n4\n5\n6");
});
steps.push((): void => {
	expect("a capped multiline input", textOf("notes") === "1\n2\n3\n4\n5\n6" && notesHeight === 80, `${JSON.stringify(textOf("notes"))}, ${notesHeight} high`);
	harnessExpectCount("scrolled to the caret", 30, 172, 100, 56, 16, 24, 32, 60, 20, 100000);
	failures += harnessSample(TITLE);
	(list as ScrollViewHandle).scrollTo({ y: 700, animated: false });
});
steps.push((): void => { harnessPostKeys(TITLE, "7"); });
steps.push((): void => {
	const all = heard();
	expect("an input scrolled away goes on taking keys", textOf("notes") === "1\n2\n3\n4\n5\n67" && all === "", `${JSON.stringify(textOf("notes"))} ${all}`);
	(first as TextInputHandle).focus();
});
steps.push((): void => { harnessPostKeys(TITLE, "y"); });
steps.push((): void => {
	const all = heard();
	expect("focus() reaches an input off the screen", all === "notes blur first focus" && textOf("first") === "y", `${textOf("first")} ${all}`);
	(far as TextInputHandle).focus();
});
steps.push((): void => { harnessPostKeys(TITLE, "z"); });
steps.push((): void => {
	const all = heard();
	expect("and one never shown", all === "first blur far focus" && textOf("far") === "z", `${textOf("far")} ${all}`);
	(far as TextInputHandle).blur();
});
steps.push((): void => {
	const all = heard();
	expect("blur()", all === "far blur" && harnessFocusedText(TITLE) === 0, all);
	(list as ScrollViewHandle).scrollTo({ y: 0, animated: false });
});
steps.push((): void => {
	harnessExpectCount("the inputs came back with their text", 30, 24, 280, 40, 16, 24, 32, 60, 30, 100000);
	failures += harnessSample(TITLE);
	expect("and without the focus", heard() === "" && harnessFocusedText(TITLE) === 0, `focused text ${harnessFocusedText(TITLE)}`);
});

const options = nativeWindowOptions(TITLE, 480, 320);
options.topmost = check;
exit(runNativeWindow(options, App, check ? (): void => {
	setTimeout((): void => { run(0); }, 700);
} : null));
