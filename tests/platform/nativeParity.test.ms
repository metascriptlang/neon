import { runApp } from "../../src/platform/native/host";
import "../../src/platform/native/switch";
import "../../src/platform/native/activityIndicator";
import "../../src/platform/native/modal";
import { createSignal } from "../../src/core/signal";
import { flush, resetErrorHalt } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Text, View, TextInput, TextSelection, Pressable } from "../../src/components/primitives";
import { NeonEvent } from "../../src/render/event";
import { TextAlign } from "../../src/render/style";
import { StatusBar } from "../../src/components/statusBar";
import { SafeAreaView } from "../../src/components/safeAreaView";
import { useSafeAreaInsets } from "../../src/render/environment";
import { NeonNode } from "../../src/render/node";
import { nmTeardown, nmSystemInsets, nmTextVisualY, nmTextWidth, nmLabelProp, nmHasLabel, nmAnyProp, nmViewsCreated, nmFacesRegistered, nmTagWithProp, nmTouch, nmTap, nmLastInputTag, nmLayoutHeight, nmControl, nmProp, nmAppLog, nmAppLogClear, nmAppEvent, nmLastPressableTag, nmTextVisualX, nmLoop } from "./nativeBridgeMock.h";
import { ImageLoader } from "../../src/components/image";
import { Dialog } from "../../src/components/dialog";
import { Button } from "../../src/components/button";
import { TouchableNativeFeedback, NativeFeedback } from "../../src/components/touchable";
import { FontFace, FontFaces } from "../../src/render/fontFaces";
import { GalleryApp } from "../../examples/components/gallery";

test "the native host publishes how far the unsafe areas reach into its root, and a translucent StatusBar takes the root edge to edge" {
	const insets = useSafeAreaInsets();
	const [clear, setClear] = createSignal(false);
	const app = (): NeonNode => <SafeAreaView style={{ flex: 1 }}>
		<StatusBar translucent={clear()} />
		<Text>safe</Text>
	</SafeAreaView>;
	runApp(app);
	nmSystemInsets(47, 0, 34, 0);
	const inside = `${insets().top}/${insets().bottom} ${nmTextVisualY("safe")}`;
	setClear(true);
	flush();
	const edge = `${insets().top}/${insets().bottom} ${nmTextVisualY("safe")}`;
	setClear(false);
	flush();
	const back = `${insets().top}/${insets().bottom} ${nmTextVisualY("safe")}`;
	nmTeardown();
	nmSystemInsets(0, 0, 0, 0);
	assert inside === "0/0 0", "a root inside the safe area reports no insets: " + inside;
	assert edge === "47/34 47", "edge to edge, SafeAreaView pads by the reported insets: " + edge;
	assert back === "0/0 0", "back inside the safe area: " + back;
}

test "a native Text sends its textAlign to the label and stretches across its column whatever its alignment" {
	const [align, setAlign] = createSignal<string>("center");
	const app = (): NeonNode => <View style={{ width: 300 }}>
		<Text style={{ textAlign: align() as TextAlign }}>mid</Text>
		<Text>plain</Text>
	</View>;
	runApp(app);
	const centred = `${nmLabelProp("mid", "textAlign") as string} ${nmTextWidth("mid")}`;
	setAlign("right");
	flush();
	const right = `${nmLabelProp("mid", "textAlign") as string} ${nmTextWidth("mid")}`;
	setAlign("left");
	flush();
	const left = `${nmLabelProp("mid", "textAlign") as string} ${nmTextWidth("mid")}`;
	const plain = `${nmLabelProp("plain", "textAlign") as string} ${nmTextWidth("plain")}`;
	nmTeardown();
	assert centred === "center 300", "centred: " + centred;
	assert right === "right 300", "right: " + right;
	assert left === "left 300", "left stretches across the column as in React Native: " + left;
	assert plain === "<unset> 300", "an unaligned label sends nothing and stretches: " + plain;
}

function anyProp(name: string): string {
	return nmAnyProp(name) as string;
}

function appLog(): string {
	return nmAppLog() as string;
}

