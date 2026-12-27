// A canvas app whose component throws as it mounts, with no <Errored> around it, for tests/browser/voidThrow.mjs.

import { exit } from "std/process";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { Void, View } from "../../src/components/primitives";
import { canvasOptions, runCanvas } from "../../src/platform/sokol/canvas";

function Broken(): NeonNode {
	throw new Error("the character bundle is refused");
}

exit(runCanvas(canvasOptions(100, 100), (): NeonNode => element(<Void><View><Broken /></View></Void>)));
