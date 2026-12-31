// Plays an input method on the TextInputs of an iPhone app and writes what each one shows and reports, so that the UIKit and
// the SwiftUI host can be compared line by line.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { NeonEvent } from "../../src/render/event";
import { Style } from "../../src/render/style";
import { ScrollView, ScrollViewHandle, TextInput, TextInputHandle, TextSelection, View } from "../../src/components/primitives";
import { runApp } from "../../src/platform/native/host";
import { keysCompose, keysCommit, keysInsert, keysPaste, keysShown, keysPlace } from "./keys.h";

when (ios) {
	@compile("./keys.m", "-fobjc-arc");
}

const field: Style = { fontSize: 16, color: "#ffffff", backgroundColor: "#212633", borderRadius: 10, padding: 8, marginBottom: 6 };
const inputs: Map<string, TextInputHandle> = new Map();
let list: ScrollViewHandle | null = null;
const [upper, setUpper] = createSignal("");
const [chosen, setChosen] = createSignal<TextSelection>({ start: 0 });

function hear(name: string, what: string): (e: NeonEvent) => void {
	return (e: NeonEvent): void => { console.error(`  ${name} ${what} ${JSON.stringify(what === "key" ? e.key : e.value)}`); };
}
function hold(name: string): (h: TextInputHandle) => void { return (h: TextInputHandle): void => { inputs.set(name, h); }; }
function typed(name: string): (t: string) => void { return (t: string): void => { console.error(`  ${name} text ${JSON.stringify(t)}`); }; }
function moved(name: string): (s: TextSelection) => void {
	return (s: TextSelection): void => { console.error(`  ${name} caret ${String(s.start)},${String(s.end)}`); };
}

function App(): NeonNode {
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000", paddingTop: 70, paddingLeft: 8, paddingRight: 8 }}>
			<ScrollView style={{ flex: 1 }} ref={(h: ScrollViewHandle): void => { list = h; }}>
				<TextInput style={field} autoFocus placeholder="free" autoCorrect={false} ref={hold("free")} selection={chosen()} onChangeText={typed("free")}
					onFocus={hear("free", "focus")} onBlur={hear("free", "blur")} onSubmitEditing={hear("free", "submit")} onSelectionChange={moved("free")} onKeyPress={hear("free", "key")} />
				<TextInput style={field} placeholder="upper" autoCorrect={false} value={upper()} ref={hold("upper")}
					onChangeText={(t: string): void => { typed("upper")(t); setUpper(t.toUpperCase()); }} onFocus={hear("upper", "focus")} onBlur={hear("upper", "blur")} />
				<TextInput style={field} placeholder="limited" autoCorrect={false} maxLength={4} ref={hold("limited")} onChangeText={typed("limited")} />
				<TextInput style={{ ...field, maxHeight: 90 }} placeholder="notes" multiline autoCorrect={false} ref={hold("notes")} onChangeText={typed("notes")}
					onSelectionChange={moved("notes")} onLayout={(e: NeonEvent): void => { console.error(`  notes height ${String(e.height)}`); }} />
				<TextInput style={field} placeholder="secret" secureTextEntry ref={hold("secret")} onChangeText={typed("secret")} />
				<TextInput style={{ ...field, textAlign: "center" }} placeholder="centred" placeholderTextColor="#fab387" />
				<TextInput style={{ ...field, textAlign: "right", fontWeight: "bold", color: "#fab387" }} defaultValue="at the right" editable={false} />
				<TextInput style={{ ...field, writingDirection: "rtl" }} defaultValue="right to left?" />
				<TextInput style={{ ...field, writingDirection: "rtl", paddingLeft: 30 }} multiline defaultValue="right to left?" />
				<TextInput style={field} multiline placeholder="empty notes" placeholderTextColor="#fab387" />
				<View style={{ height: 900 }} />
				<TextInput style={field} placeholder="far" ref={hold("far")} onChangeText={typed("far")} onFocus={hear("far", "focus")} />
			</ScrollView>
		</View>
	);
}

const steps: (() => void)[] = [];
function step(what: string, act: () => void): void {
	steps.push((): void => {
		console.error(what);
		act();
	});
}
function compose(...texts: string[]): void {
	for (const text of texts) {
		keysCompose(text);
		console.error(`  shown ${keysShown() as string}`);
	}
}
function commit(text: string): void {
	keysCommit(text);
	console.error(`  shown ${keysShown() as string}`);
}
function focus(name: string): void { (inputs.get(name) as TextInputHandle).focus(); }

step("autoFocus", (): void => {});
step("compose free", (): void => { compose("v", "vi", "vie", "việ"); });
step("commit free", (): void => { commit("việt"); });
step("select 1,3", (): void => { setChosen({ start: 1, end: 3 }); });
step("type over it", (): void => { keysInsert("x"); });
step("compose upper", (): void => { focus("upper"); });
step("", (): void => { compose("v", "vi", "việ"); });
step("", (): void => { commit("việt"); });
step("", (): void => { compose("", "Ê"); commit("Ê"); });
step("compose limited", (): void => { focus("limited"); });
step("", (): void => { compose("n", "nh", "nhi", "nhiề", "nhiều"); });
step("", (): void => { commit("nhiều"); });
step("", (): void => { setUpper("cleared"); });
step("paste limited", (): void => {
	for (let i = 0; i < 4; i++) { keysInsert("\b"); }
	keysPaste("abcdef");
	console.error(`  shown ${keysShown() as string}`);
});
step("notes", (): void => { focus("notes"); });
step("", (): void => { compose("v", "việ"); commit("việt"); });
step("", (): void => { for (let i = 0; i < 6; i++) { keysInsert("\nline"); } });
step("", (): void => { console.error(`  place ${keysPlace() as string}`); });
step("secret", (): void => { focus("secret"); });
step("", (): void => { keysInsert("ab"); });
step("far", (): void => { focus("far"); });
step("", (): void => { keysInsert("z"); console.error(`  shown ${keysShown() as string}`); });
step("blur", (): void => { (inputs.get("far") as TextInputHandle).blur(); });
step("top", (): void => { (list as ScrollViewHandle).scrollTo({ y: 0, animated: false }); });

function run(at: number): void {
	if (at >= steps.length) {
		console.error("done");
		return;
	}
	steps[at]();
	console.error(`  shown ${keysShown() as string}`);
	setTimeout((): void => { run(at + 1); }, 700);
}
setTimeout((): void => { run(0); }, 1500);
runApp(App);