function prop(tag: int32, name: string): string {
	return nmProp(tag, name) as string;
}

function labelProp(text: string, name: string): string {
	return nmLabelProp(text, name) as string;
}

test "a nested native Text is a styled span of its outer label, and a pressable span takes the press" {
	const [name, setName] = createSignal("Ada");
	const [bold, setBold] = createSignal(true);
	let log = "";
	const field = "\u001f";
	const record = "\u001e";
	const app = (): NeonNode => <View>
		<Text style={{ color: "#ffffff", fontSize: 15 }}>Hi <Text style={{ fontWeight: bold() ? "bold" : "normal", color: "#ff0000" }}>{name()}</Text>, see <Text style={{ textDecorationLine: "underline" }} onPress={(): void => { log += "link;"; }}>terms</Text>.</Text>
	</View>;
	runApp(app);
	const shown = nmHasLabel("Hi Ada, see terms.");
	const spans = labelProp("Hi Ada, see terms.", "textSpans");
	const labels = nmViewsCreated();
	setName("Grace");
	flush();
	const renamed = nmHasLabel("Hi Grace, see terms.");
	setBold(false);
	flush();
	const plain = labelProp("Hi Grace, see terms.", "textSpans");
	const label = nmTagWithProp("textSpans", plain);
	const fields = plain.split(record)[3].split(field);
	const link = parseInt(fields[7]) as int32;
	nmTouch(link, 0);
	nmTouch(link, 1);
	nmTouch(link, 2);
	nmTeardown();
	assert shown === 1 && renamed === 1, `one label shows every run in order: ${shown} ${renamed}`;
	assert label !== link && link > 0, `the label carries a tag of its own, the span another: ${label} ${link}`;
	assert spans === "Hi " + field + "#ffffff" + field + "15" + field + "0" + field + "0" + field + "0" + field + "0" + field + "0"
		+ record + "Ada" + field + "#ff0000" + field + "15" + field + "1" + field + "0" + field + "0" + field + "0" + field + "0"
		+ record + ", see " + field + "#ffffff" + field + "15" + field + "0" + field + "0" + field + "0" + field + "0" + field + "0"
		+ record + "terms" + field + "#ffffff" + field + "15" + field + "0" + field + "0" + field + "1" + field + "0" + field + link.toString()
		+ record + "." + field + "#ffffff" + field + "15" + field + "0" + field + "0" + field + "0" + field + "0" + field + "0", "runs: " + spans;
	assert plain.indexOf("Grace" + field + "#ff0000" + field + "15" + field + "0") >= 0, "the span restyles: " + plain;
	assert log === "link;", "the pressed span fires its own onPress: " + log;
}

test "a native Text refuses a decoration line style its platform text stack does not draw" {
	let refused = "";
	try {
		runApp((): NeonNode => <View><Text>a <Text style={{ textDecorationLine: "underline", textDecorationStyle: "wavy" }}>b</Text></Text></View>);
	} catch (e) { refused = e.toString(); }
	nmTeardown();
	assert refused.indexOf("wavy") >= 0 && refused.indexOf("is not drawn by the platform text stacks yet") >= 0, "wavy: " + refused;
	refused = "";
	try {
		runApp((): NeonNode => <View><Text>a <Text style={{ textDecorationLine: "underline", textDecorationColor: "#ff0000" }}>b</Text></Text></View>);
	} catch (e) { refused = e.toString(); }
	nmTeardown();
	assert refused.indexOf("textDecorationColor") >= 0 && refused.indexOf("is not drawn by the platform text stacks yet") >= 0, "colour: " + refused;
	refused = "";
	try {
		runApp((): NeonNode => <View><Text style={{ textDecorationLine: "underline overline" }}>b</Text></View>);
	} catch (e) { refused = e.toString(); }
	nmTeardown();
	assert refused.indexOf("overline") >= 0 && refused.indexOf("is not drawn by the platform text stacks yet") >= 0, "overline: " + refused;
}

