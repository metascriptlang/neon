// What a scroller does and in which order it says so, one line an event on stderr: a list with a refresh, pages across it,
// a node that keeps the drag, rows put above while it scrolls, and a keyboard over it.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { For } from "../../src/macros/ui/flow";
import { NeonEvent } from "../../src/render/event";
import { NeonNode } from "../../src/render/node";
import { Style } from "../../src/render/style";
import { useSafeAreaInsets } from "../../src/render/environment";
import { Pressable, ScrollView, ScrollViewHandle, Text, TextInput, View } from "../../src/components/primitives";
import { RefreshControl } from "../../src/components/refreshControl";
import { runApp } from "../../src/platform/native/host";

const button: Style = { height: 36, paddingLeft: 10, paddingRight: 10, borderRadius: 18, justifyContent: "center", backgroundColor: "#fab387" };
const dark: Style = { fontSize: 13, color: "#11111b" };
const light: Style = { fontSize: 15, color: "#ffffff" };
const PAGES = ["#1e3a5f", "#5f1e3a", "#3a5f1e"];

let moved = 0;
let movedAt = "";
function flush(): void {
	if (moved > 0) { console.error(`${movedAt} moved`); }
	moved = 0;
	movedAt = "";
}
function say(what: string): void {
	flush();
	console.error(what);
}
function scrolls(name: string): (e: NeonEvent) => void {
	return (e: NeonEvent): void => {
		if (movedAt !== name) { flush(); }
		movedAt = name;
		moved += 1;
	};
}
function says(what: string): (e: NeonEvent) => void {
	return (e: NeonEvent): void => { say(`${what} at ${String(Math.round(e.x))},${String(Math.round(e.y))}`); };
}

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const first: number[] = [];
	for (let i = 0; i < 40; i++) { first.push(i); }
	const [rows, setRows] = createSignal(first);
	const [refreshing, setRefreshing] = createSignal(false);
	let list: ScrollViewHandle | null = null;
	const refresh = (): void => {
		setRefreshing(true);
		setTimeout((): void => { say("refreshed"); setRefreshing(false); }, 5000);
	};
	const above = (): void => { setRows([rows()[0] - 3, rows()[0] - 2, rows()[0] - 1, ...rows()]); };
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000", paddingTop: insets().top, paddingLeft: 10, paddingRight: 10, gap: 8 }}>
			<TextInput accessibilityLabel="name" style={{ height: 36, borderRadius: 8, backgroundColor: "#313244", color: "#ffffff", fontSize: 15 }} onFocus={(): void => { say("focus"); }} onBlur={(): void => { say("blur"); }} />
			<View style={{ flexDirection: "row", gap: 8 }}>
				<Pressable accessibilityLabel="down" style={button} onPress={(): void => { say("press down"); (list as ScrollViewHandle).scrollTo({ y: 900 }); }}><Text style={dark}>Down</Text></Pressable>
				<Pressable accessibilityLabel="above" style={button} onPress={(): void => { say("press above"); above(); }}><Text style={dark}>Above</Text></Pressable>
				<Pressable accessibilityLabel="soon" style={button} onPress={(): void => { say("press soon"); setTimeout(above, 1200); }}><Text style={dark}>Above soon</Text></Pressable>
				<Pressable accessibilityLabel="refresh" style={button} onPress={(): void => { say("press refresh"); refresh(); }}><Text style={dark}>Refresh</Text></Pressable>
			</View>
			<ScrollView
				style={{ height: 480, flexGrow: 0, backgroundColor: "#181825" }}
				ref={(h: ScrollViewHandle): void => { list = h; }}
				refreshControl={element(<RefreshControl refreshing={refreshing()} tintColor="#f38ba8" title="Pulling" onRefresh={(): void => { say("list refresh"); refresh(); }} />)}
				keyboardShouldPersistTaps="handled"
				maintainVisibleContentPosition={{ minIndexForVisible: 2 }}
				onScroll={scrolls("list")}
				onScrollBeginDrag={says("list drag")}
				onScrollEndDrag={says("list let go")}
				onMomentumScrollBegin={says("list glides")}
				onMomentumScrollEnd={says("list rests")}
			>
				<ScrollView
					horizontal pagingEnabled showsHorizontalScrollIndicator={false} style={{ height: 80, flexGrow: 0 }}
					onScroll={scrolls("pages")}
					onScrollBeginDrag={says("pages drag")}
					onScrollEndDrag={says("pages let go")}
					onMomentumScrollBegin={says("pages glide")}
					onMomentumScrollEnd={says("pages rest")}
				>
					<For each={PAGES}>{(color: string): NeonNode => element(<View style={{ width: 382, height: 80, backgroundColor: color }} />)}</For>
				</ScrollView>
				<View
					accessibilityLabel="knob" style={{ height: 60, backgroundColor: "#a6e3a1" }}
					onStartShouldSetResponder={(e: NeonEvent): boolean => true}
					onResponderGrant={(e: NeonEvent): boolean => { say("knob taken"); return true; }}
					onResponderMove={scrolls("knob")}
					onResponderRelease={(e: NeonEvent): void => { say("knob released"); }}
					onResponderTerminate={(e: NeonEvent): void => { say("knob lost"); }}
				/>
				<For each={rows()}>{(i: number): NeonNode => element(
					<Pressable style={{ height: 50, marginTop: 4, paddingLeft: 10, justifyContent: "center", borderRadius: 8, backgroundColor: i < 0 ? "#45475a" : "#313244" }} onPressIn={(): void => { say(`in ${String(i)}`); }} onPressOut={(): void => { say(`out ${String(i)}`); }} onPress={(): void => { say(`press ${String(i)}`); }}>
						<Text style={light}>Row {String(i)}</Text>
					</Pressable>
				)}</For>
			</ScrollView>
		</View>
	);
}

runApp(App);
