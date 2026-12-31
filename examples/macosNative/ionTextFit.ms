// A Text never wraps or is cut where its measure said it fits: each text stands twice, in a box as large as it was
// measured that hides what is past it, and in a box of the full width and of any height; the two must be the same pixels but for
// ink past the last letter and, where a line is cut, a letter more or less.
//   msc build examples/macosNative/ionTextFit.ms --output=out/macosIonTextFit
//   out/macosIonTextFit            opens the window on the first page
//   out/macosIonTextFit --check    compares every pair, page by page, and exits 0 when all are the same

import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";
import { styleOf } from "../../src/macros/ui/style";
import { For } from "../../src/macros/ui/flow";
import { Accessor, createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { Style } from "../../src/render/style";
import { View, Text } from "../../src/components/primitives";
import { harnessIsCheck, harnessExpectSame, harnessSample } from "./harness.h";
import { exit } from "std/process";

when (macos) {
	@compile("./harness.m", "-fobjc-arc");
}

const TEXTS = [
	"The quick brown fox jumps over the lazy dog",
	"Tiếng Việt: Ẫ Ổ Ữ ặ ệ, nghiêng ngả khắp chốn",
	"مرحبا بالعالم هذا نص طويل جدا للاختبار",
	"שלום עולם זה טקסט ארוך לבדיקה",
	"สวัสดีชาวโลก ข้อความยาวสำหรับทดสอบที่ปู่กุ้ง",
	"नमस्ते दुनिया यह परीक्षण के लिए एक लंबा पाठ है",
	"天地玄黄宇宙洪荒日月盈昃辰宿列张寒来暑往",
	"吾輩は猫である。名前はまだ無い。「ニャー」と。",
	"모든 국민은 인간으로서의 존엄과 가치를 가진다",
	"Party 🎉🎊 family 👨‍👩‍👧‍👦 flags 🇻🇳🇯🇵 hands 👋🏽",
	"first line\nsecond line\n\nfourth",
	"many     spaces      between       words",
	"Donaudampfschifffahrtsgesellschaft Supercalifragilistic",
	"https://example.com/a/very/long/path?query=string",
	"1,234,567.89 € • ½ ¾ x² → ≠ ∑",
	"“Quoted”; done… or not? Yes: a-b-c (AVAWA To).",
];
const FACES: Style[] = [
	{ fontSize: 13 }, { fontSize: 17, fontWeight: "bold" }, { fontSize: 14.5 }, { fontSize: 14, fontFamily: "monospace" }, { fontSize: 16, fontFamily: "Georgia" },
];

interface Pair { text: string; face: Style; lines: int32; }
const PAIRS: Pair[] = [];
for (const lines of [0, 1, 2]) {
	for (const face of FACES) {
		// A cut line that reads from the right moves as a whole when it shows one letter less.
		for (let i = 0; i < TEXTS.length; i += 1) { if (lines === 0 || (i !== 2 && i !== 3)) { PAIRS.push({ text: TEXTS[i], face, lines }); } }
	}
}

const WIDTH = 116;
const CELL = 124;
const HEIGHT = 128;
const COLUMNS = 5;
const ROWS = 6;
const PAGE = COLUMNS * ROWS;
const [page, setPage] = createSignal(0);

function One(props: { pair: Pair; boxed: boolean; left: number; top: number }): NeonNode {
	const pair = props.pair;
	const box: Style = props.boxed ? { alignSelf: "flex-start", maxWidth: WIDTH, overflow: "hidden" } : { width: WIDTH, height: HEIGHT };
	return <View style={{ position: "absolute", left: props.left, top: props.top, width: WIDTH }}>
		<View style={box}>
			<Text style={[pair.face, { color: "#101820" }]} numberOfLines={pair.lines}>{pair.text}</Text>
		</View>
	</View>;
}

function Page(props: { at: number }): NeonNode {
	const shown = PAIRS.slice(props.at * PAGE, (props.at + 1) * PAGE);
	return <View>
		<For each={shown}>{(pair: Pair, i: Accessor<number>): NeonNode => {
			const left = (i() % COLUMNS) * CELL * 2;
			const top = Math.floor(i() / COLUMNS) * HEIGHT;
			return <View>
				<One pair={pair} boxed={true} left={left} top={top} />
				<One pair={pair} boxed={false} left={left + CELL} top={top} />
			</View>;
		}}</For>
	</View>;
}

function App(): NeonNode {
	return <View style={{ flexGrow: 1, backgroundColor: "#ffffff" }}>
		<For each={[page()]}>{(at: number): NeonNode => <Page at={at} />}</For>
	</View>;
}

const TITLE = "Neon text fit on Ion";
let failures = 0;

function next(): void {
	const first = page() * PAGE;
	for (let i = first; i < PAIRS.length && i < first + PAGE; i += 1) {
		const left = ((i - first) % COLUMNS) * CELL * 2;
		const top = Math.floor((i - first) / COLUMNS) * HEIGHT;
		harnessExpectSame(`${i}: ${PAIRS[i].face.fontFamily ?? "system"} ${PAIRS[i].face.fontSize as number}, ${PAIRS[i].lines} lines`,
			left as int32, top as int32, (left + CELL) as int32, top as int32, WIDTH as int32, HEIGHT as int32, PAIRS[i].lines === 0 ? 1 : 15);
	}
	failures += harnessSample(TITLE);
	if (first + PAGE >= PAIRS.length) { exit(failures); }
	setPage(page() + 1);
	setTimeout(next, 500);
}

const check = harnessIsCheck() !== 0;
const options = nativeWindowOptions(TITLE, CELL * 2 * COLUMNS, HEIGHT * ROWS);
options.topmost = check;
exit(runNativeWindow(options, App, check ? (): void => { setTimeout(next, 900); } : null));