test "a native Text sends its fontFamily to its label, a span may not change the family, and a family list is refused" {
	const [family, setFamily] = createSignal("Consolas");
	runApp((): NeonNode => <View><Text style={{ fontFamily: family() }}>mono</Text></View>);
	const first = labelProp("mono", "fontFamily");
	setFamily("Cascadia Code");
	flush();
	const second = labelProp("mono", "fontFamily");
	nmTeardown();
	assert first === "Consolas" && second === "Cascadia Code", `the label's family follows the style: ${first} ${second}`;
	let refused = "";
	try {
		runApp((): NeonNode => <View><Text style={{ fontFamily: "Consolas" }}>a <Text style={{ fontFamily: "Georgia", color: "#ff0000" }}>b</Text></Text></View>);
	} catch (e) { refused = e.toString(); }
	nmTeardown();
	assert refused.indexOf("a span changes fontFamily") >= 0, "a span's own family: " + refused;
	refused = "";
	try {
		runApp((): NeonNode => <View><Text style={{ fontFamily: "Consolas, Segoe UI Symbol" }}>a</Text></View>);
	} catch (e) { refused = e.toString(); }
	nmTeardown();
	resetErrorHalt();
	assert refused.indexOf("is a family list") >= 0, "a family list: " + refused;
}

test "a family FontFaces declares reaches the platform once, under a name of its own, and only inside it" {
	const files: FontFace[] = [{ family: "Vollkorn", src: "../void/assets/font.ttf" }];
	const before = nmFacesRegistered();
	const app = (): NeonNode => <View>
		<FontFaces faces={files}><View>
			<Text style={{ fontFamily: "Vollkorn" }}>first</Text>
			<Text style={{ fontFamily: "Vollkorn" }}>second</Text>
			<Text style={{ fontFamily: "Georgia" }}>installed</Text>
		</View></FontFaces>
		<Text style={{ fontFamily: "Vollkorn" }}>outside</Text>
	</View>;
	runApp(app);
	const first = labelProp("first", "fontFamily");
	const second = labelProp("second", "fontFamily");
	const others = `${labelProp("installed", "fontFamily")} ${labelProp("outside", "fontFamily")}`;
	nmTeardown();
	runApp(app);
	const again = labelProp("first", "fontFamily");
	nmTeardown();
	assert first.startsWith("Vollkorn ") && second === first && again === first, `one name: ${first} ${second} ${again}`;
	assert others === "Georgia Vollkorn", others;
	assert nmFacesRegistered() - before === 1, `registered ${nmFacesRegistered() - before} times`;
}

test "a native multiline TextInput without a height grows with its text up to maxHeight" {
	const [notes, setNotes] = createSignal("");
	const app = (): NeonNode => <View style={{ width: 200 }}>
		<TextInput multiline={true} value={notes()} accessibilityLabel="growing notes" onChangeText={(t: string): void => { setNotes(t); }} style={{ maxHeight: 80 }} onLayout={(e: NeonEvent): void => {}} />
		<TextInput multiline={true} value={notes()} style={{ height: 40 }} />
	</View>;
	runApp(app);
	const field = nmTagWithProp("accessibilityLabel", "growing notes");
	const empty = nmLayoutHeight(field);
	nmControl(field, 0, "a line of text that wraps");
	nmLoop();
	const typed = nmLayoutHeight(field);
	setNotes("a very long note that wraps over many lines in a two hundred point wide field");
	flush();
	const capped = nmLayoutHeight(field);
	setNotes("");
	flush();
	const cleared = nmLayoutHeight(field);
	nmTeardown();
	assert empty === 21 && typed === 42, `one line, then two: ${empty} ${typed}`;
	assert capped === 80, "maxHeight caps the growth: " + capped.toString();
	assert cleared === 21, "shrinks back: " + cleared.toString();
}

test "a native TextInput writes its selection and reports the native one" {
	const [sel, setSel] = createSignal<TextSelection>({ start: 1, end: 3 });
	let seen = "";
	const app = (): NeonNode => <View>
		<TextInput value="hello" selection={sel()} onSelectionChange={(s: TextSelection): void => { seen = `${s.start}-${s.end}`; }} />
	</View>;
	runApp(app);
	const field = nmLastInputTag();
	const written = prop(field, "selection");
	setSel({ start: 4, end: null });
	flush();
	const caret = prop(field, "selection");
	nmControl(field, 9, "2,5");
	nmTeardown();
	assert written === "1,3" && caret === "4,4", `written ${written} ${caret}`;
	assert seen === "2-5", "reported: " + seen;
}

