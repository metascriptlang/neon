// FontFaces in a macOS window whose text AppKit draws.
//   msc build tests/device/nativeFontFace.ms --output=out/nativeFontFace && out/nativeFontFace [--stay]   (from the Neon checkout, beside ../void)
// Exits 0 once a declared family is as wide as its own file makes it, bold takes the file declared for that weight, and a
// file that comes late replaces the system font on its own. --stay keeps the window open.

import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { NeonEvent } from "../../src/render/event";
import { FontWeight } from "../../src/render/style";
import { View, Text } from "../../src/components/primitives";
import { FontFace, FontFaces } from "../../src/render/fontFaces";
import { LoadState } from "../../../void/src/loader/load";
import { RemoteFile, readRemoteFilesWith } from "../../../void/src/loader/file";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { argv, exit } from "std/process";

const MONO = "../void/tests/fonts/cascadiaSubset.ttf";
const PROPORTIONAL = "../void/assets/font.ttf";
const LATE_URL = "https://fonts.test/late.ttf";
const NARROW = "iiiiiiii";
const WIDE = "MMMMMMMM";

const late = new RemoteFile();
const widths = new Map<string, float64>();

function Row(props: { name: string; family: string; weight: FontWeight }): NeonNode {
	const line = (text: string): NeonNode =>
		<View style={{ alignSelf: "flex-start" }} onLayout={(e: NeonEvent): void => { widths.set(props.name + text, e.width); }}>
			<Text style={{ fontFamily: props.family, fontWeight: props.weight, fontSize: 28, color: "#101820" }}>{text}</Text>
		</View>;
	return <View>{line(NARROW)}{line(WIDE)}</View>;
}

const FACES: FontFace[] = [
	{ family: "Vollkorn", src: MONO }, { family: "Vollkorn", src: PROPORTIONAL, weight: "700" }, { family: "Late", src: LATE_URL },
];

function App(): NeonNode {
	return <View style={{ padding: 20, backgroundColor: "#ffffff" }}>
		<FontFaces faces={FACES}><View>
			<Row name="regular" family="Vollkorn" weight="normal" />
			<Row name="bold" family="Vollkorn" weight="bold" />
			<Row name="late" family="Late" weight="normal" />
		</View></FontFaces>
	</View>;
}

function oneWidth(name: string): boolean {
	const narrow = widths.get(name + NARROW) ?? 0;
	const wide = widths.get(name + WIDE) ?? 0;
	console.log(`${name}: ${NARROW} ${narrow}, ${WIDE} ${wide}`);
	return narrow > 0 && Math.abs(narrow - wide) <= 1;
}

function expect(what: string, holds: boolean): void {
	if (holds) { return; }
	console.log("FAIL native font face:", what);
	exit(1);
}

readRemoteFilesWith((url, queued, revalidate, request): RemoteFile => late);
exit(runNativeWindow(nativeWindowOptions("Neon font faces", 420, 420), App, (): void => {
	setTimeout((): void => {
		expect("the regular face is the monospaced file", oneWidth("regular"));
		expect("bold takes the proportional file declared as 700", !oneWidth("bold"));
		expect("a late family starts in the system font", !oneWidth("late"));
		late.read = readFileBytes(MONO);
		late.state = LoadState.Ready;
		setTimeout((): void => {
			expect("the late file replaces the system font", oneWidth("late"));
			console.log("PASS native font face: a declared family, its bold file and a late one each draw in their own file");
			if (!argv.includes("--stay")) { exit(0); }
		}, 1000);
	}, 700);
}));
