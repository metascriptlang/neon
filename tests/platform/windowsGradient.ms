// The Windows native host's gradients (src/platform/windows/gradients.h), drawn in memory and read back: the boxes of
// examples/macosNative/ionGradient.ms, at 100% and 150%.
//   msc build tests/platform/windowsGradient.ms --output=out/windowsGradient.exe
//   out/windowsGradient.exe    writes out/windowsGradient-<scale>.bmp and exits with the failure count
import { exit } from "std/process";
import { cssGradients, gradientPaints } from "../../src/render/gradient";
import { wgOpen, wgBox, wgPixel, wgSave } from "./windowsGradient.h";

@compile("./windowsGradient.cpp");
@passL("-ld3d11");
@passL("-ld2d1");
@passL("-ldxguid");
@passL("-luuid");

const NEAR = 6;
let failures: int32 = 0;

function box(x: float32, y: float32, css: string): void {
	wgBox(gradientPaints(cssGradients(css), 100, 50), x, y, 100.0, 50.0);
}

function expect(name: string, x: float32, y: float32, r: int32, g: int32, b: int32): void {
	const got = wgPixel(x, y);
	const away = Math.max(Math.abs(((got >> 16) & 255) - r), Math.abs(((got >> 8) & 255) - g), Math.abs((got & 255) - b));
	if (away <= NEAR) {
		console.log("ok " + name);
		return;
	}
	failures += 1;
	console.log(`FAIL ${name}: got ${(got >> 16) & 255},${(got >> 8) & 255},${got & 255}, want ${r},${g},${b}`);
}

for (const scale of [1.0, 1.5]) {
	console.log(`== scale ${scale}`);
	wgOpen(380, 160, scale as float32);
	box(20.0, 20.0, "linear-gradient(to right, red, blue)");
	box(140.0, 20.0, "linear-gradient(45deg, red 60%, blue 60%)");
	box(260.0, 20.0, "linear-gradient(to bottom right, red 50%, blue 50%)");
	box(20.0, 90.0, "radial-gradient(closest-side, red 50%, blue 50%)");
	box(140.0, 90.0, "radial-gradient(circle 40px at left top, red 50%, blue 50%)");
	box(260.0, 90.0, "linear-gradient(to right, transparent 75%, red 75%), linear-gradient(to right, transparent 50%, blue 50%)");
	expect("beside a box", 10.0, 45.0, 0, 255, 0);
	expect("to right, a quarter along", 45.0, 45.0, 190, 0, 65);
	expect("to right, the middle", 70.0, 45.0, 127, 0, 128);
	expect("to right, three quarters along", 95.0, 45.0, 64, 0, 191);
	expect("45deg, before its stop across", 202.0, 45.0, 255, 0, 0);
	expect("45deg, past its stop across", 207.0, 45.0, 0, 0, 255);
	expect("45deg, before its stop up", 190.0, 33.0, 255, 0, 0);
	expect("45deg, past its stop up", 190.0, 27.0, 0, 0, 255);
	expect("to a corner, above the other diagonal", 280.0, 57.0, 255, 0, 0);
	expect("to a corner, below the other diagonal", 280.0, 62.0, 0, 0, 255);
	expect("ellipse, inside across", 90.0, 115.0, 255, 0, 0);
	expect("ellipse, outside across", 100.0, 115.0, 0, 0, 255);
	expect("ellipse, inside down", 70.0, 125.0, 255, 0, 0);
	expect("ellipse, outside down", 70.0, 131.0, 0, 0, 255);
	expect("circle at a corner, inside", 155.0, 95.0, 255, 0, 0);
	expect("circle at a corner, outside", 160.0, 110.0, 0, 0, 255);
	expect("the colour under a clear part", 280.0, 115.0, 0, 255, 0);
	expect("the second layer where the first is clear", 325.0, 95.0, 0, 0, 255);
	expect("the first layer on top", 350.0, 115.0, 255, 0, 0);
	wgSave(`out/windowsGradient-${scale}.bmp`);
}
exit(failures);