test "ImageLoader.getSize on the native host asks the app channel and settles on its image event" {
	const app = (): NeonNode => <View />;
	runApp(app);
	nmAppLogClear();
	let got = "";
	ImageLoader.getSize("https://x/a.png", (w: number, h: number): void => { got = `${w}x${h}`; }, (e: Error): void => { got = "failed " + e.message; });
	const log = appLog();
	const id = log.substring(log.indexOf("(") + 1, log.indexOf("\u001f"));
	nmAppEvent(8, id + "\u001f600\u001f240\u001f");
	const ok = got;
	ImageLoader.getSize("https://x/b.png", (w: number, h: number): void => { got = "wrong"; }, (e: Error): void => { got = "failed " + e.message; });
	const second = appLog();
	const next = second.substring(second.lastIndexOf("(") + 1, second.lastIndexOf("\u001f"));
	nmAppEvent(8, next + "\u001f0\u001f0\u001fHTTP 404");
	nmTeardown();
	assert log === "image.size(" + id + "\u001fhttps://x/a.png)", "asked: " + log;
	assert ok === "600x240", "size: " + ok;
	assert got === "failed HTTP 404", "failure: " + got;
}

test "a native Pressable writes hitSlop per edge and its Android ripple through the prop channel" {
	const [bottom, setBottom] = createSignal(8);
	const app = (): NeonNode => <View>
		<Pressable hitSlop={{ top: 4, bottom: bottom() }} android_ripple={{ color: "#33000000" }} onPress={(e: NeonEvent): void => {}}><Text>edge</Text></Pressable>
	</View>;
	runApp(app);
	const button = nmLastPressableTag();
	const first = prop(button, "hitSlop");
	setBottom(12);
	flush();
	const second = prop(button, "hitSlop");
	const ripple = prop(button, "androidRipple");
	nmTeardown();
	assert first === "4,0,8,0" && second === "4,0,12,0", `per edge: ${first} ${second}`;
	assert ripple === "#33000000,false,,false,", "ripple: " + ripple;
}

test "a native TouchableNativeFeedback sends its background and foreground through the prop channel" {
	const [foreground, setForeground] = createSignal(false);
	const app = (): NeonNode => <View>
		<TouchableNativeFeedback useForeground={foreground()} onPress={(e: NeonEvent): void => {}}><Text>theme</Text></TouchableNativeFeedback>
	</View>;
	runApp(app);
	const button = nmLastPressableTag();
	const first = prop(button, "androidRipple");
	setForeground(true);
	flush();
	const second = prop(button, "androidRipple");
	nmTeardown();
	runApp((): NeonNode => <View>
		<TouchableNativeFeedback background={NativeFeedback.Ripple("#33112233", true, 20)} onPress={(e: NeonEvent): void => {}}><Text>ripple</Text></TouchableNativeFeedback>
	</View>);
	const ripple = prop(nmLastPressableTag(), "androidRipple");
	nmTeardown();
	assert first === ",false,,false,selectableItemBackground", "default is the theme selectable background: " + first;
	assert second === ",false,,true,selectableItemBackground", "useForeground follows its signal: " + second;
	assert ripple === "#33112233,true,20,false,", "Ripple: " + ripple;
}

