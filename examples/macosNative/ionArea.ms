// A <Void> among AppKit's or SwiftUI's own views in a macOS Ion window: its size, clicks, drags, a wheel one of its own
// ScrollViews takes and one it hands to the ScrollView around it, frames only when something changed, and its removal.
//   msc build examples/macosNative/ionArea.ms --output=out/macosIonArea
//   out/macosIonArea            opens the window and logs what the area hears
//   out/macosIonArea --check    plays all of it by itself and exits 0 when every expectation holds

import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";
import "../../src/platform/native/voidArea";
import { createSignal } from "../../src/core/signal";
import { Show } from "../../src/macros/ui/flow";
import { NeonNode } from "../../src/render/node";
import { NeonEvent } from "../../src/render/event";
import { Pressable, ScrollView, Text, View, Void } from "../../src/components/primitives";
import { harnessIsCheck, harnessClick, harnessDrawables, harnessPointer, harnessWheel } from "./harness.h";
import { Window } from "../../../ion/src/index";
import { exit } from "std/process";

when (macos) {
	@compile("./harness.m", "-fobjc-arc");
}

const TITLE = "Neon Void area on Ion";
const [shown, setShown] = createSignal(true);
const [presses, setPresses] = createSignal(0);
let size = "", down = "", moved = "", released = "";
let inner = 0.0, outer = 0.0, hovers = 0;

function Content(): NeonNode {
	return <View style={{ flex: 1, flexDirection: "row" }} onLayout={(e: NeonEvent): void => { size = `${e.width}x${e.height}`; }}>
		<ScrollView style={{ width: 100, flexGrow: 0 }} onScroll={(e: NeonEvent): void => { inner = e.y; }}>
			<View style={{ height: 200, backgroundColor: "#0a7d4f" }} />
			<View style={{ height: 200, backgroundColor: "#f1c40f" }} />
		</ScrollView>
		<View style={{ flexGrow: 1 }}
			onPointerDown={(e: NeonEvent): void => { down = `${e.x},${e.y}`; }}
			onPointerMove={(e: NeonEvent): void => { if (e.pressed) { moved = `${e.x},${e.y}`; } else { hovers += 1; } }}
			onPointerUp={(e: NeonEvent): void => { released = `${e.x},${e.y}`; }}>
			<Pressable style={{ flexGrow: 1, backgroundColor: "#1d4ed8", padding: 12 }} onPress={(): void => { setPresses(presses() + 1); }}>
				<Text style={{ color: "#ffffff" }}>{`pressed ${presses()}`}</Text>
			</Pressable>
		</View>
	</View>;
}

function App(): NeonNode {
	return <View style={{ flexGrow: 1, backgroundColor: "#101820" }}>
		<ScrollView style={{ position: "absolute", left: 20, top: 20, width: 300, height: 220, flexGrow: 0 }} onScroll={(e: NeonEvent): void => { outer = e.y; }}>
			<Show when={shown()}>
				<View style={{ height: 160, borderRadius: 20, overflow: "hidden" }}><Void style={{ flexGrow: 1 }}><Content /></Void></View>
			</Show>
			<View style={{ height: 600, backgroundColor: "#7a1f3d" }}><Text style={{ color: "#ffffff" }}>native, under the area</Text></View>
		</ScrollView>
		<View style={{ position: "absolute", left: 200, top: 120, padding: 6, backgroundColor: "#ffffff" }}><Text style={{ color: "#101820" }}>native, over the area</Text></View>
	</View>;
}

let failures = 0;
function expect(name: string, got: string, want: string): void {
	if (got !== want) { failures += 1; }
	console.log(got === want ? `ok   ${name}` : `FAIL ${name}: got ${got}, want ${want}`);
}

async function wait(ms: number): Promise<void> { await new Promise<void>((done: () => void): void => { setTimeout(done, ms); }); }

async function play(): Promise<void> {
	expect("size", size, "300x160");
	harnessClick(TITLE, 270, 50);
	await wait(300);
	expect("click", `${down} ${released} ${presses()}`, "250,30 250,30 1");
	harnessPointer(TITLE, 0, 200, 60);
	harnessPointer(TITLE, 2, 210, 80);
	harnessPointer(TITLE, 2, 420, 300);
	harnessPointer(TITLE, 1, 420, 300);
	await wait(300);
	expect("drag past the edge", `${down} ${moved} ${released}`, "180,40 400,280 400,280");
	harnessWheel(TITLE, 60, 60, -50);
	await wait(300);
	expect("wheel its ScrollView takes", `${inner} ${outer}`, "50 0");
	harnessWheel(TITLE, 60, 60, -900);
	await wait(300);
	expect("wheel to the end", `${inner} ${outer}`, "240 0");
	const before = harnessDrawables();
	await wait(700);
	expect("no frame while nothing changes", `${harnessDrawables() - before}`, "0");
	harnessWheel(TITLE, 60, 60, -40);
	await wait(1300);
	expect("wheel past its end", `${inner} ${outer}`, "240 40");
	harnessWheel(TITLE, 270, 60, 40);
	await wait(1300);
	expect("wheel nothing in it takes", `${inner} ${outer}`, "240 0");
	setShown(false);
	await wait(300);
	setShown(true);
	const again = harnessDrawables();
	await wait(500);
	expect("a new area draws", `${harnessDrawables() > again}`, "true");
	harnessClick(TITLE, 270, 50);
	await wait(300);
	expect("a new area hears", `${down} ${presses()}`, "250,30 2");
	exit(failures === 0 ? 0 : 1);
}

const check = harnessIsCheck() !== 0;
const options = nativeWindowOptions(TITLE, 480, 320);
options.topmost = check;
exit(runNativeWindow(options, App, check ? (win: Window): void => { setTimeout((): void => { const _playing = play(); }, 900); } : null));
