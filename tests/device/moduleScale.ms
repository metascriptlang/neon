// A style declared at the top of a file knows the screen before any window opens: hairlineWidth and the pixel ratio are
// what the window then says.
//   msc build tests/device/moduleScale.ms --output=out/moduleScale && out/moduleScale
// Exits 0 once both agree.

import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { Void, View } from "../../src/components/primitives";
import { StyleSheet } from "../../src/api/styleSheet";
import { PixelRatio } from "../../src/api/pixelRatio";
import { Dimensions } from "../../src/api/dimensions";
import { runWindow, desktopOptions } from "../../src/platform/ion/window";
import { exit } from "std/process";

const lineAtLoad = StyleSheet.hairlineWidth;
const ratioAtLoad = PixelRatio.get();
const screenAtLoad = Dimensions.get("screen");

function verdict(): void {
	const said = `at load: line ${lineAtLoad}, ratio ${ratioAtLoad}, screen ${screenAtLoad.width}x${screenAtLoad.height}; the window: line ${StyleSheet.hairlineWidth}, ratio ${PixelRatio.get()}`;
	const agree = lineAtLoad === StyleSheet.hairlineWidth && ratioAtLoad === PixelRatio.get() && screenAtLoad.width > 0;
	console.log(`${agree ? "PASS" : "FAIL"} module scale device: ${said}`);
	exit(agree ? 0 : 1);
}

function App(): NeonNode {
	setTimeout(verdict, 500);
	return element(<Void style={{ backgroundColor: "#ffffff" }}><View style={{ height: lineAtLoad, backgroundColor: "#000000" }} /></Void>);
}

exit(runWindow({ ...desktopOptions("module scale", 200, 100), font: "../void/assets/font.ttf" }, App));
