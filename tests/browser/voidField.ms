// A TextInput of a Void canvas in a page that has an input of its own (voidField.html), and a Text in a font the page
// fetches, for tests/browser/voidField.mjs.

import { exit } from "std/process";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { NeonEvent, preventDefault } from "../../src/render/event";
import { ViewHandle, Void, View, Text, TextInput, TextSelection } from "../../src/components/primitives";
import { requestPointerLock, exitPointerLock } from "../../src/components/pointerLock";
import { FontFace, FontFaces } from "../../src/render/fontFaces";
import { Clipboard } from "../../src/api/clipboard";
import { asset } from "../../../void/src/loader/asset";
import { canvasOptions, runCanvas } from "../../src/platform/sokol/canvas";

async function throughClipboard(): Promise<void> {
	const before = await Clipboard.getString();
	Clipboard.setString("tiếng app");
	console.log(`field clipboard ${before}|${await Clipboard.getString()}`);
}

let pad: ViewHandle | null = null;

async function lock(): Promise<void> {
	const view = pad as ViewHandle;
	try {
		await view.requestPointerLock();
		console.log("field lock given");
		view.exitPointerLock();
	} catch (e) { console.log(`field lock ${e.message}`); }
}

function App(): NeonNode {
	setTimeout((): void => { console.log("field ready"); }, 0);
	const mono: FontFace[] = [{ family: "Fetched", src: asset("../../../void/tests/fonts/cascadiaSubset.ttf") }];
	return element(<Void style={{ backgroundColor: "#ffffff", padding: 10, alignItems: "flex-start" }}>
		<TextInput autoFocus={true} style={{ height: 40, width: 360, color: "#000000" }}
			onKeyDown={(e: NeonEvent): void => {
				if (e.key === "q") { e.preventDefault(); }
				else if (e.key !== "k") { e.stopPropagation(); }
			}}
			onChangeText={(t: string): void => { console.log(`field text ${t}`); }}
			onSelectionChange={(s: TextSelection): void => { console.log(`field selection ${s.start}-${s.end as number}`); }}
			onSubmitEditing={(): void => { console.log("field submitted"); }}
			onBlur={(): void => { console.log("field blurred"); }} />
		<TextInput multiline={true} style={{ height: 50, width: 360, color: "#000000" }}
			onChangeText={(t: string): void => { console.log(`field lines ${JSON.stringify(t)}`); }} />
		<View ref={(view: ViewHandle): void => { pad = view; }} onPointerDown={(e: NeonEvent): void => { lock(); }}
			style={{ position: "absolute", right: 0, bottom: 0, width: 30, height: 30 }} />
		<View onPointerMove={(e: NeonEvent): void => { if (e.pressed) { console.log(`field dragged ${e.x},${e.y}`); } }}
			onPointerUp={(e: NeonEvent): void => { console.log(`field released ${e.x},${e.y}`); }}
			style={{ position: "absolute", right: 0, top: 110, width: 30, height: 30 }} />
		<View onPointerMove={(e: NeonEvent): void => { lock(); }} style={{ position: "absolute", left: 0, bottom: 0, width: 30, height: 30 }} />
		<View onLayout={(e: NeonEvent): void => { console.log(`field plain ${e.width}`); }}><Text style={{ color: "#000000" }}>mmmiii</Text></View>
		<FontFaces faces={mono}>
			<View onLayout={(e: NeonEvent): void => { console.log(`field fetched ${e.width}`); }}><Text style={{ color: "#000000", fontFamily: "Fetched" }}>mmmiii</Text></View>
		</FontFaces>
	</Void>);
}

const options = canvasOptions(400, 200);
options.onKey = (e: NeonEvent): void => {
	if (e.type === "keydown" && e.key === "o" && (e.metaKey || e.ctrlKey)) { console.log("field window o"); e.stopPropagation(); }
	if (e.type === "keydown" && e.key === "e" && (e.metaKey || e.ctrlKey)) { throughClipboard(); e.stopPropagation(); }
};
exit(runCanvas(options, App));
