// holdFirstFrame keeps a desktop window hidden, its frames running, until everything held has answered ready.
//   msc build tests/device/holdFirstFrame.ms --output=out/holdFirstFrame && out/holdFirstFrame

import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { Void, View } from "../../src/components/primitives";
import { holdFirstFrame, preloadAssets } from "../../src/components/scene3d";
import { requestFrame } from "../../src/animation/frame";
import { runWindow, desktopOptions } from "../../src/platform/ion/window";
import { exit } from "std/process";

when (macos) { @compile("./holdFirstFrame.m", "-fobjc-arc"); }
@include("./holdFirstFrame.h");
extern function holdFirstFrameWindowsVisible(): int32;

const font = preloadAssets(["../void/assets/font.ttf"]);
let released = false;
let framesHeld: int32 = 0;

holdFirstFrame(font.ready);
holdFirstFrame((): boolean => released);

function verdict(pass: boolean, said: string): void {
	console.log(`${pass ? "PASS" : "FAIL"} holdFirstFrame device: ${said}`);
	exit(pass ? 0 : 1);
}

function countFrame(): void {
	if (released) { return; }
	framesHeld += 1;
	requestFrame((time: number): void => { countFrame(); });
}

function App(): NeonNode {
	countFrame();
	setTimeout((): void => {
		const visible = holdFirstFrameWindowsVisible();
		if (visible !== 0 || !font.ready() || framesHeld < 5) {
			verdict(false, `held for 400 ms: ${visible} windows visible, font ready ${font.ready()}, ${framesHeld} frames`);
		}
		released = true;
	}, 400);
	setTimeout((): void => {
		const visible = holdFirstFrameWindowsVisible();
		verdict(visible === 1, `${framesHeld} frames ran behind the hidden window, ${visible} visible once released`);
	}, 900);
	return element(<Void style={{ backgroundColor: "#ffffff" }}><View style={{ height: 10, backgroundColor: "#000000" }} /></Void>);
}

exit(runWindow({ ...desktopOptions("held", 200, 100), font: "../void/assets/font.ttf" }, App));
