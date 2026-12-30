// Text inputs on the SwiftUI host: a name, a limited code, a password and a note of several lines. What each one reports
// is written under them.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { Style } from "../../src/render/style";
import { useKeyboard, useSafeAreaInsets } from "../../src/render/environment";
import { Pressable, ScrollView, Text, TextInput, TextInputHandle, TextSelection, View } from "../../src/components/primitives";
import { runApp } from "../../src/platform/native/host";
import "../../src/platform/swiftui/library";

const field: Style = { fontSize: 16, color: "#ffffff", backgroundColor: "#212633", borderRadius: 10, padding: 8, marginBottom: 6 };

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const keyboard = useKeyboard();
	const [name, setName] = createSignal("");
	const [heard, setHeard] = createSignal("nothing yet");
	let code: TextInputHandle | null = null;
	const hear = (what: string): void => { console.error(what); setHeard(what); };
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000", paddingTop: insets().top, paddingLeft: 8, paddingRight: 8 }}>
			<ScrollView style={{ flex: 1 }}>
				<TextInput
					style={field} accessibilityLabel="name" placeholder="Name" placeholderTextColor="#7f8aa3" value={name()} autoCorrect={false}
					onChangeText={(t: string): void => { setName(t.toUpperCase()); hear(`name ${t}`); }}
					onFocus={(): void => { hear("name focus"); }} onBlur={(): void => { hear("name blur"); }}
					onSubmitEditing={(): void => { hear("name submit"); (code as TextInputHandle).focus(); }}
				/>
				<TextInput
					style={field} accessibilityLabel="code" placeholder="Code, 4 at most" keyboardType="number-pad" maxLength={4} ref={(h: TextInputHandle): void => { code = h; }}
					onChangeText={(t: string): void => { hear(`code ${t}`); }} onFocus={(): void => { hear("code focus"); }}
				/>
				<TextInput style={field} accessibilityLabel="password" placeholder="Password" secureTextEntry onChangeText={(t: string): void => { hear(`password ${t}`); }} />
				<TextInput
					style={field} accessibilityLabel="note" placeholder="Note" multiline defaultValue="first line" autoCorrect={false}
					onChangeText={(t: string): void => { hear(`note ${JSON.stringify(t)}`); }}
					onSelectionChange={(s: TextSelection): void => { console.error(`note caret ${String(s.start)}`); }}
				/>
				<Pressable style={{ height: 34, borderRadius: 10, justifyContent: "center", alignItems: "center", backgroundColor: "#fab387" }} onPress={(): void => { setName(""); hear("cleared"); }}>
					<Text style={{ fontSize: 15, color: "#11111b" }}>Clear</Text>
				</Pressable>
				<Text style={{ fontSize: 13, color: "#a8b2c7", marginTop: 6 }}>{heard()}, keyboard {String(keyboard().height)}</Text>
				<View style={{ height: 900 }} />
			</ScrollView>
		</View>
	);
}

runApp(App);
