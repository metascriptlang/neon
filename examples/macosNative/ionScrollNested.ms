// Scrollers in scrollers on macOS, on AppKit and SwiftUI: which one a wheel moves, a disabled one, rows put above while the
// person reads, content that shrinks, and a scroll the program animates.
//   out/macosIonScrollNested --check    wheels and scrolls by itself, exits 0 when all match

import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";
import { createSignal } from "../../src/core/signal";
import { For, Show } from "../../src/macros/ui/flow";
import { NeonNode } from "../../src/render/node";
import { NeonEvent } from "../../src/render/event";
import { View, ScrollView, ScrollViewHandle } from "../../src/components/primitives";
import { harnessIsCheck, harnessExpect, harnessSample, harnessWheel } from "./harness.h";
import { Window } from "../../../ion/src/index";
import { exit } from "std/process";

when (macos) { @compile("./harness.m", "-fobjc-arc"); }

const TITLE = "Neon scrollers in scrollers";
const check = harnessIsCheck() !== 0;
const [rows, setRows] = createSignal<number[]>([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
const [still, setStill] = createSignal(false);
const [lastColor, setLastColor] = createSignal("#2ecc71");
let outerY = 0.0;
let innerY = 0.0;
let acrossX = 0.0;
let keptY = 0.0;
let keptMoves = 0;
let kept: ScrollViewHandle | null = null;
let failures: int32 = 0;

function colorOf(row: number): string { return row === 5 ? "#ff00ff" : row % 2 === 0 ? "#1c73d9" : "#2ecc71"; }

function App(): NeonNode {
	return <View style={{ height: 300, flexDirection: "row", backgroundColor: "#101820" }}>
		<ScrollView style={{ width: 200, flexGrow: 0 }} onScroll={(e: NeonEvent): void => { outerY = e.y; }}>
			<ScrollView style={{ height: 100, flexGrow: 0 }} scrollEnabled={!still()} onScroll={(e: NeonEvent): void => { innerY = e.y; }}>
				<View style={{ height: 80, backgroundColor: "#e63a3a" }} />
				<View style={{ height: 80, backgroundColor: "#f1c40f" }} />
			</ScrollView>
			<ScrollView horizontal style={{ height: 100, flexGrow: 0 }} onScroll={(e: NeonEvent): void => { acrossX = e.x; }}>
				<View style={{ width: 150, height: 100, backgroundColor: "#9b59b6" }} />
				<View style={{ width: 150, height: 100, backgroundColor: "#e67e22" }} />
			</ScrollView>
			<View style={{ height: 600, backgroundColor: "#34495e" }} />
		</ScrollView>
		<ScrollView
			style={{ width: 200, flexGrow: 0 }} maintainVisibleContentPosition={{ minIndexForVisible: 0 }}
			ref={(h: ScrollViewHandle): void => { kept = h; }} onScroll={(e: NeonEvent): void => { keptY = e.y; keptMoves += 1; }}
		>
			<For each={rows()}>{(row: number): NeonNode => <View style={{ height: 50, backgroundColor: row === 11 ? lastColor() : colorOf(row) }}>
				<Show when={row === 1}><View style={{ position: "absolute", top: -20, width: 200, height: 20, backgroundColor: "#ffffff" }} /></Show>
			</View>}</For>
		</ScrollView>
	</View>;
}

function expectNumber(name: string, got: number, want: number): void {
	const ok = got === want;
	console.log(`${ok ? "ok  " : "MISMATCH"} ${name}: ${got}${ok ? "" : `, want ${want}`}`);
	if (!ok) { failures += 1; }
}

const steps: (() => void)[] = [
	(): void => {
		harnessExpect("row 1 over the one before it", 300, 40, 255, 255, 255);
		failures += harnessSample(TITLE);
		harnessWheel(TITLE, 100, 50, -40);
	},
	(): void => {
		expectNumber("a wheel moves the inner one", innerY, 40);
		expectNumber("and not the outer one", outerY, 0);
		setStill(true);
	},
	(): void => { harnessWheel(TITLE, 100, 50, -30); },
	(): void => {
		expectNumber("a disabled inner one stays", innerY, 40);
		expectNumber("and hands the wheel on", outerY, 30);
		harnessWheel(TITLE, 100, 120, -20);
	},
	(): void => {
		// AppKit's host keeps the wheel in the one that goes across.
		when (neonSwiftUI) { expectNumber("a wheel down over one that goes across moves the outer one", outerY, 50); }
		expectNumber("and not it", acrossX, 0);
		(kept as ScrollViewHandle).scrollTo({ y: 225, animated: false });
	},
	(): void => {
		expectNumber("the program's scroll", keptY, 225);
		harnessExpect("row 5 at the top", 300, 40, 255, 0, 255);
		failures += harnessSample(TITLE);
		setRows([-2, -1, ...rows()]);
	},
	(): void => {
		expectNumber("rows put above keep the place", keptY, 325);
		harnessExpect("row 5 where it was", 300, 40, 255, 0, 255);
		failures += harnessSample(TITLE);
		keptMoves = 0;
		(kept as ScrollViewHandle).scrollTo({ y: 0 });
	},
	(): void => {
		expectNumber("an animated scroll ends", keptY, 0);
		expectNumber("and passed on the way", keptMoves > 2 ? 1 : 0, 1);
		// The last row is out of sight, made ahead by now.
		setLastColor("#f1c40f");
	},
	(): void => {
		(kept as ScrollViewHandle).scrollTo({ y: 10000, animated: false });
	},
	(): void => {
		expectNumber("the end", keptY, 400);
		harnessExpect("a row that changed out of sight", 300, 275, 241, 196, 15);
		failures += harnessSample(TITLE);
		setRows([0, 1, 2, 3, 4, 5, 6]);
	},
	(): void => {
		expectNumber("content that shrinks takes the scroll back", keptY, 50);
		exit(failures);
	},
];

function run(at: int32): void {
	steps[at]();
	setTimeout((): void => { run(at + (1 as int32)); }, 700);
}

const options = nativeWindowOptions(TITLE, 400, 300);
options.topmost = check;
exit(runNativeWindow(options, App, check ? (win: Window): void => { setTimeout((): void => { run(0 as int32); }, 700); } : null));
