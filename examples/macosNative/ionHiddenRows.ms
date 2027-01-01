// The rows of a ScrollView in a screen that another covers, as src/navigation hides one with display none: once it shows
// again each row draws what it holds, with what came into it while it was hidden.
//   msc build examples/macosNative/ionHiddenRows.ms --output=out/macosIonHiddenRows
//   out/macosIonHiddenRows --check    hides and shows the screen by itself, samples its pixels, exits 0 when all match

import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";
import { createStyles } from "../../src/macros/ui/style";
import { NeonNode } from "../../src/render/node";
import { createSignal } from "../../src/core/signal";
import { Show } from "../../src/macros/ui/flow";
import { View, Text, ScrollView } from "../../src/components/primitives";
import { harnessIsCheck, harnessExpect, harnessExpectCount, harnessSample } from "./harness.h";
import { Window } from "../../../ion/src/index";
import { exit } from "std/process";

when (macos) {
	@compile("./harness.m", "-fobjc-arc");
}

const styles = createStyles({
	base: { flexGrow: 1, backgroundColor: "#101820" },
	scroll: { position: "absolute", left: 20, top: 20, width: 200, height: 200, flexGrow: 0 },
	row: { height: 50, flexDirection: "row", alignItems: "center" },
	mark: { width: 40, height: 50, backgroundColor: "#1c73d9" },
	words: { color: "#ff0000", fontSize: 30, fontWeight: "bold" },
});

const [covered, setCovered] = createSignal(false);
const [late, setLate] = createSignal(false);

function App(): NeonNode {
	return <View style={styles.base}>
		<View style={{ flex: 1, display: covered() ? "none" : "flex" }}>
			<ScrollView style={styles.scroll}>
				<View style={styles.row}>
					<View style={styles.mark} />
					<Text style={styles.words}>MMMM</Text>
				</View>
				<View style={styles.row}><Text style={styles.words}>MMMM</Text></View>
				<View style={styles.row}>
					<View style={styles.mark} />
					<Show when={late()}><Text style={styles.words}>MMMM</Text></Show>
				</View>
			</ScrollView>
		</View>
	</View>;
}

const TITLE = "Neon hidden rows on Ion";
const check = harnessIsCheck() !== 0;
const INKED = 200;

function words(name: string, top: int32, shown: boolean): void {
	harnessExpectCount(name, 62, top, 120, 50, 255, 0, 0, 90, shown ? INKED : 0, shown ? 1 << 20 : 0);
}

function atStart(): void {
	harnessExpect("mark at the start", 30, 40, 28, 115, 217);
	words("words beside a mark at the start", 20, true);
	words("words alone at the start", 70, true);
	words("no late words yet", 120, false);
	const failures = harnessSample(TITLE);
	if (failures !== 0) { exit(failures); }
	setCovered(true);
	setTimeout(whileCovered, 300);
}

function whileCovered(): void {
	harnessExpect("no mark while covered", 30, 40, 16, 24, 32);
	words("no words while covered", 20, false);
	const failures = harnessSample(TITLE);
	if (failures !== 0) { exit(failures); }
	setLate(true);
	setTimeout((): void => {
		setCovered(false);
		setTimeout(shownAgain, 500);
	}, 300);
}

function shownAgain(): void {
	harnessExpect("mark shown again", 30, 40, 28, 115, 217);
	words("words beside a mark shown again", 20, true);
	words("words alone shown again", 70, true);
	words("words that came while covered", 120, true);
	exit(harnessSample(TITLE));
}

const options = nativeWindowOptions(TITLE, 400, 300);
options.topmost = check;
exit(runNativeWindow(options, App, check ? (win: Window): void => { setTimeout(atStart, 700); } : null));
