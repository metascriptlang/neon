// A TextInput of a Void canvas in a page that has an input of its own (voidField.html), for tests/browser/voidField.mjs.

import { exit } from "std/process";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { Void, TextInput, TextSelection } from "../../src/components/primitives";
import { canvasOptions, runCanvas } from "../../src/platform/sokol/canvas";

function App(): NeonNode {
	setTimeout((): void => { console.log("field ready"); }, 0);
	return element(<Void style={{ backgroundColor: "#ffffff", padding: 10 }}>
		<TextInput autoFocus={true} style={{ height: 40, width: 360, color: "#000000" }}
			onChangeText={(t: string): void => { console.log(`field text ${t}`); }}
			onSelectionChange={(s: TextSelection): void => { console.log(`field selection ${s.start}-${s.end as number}`); }}
			onSubmitEditing={(): void => { console.log("field submitted"); }}
			onBlur={(): void => { console.log("field blurred"); }} />
	</Void>);
}

exit(runCanvas(canvasOptions(400, 200), App));