test "a native Pressable writes the RN accessibility props and an accessibility action reaches onAccessibilityAction with its name" {
	const [now, setNow] = createSignal(3);
	let log = "";
	const app = (): NeonNode => <View>
		<Pressable role="slider" accessibilityValue={{ min: 0, max: 10, now: now(), text: "three, of ten" }}
			accessibilityLiveRegion="assertive" importantForAccessibility="no-hide-descendants" accessibilityHint="Drag to change"
			accessibilityActions={[{ name: "increment" }, { name: "magicTap", label: "Open it" }]} tabIndex={0}
			onAccessibilityAction={(e: NeonEvent): void => { log += e.value + ";"; }}
			onPress={(e: NeonEvent): void => {}}><Text>slide</Text></Pressable>
	</View>;
	runApp(app);
	const slider = nmLastPressableTag();
	const first = [prop(slider, "role"), prop(slider, "accessibilityValue"), prop(slider, "accessibilityLiveRegion"),
		prop(slider, "importantForAccessibility"), prop(slider, "accessibilityHint"), prop(slider, "accessibilityActions"),
		prop(slider, "focusable")].join("|");
	setNow(4);
	flush();
	const second = prop(slider, "accessibilityValue");
	nmControl(slider, 15, "increment");
	nmControl(slider, 15, "magicTap");
	nmLoop();
	nmTeardown();
	assert first === "slider|0,10,3,three, of ten|assertive|no-hide-descendants|Drag to change|increment\nmagicTap\tOpen it|true", first;
	assert second === "0,10,4,three, of ten", second;
	assert log === "increment;magicTap;", "the action name is the event value: " + log;
}

test "the native back press closes a shown Dialog through BackHandler" {
	const [open, setOpen] = createSignal(true);
	let log = "";
	const app = (): NeonNode => <View style={{ flex: 1 }}>
		<Dialog visible={open()} title="Leave?" onDismiss={(): void => { log += "dismiss;"; setOpen(false); }} />
	</View>;
	runApp(app);
	const consumed = nmAppEvent(1, "");
	nmLoop();
	const after = nmAppEvent(1, "");
	nmLoop();
	nmTeardown();
	assert consumed === 1 && log === "dismiss;", `consumed and dismissed: ${consumed} ${log}`;
	assert after === 0, "the next back press goes to the platform: " + after.toString();
}

test "the gallery's parity screen mounts natively and drives its rows" {
	runApp(GalleryApp);
	nmSystemInsets(59, 0, 34, 0);
	nmTap(nmTagWithProp("accessibilityLabel", "Open parity screen"));
	nmLoop();
	const opened = nmHasLabel("status: parity screen");
	const joined = nmHasLabel("Terms apply to this gallery.");
	nmTap(nmTagWithProp("accessibilityLabel", "Edge to edge"));
	nmLoop();
	const edge = nmHasLabel("insets 59/34 · bar shown · image loading");
	nmTap(nmTagWithProp("accessibilityLabel", "Inside safe area"));
	nmLoop();
	const inside = nmHasLabel("insets 0/0 · bar shown · image loading");
	nmTap(nmTagWithProp("accessibilityLabel", "Slop target"));
	nmLoop();
	const slop = nmHasLabel("status: slop pressed");
	nmTap(nmTagWithProp("accessibilityLabel", "Open dialog"));
	nmLoop();
	const back = nmAppEvent(1, "");
	nmLoop();
	const dismissed = nmHasLabel("status: dialog dismissed");
	nmTeardown();
	nmSystemInsets(0, 0, 0, 0);
	assert opened === 1 && joined === 1, `parity screen with one joined label: ${opened} ${joined}`;
	assert edge === 1 && inside === 1, `edge to edge publishes the insets: ${edge} ${inside}`;
	assert slop === 1, "the slop target presses";
	assert back === 1 && dismissed === 1, `back dismisses the dialog: ${back} ${dismissed}`;
}

test "a centred label in a centring parent keeps its text's width as its text arrives" {
	const [label, setLabel] = createSignal("");
	const app = (): NeonNode => <View style={{ width: 300 }}>
		<Button title="Press me" onPress={(e: NeonEvent): void => {}} />
		<View style={{ alignItems: "center" }}><Text style={{ textAlign: "center" }}>{label()}</Text></View>
	</View>;
	runApp(app);
	setLabel("mid");
	flush();
	const button = nmTextWidth("PRESS ME");
	const mid = `${nmTextWidth("mid")} ${nmTextVisualX("mid")}`;
	nmTeardown();
	assert button === 68, "the Button title is not squeezed to nothing: " + button.toString();
	assert mid === "26 137", "centred in its parent: " + mid;
}
