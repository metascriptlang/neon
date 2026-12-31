// WebView and Video where an app puts them: in a rounded clip in a ScrollView, under a transform, half seen, in a Modal.
//   msc build examples/macosNative/ionForeign.ms --output=out/macosIonForeign
//   out/macosIonForeign            opens the window
//   out/macosIonForeign --check    a page keeps ticking and a video playing while they are scrolled away, each takes its
//                                  clicks at its place on screen, and both are freed with their nodes

import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";
import { createStyles, styleOf } from "../../src/macros/ui/style";
import { createSignal } from "../../src/core/signal";
import { Show } from "../../src/macros/ui/flow";
import { NeonNode } from "../../src/render/node";

import { ScrollView, ScrollViewHandle, Text, View } from "../../src/components/primitives";
import { Modal } from "../../src/components/modal";
import { WebView, WebViewMessageEvent } from "../../src/components/webView";
import { OnProgressData, Video } from "../../src/components/video";
import { CLIP_MP4 } from "../media/clip";
import { harnessClick, harnessIsCheck, harnessLive, harnessWatch } from "./harness.h";
import { exit } from "std/process";

when (macos) {
	@compile("./harness.m", "-fobjc-arc");
}

const TITLE = "Neon foreign views on Ion";

function page(name: string): string {
	return `<!doctype html><html><head><style>html,body{margin:0;height:100%;background:#27ae60}
#b{position:absolute;left:100px;top:40px;width:60px;height:40px;background:#2e86de}</style></head><body><div id="b"></div><script>
var n = 0; setInterval(function () { n += 1; window.ReactNativeWebView.postMessage("${name}:tick:" + n); }, 50);
document.getElementById("b").addEventListener("click", function () { window.ReactNativeWebView.postMessage("${name}:click"); });
</script></body></html>`;
}

const styles = createStyles({
	base: { flex: 1, backgroundColor: "#101820" },
	list: { position: "absolute", left: 0, top: 0, width: 480, height: 320 },
	round: { width: 200, height: 120, marginLeft: 20, marginTop: 20, borderRadius: 40, overflow: "hidden", backgroundColor: "#c0392b" },
	fill: { flex: 1 },
	halved: { width: 200, height: 120, marginLeft: 20, marginTop: 20, opacity: 0.5, transform: "scale(0.5)" },
	video: { width: 200, height: 112, marginLeft: 20, marginTop: 20, borderRadius: 30, overflow: "hidden" },
	far: { height: 1600 },
	text: { color: "#ffffff" },
	sheet: { position: "absolute", left: 240, top: 100, width: 200, height: 120 },
});

const [mounted, setMounted] = createSignal(true);
const [asked, setAsked] = createSignal(false);
const heard: string[] = [];
let list: ScrollViewHandle | null = null;
let played = 0;
let loads = 0;

const hear = (e: WebViewMessageEvent): void => { heard.push(e.nativeEvent.data); };

function App(): NeonNode {
	return <View style={styles.base}>
		<Show when={mounted()}>
			<ScrollView style={styles.list} ref={(h: ScrollViewHandle): void => { list = h; }}>
				<View style={styles.round}><WebView style={styles.fill} source={{ html: page("round") }} onMessage={hear} onLoad={(): void => { loads += 1; }} /></View>
				<View style={styles.halved}><WebView style={styles.fill} source={{ html: page("half") }} onMessage={hear} /></View>
				<View style={styles.video}><Video style={styles.fill} source={{ uri: CLIP_MP4 }} muted={true} repeat={true} progressUpdateInterval={50}
					onProgress={(d: OnProgressData): void => { played += 1; }} /></View>
				<View style={styles.far} />
				<Text style={styles.text}>The end</Text>
			</ScrollView>
		</Show>
		<Modal visible={asked()} transparent={true}>
			<View style={styles.sheet}><WebView style={styles.fill} source={{ html: page("sheet") }} onMessage={hear} /></View>
		</Modal>
	</View>;
}

let failures = 0;
function expect(what: string, ok: boolean, detail: string): void {
	console.log(`${ok ? "ok  " : "FAIL"} ${what}: ${detail}`);
	if (!ok) { failures += 1; }
}
function count(prefix: string): number { return heard.filter((m: string): boolean => m.startsWith(prefix)).length; }

interface Step { act: () => void; done: () => boolean; what: string; detail: () => string; }
const steps: Step[] = [];
function step(what: string, act: () => void, done: () => boolean, detail: () => string): void { steps.push({ what, act, done, detail }); }

function run(at: int32, tries: int32): void {
	if (at === steps.length) {
		exit(failures);
		return;
	}
	const now = steps[at];
	if (tries === 0) { now.act(); }
	if (tries > 2 && (now.done() || tries > 60)) {
		expect(now.what, now.done(), now.detail());
		run(at + 1, 0);
		return;
	}
	setTimeout((): void => { run(at, tries + 1); }, 100);
}

let ticks: number = 0;
let frames: number = 0;
const ticked = (): string => `${count("round:tick")} ticks, ${played} progress events, ${loads} loads`;
step("the pages tick and the video plays", (): void => {}, (): boolean => count("round:tick") > 2 && count("half:tick") > 2 && played > 2, ticked);
step("a click reaches the page in a rounded clip", (): void => { harnessClick(TITLE, 20 + 130, 20 + 60); }, (): boolean => count("round:click") === 1, (): string => `${count("round:click")}`);
step("a click reaches the page of half its size at its place on screen", (): void => { harnessClick(TITLE, 20 + 50 + 65, 160 + 30 + 30); }, (): boolean => count("half:click") === 1, (): string => `${count("half:click")}`);
step("scrolled away, the page ticks and the video plays on", (): void => {
	harnessWatch(TITLE);
	(list as ScrollViewHandle).scrollTo({ x: 0, y: 1500, animated: false });
	setTimeout((): void => {
		ticks = count("round:tick");
		frames = played;
	}, 500);
}, (): boolean => ticks > 0 && count("round:tick") > ticks + 10 && played > frames + 5, (): string => `${ticks} then ${ticked()}`);
step("scrolled back, it is the same page and takes clicks", (): void => {
	(list as ScrollViewHandle).scrollTo({ x: 0, y: 0, animated: false });
	setTimeout((): void => { harnessClick(TITLE, 20 + 130, 20 + 60); }, 400);
}, (): boolean => count("round:click") === 2 && loads === 1, (): string => `${count("round:click")} clicks, ${loads} loads`);
step("a page in a Modal ticks", (): void => { setAsked(true); }, (): boolean => count("sheet:tick") > 2, (): string => `${count("sheet:tick")}`);
step("and takes its click", (): void => { harnessClick(TITLE, 240 + 130, 100 + 60); }, (): boolean => count("sheet:click") === 1, (): string => `${count("sheet:click")}`);
step("the web views and the video are freed with their nodes", (): void => {
	harnessWatch(TITLE);
	console.log(`live ${harnessLive()}`);
	setAsked(false);
	setMounted(false);
}, (): boolean => harnessLive() === 0, (): string => `${harnessLive()} still live`);

const options = nativeWindowOptions(TITLE, 480, 320);
options.topmost = harnessIsCheck() !== 0;
exit(runNativeWindow(options, App, harnessIsCheck() !== 0 ? (): void => { setTimeout((): void => { run(0, 0); }, 500); } : null));
