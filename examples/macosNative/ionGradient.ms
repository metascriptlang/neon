// A backgroundImage's gradients (src/render/gradient.ms): over the colour, under the children, cut to the corners, and drawn
// again as only the gradient or only the box changes.
//   msc build examples/macosNative/ionGradient.ms --output=out/macosIonGradient
//   out/macosIonGradient --check    samples its pixels, exits 0 when all match

import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";
import { createStyles } from "../../src/macros/ui/style";
import { NeonNode } from "../../src/render/node";
import { createSignal } from "../../src/core/signal";
import { View, ScrollView } from "../../src/components/primitives";
import { harnessIsCheck, harnessExpect, harnessExpectCount, harnessSample } from "./harness.h";
import { Window } from "../../../ion/src/index";
import { exit } from "std/process";

when (macos) {
	@compile("./harness.m", "-fobjc-arc");
}

const styles = createStyles({
	base: { flexGrow: 1, backgroundColor: "#101820" },
	box: { position: "absolute", width: 100, height: 50 },
	across: { left: 20, top: 20, backgroundImage: "linear-gradient(to right, red, blue)" },
	turned: { left: 140, top: 20, backgroundImage: "linear-gradient(45deg, red 60%, blue 60%)" },
	corner: { left: 260, top: 20, backgroundImage: "linear-gradient(to bottom right, red 50%, blue 50%)" },
	ellipse: { left: 20, top: 90, backgroundImage: "radial-gradient(closest-side, red 50%, blue 50%)" },
	circle: { left: 140, top: 90, backgroundImage: "radial-gradient(circle 40px at left top, red 50%, blue 50%)" },
	layers: {
		left: 260, top: 90, borderRadius: 20, backgroundColor: "#00ff00",
		backgroundImage: "linear-gradient(to right, transparent 75%, red 75%), linear-gradient(to right, transparent 50%, blue 50%)",
	},
	child: { position: "absolute", left: 40, top: 20, width: 20, height: 10, backgroundColor: "#ffffff" },
	scroll: { left: 20, top: 160, flexGrow: 0, backgroundImage: "linear-gradient(red 50%, blue 50%)" },
	tall: { height: 200 },
	mark: { width: 20, height: 10, backgroundColor: "#ffffff" },
});

const [css, setCss] = createSignal<string | null>("linear-gradient(red, red)");
const [width, setWidth] = createSignal<number>(50);

function App(): NeonNode {
	return <View style={styles.base}>
		<View style={[styles.box, styles.across]} />
		<View style={[styles.box, styles.turned]} />
		<View style={[styles.box, styles.corner]} />
		<View style={[styles.box, styles.ellipse]} />
		<View style={[styles.box, styles.circle]} />
		<View style={[styles.box, styles.layers]}><View style={styles.child} /></View>
		<ScrollView style={[styles.box, styles.scroll]}><View style={styles.tall}><View style={styles.mark} /></View></ScrollView>
		<View style={{ position: "absolute", left: 140, top: 160, width: width(), height: 50, backgroundColor: "#00ff00", backgroundImage: css() }} />
	</View>;
}

const TITLE = "Neon gradients on Ion";
const check = harnessIsCheck() !== 0;

// The harness has Core Animation draw in software, which reads a gradient's colours as the device's: pure red comes out as
// (255, 38, 0). The window server shows (255, 4, 0).
const SKEW = 60;

function shaded(name: string, x: int32, y: int32, r: int32, g: int32, b: int32): void {
	harnessExpectCount(name, x, y, 1, 1, r, g, b, SKEW, 1, 1);
}

function atStart(): void {
	shaded("to right, a quarter along", 45, 45, 190, 0, 65);
	shaded("to right, the middle", 70, 45, 127, 0, 128);
	shaded("to right, three quarters along", 95, 45, 64, 0, 191);
	shaded("45deg, before its stop across", 202, 45, 255, 0, 0);
	shaded("45deg, past its stop across", 207, 45, 0, 0, 255);
	shaded("45deg, before its stop up", 190, 33, 255, 0, 0);
	shaded("45deg, past its stop up", 190, 27, 0, 0, 255);
	shaded("to a corner, above the other diagonal at its foot", 280, 57, 255, 0, 0);
	shaded("to a corner, below the other diagonal at its foot", 280, 62, 0, 0, 255);
	shaded("to a corner, above the other diagonal at its head", 340, 27, 255, 0, 0);
	shaded("to a corner, below the other diagonal at its head", 340, 32, 0, 0, 255);
	shaded("ellipse, inside across", 90, 115, 255, 0, 0);
	shaded("ellipse, outside across", 100, 115, 0, 0, 255);
	shaded("ellipse, inside down", 70, 125, 255, 0, 0);
	shaded("ellipse, outside down", 70, 131, 0, 0, 255);
	shaded("circle at a corner, inside", 155, 95, 255, 0, 0);
	shaded("circle at a corner, outside", 160, 110, 0, 0, 255);
	harnessExpect("the colour under a clear part", 280, 115, 0, 255, 0);
	shaded("the second layer where the first is clear", 325, 95, 0, 0, 255);
	shaded("the first layer on top", 350, 115, 255, 0, 0);
	harnessExpect("a child over the gradient", 305, 115, 255, 255, 255);
	harnessExpect("cut to the corner", 358, 92, 16, 24, 32);
	shaded("a ScrollView's gradient", 80, 180, 255, 0, 0);
	shaded("a ScrollView's gradient is as tall as its frame", 80, 200, 0, 0, 255);
	harnessExpect("a ScrollView's rows over its gradient", 25, 165, 255, 255, 255);
	shaded("before the change", 165, 185, 255, 0, 0);
	const failures = harnessSample(TITLE);
	if (failures !== 0) { exit(failures); }
	setCss("linear-gradient(to right, red 50%, blue 50%)");
	setTimeout(recoloured, 300);
}

function recoloured(): void {
	shaded("only the gradient changed, left", 150, 185, 255, 0, 0);
	shaded("only the gradient changed, right", 180, 185, 0, 0, 255);
	const failures = harnessSample(TITLE);
	if (failures !== 0) { exit(failures); }
	setWidth(100);
	setTimeout(widened, 300);
}

function widened(): void {
	shaded("the wider box, left", 180, 185, 255, 0, 0);
	shaded("the wider box, right", 230, 185, 0, 0, 255);
	const failures = harnessSample(TITLE);
	if (failures !== 0) { exit(failures); }
	setCss(null);
	setTimeout((): void => {
		harnessExpect("cleared, the colour alone", 180, 185, 0, 255, 0);
		exit(harnessSample(TITLE));
	}, 300);
}

const options = nativeWindowOptions(TITLE, 400, 300);
options.topmost = check;
exit(runNativeWindow(options, App, check ? (win: Window): void => { setTimeout(atStart, 700); } : null));
