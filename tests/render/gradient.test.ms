// The cases named "RN" are React Native's own (Libraries/StyleSheet/__tests__/processBackgroundImage-test.js @693e9628e8c).
import { cssGradients, placeGradient, gradientPaints, PlacedGradient } from "../../src/render/gradient";

function placed(css: string, w: float64, h: float64): PlacedGradient { return placeGradient(cssGradients(css)[0], w, h); }

function shown(g: PlacedGradient): string {
	const at = [g.x1, g.y1, g.x2, g.y2].map((n: float64): string => (Math.round(n * 100) / 100).toString()).join(",");
	return at + " " + g.stops.map(s => `${Math.round(s.offset * 1000) / 1000}:${s.color.r},${s.color.g},${s.color.b},${Math.round(s.color.a * 100) / 100}`).join(" ");
}

function stops(css: string): string { return shown(placed(css, 100, 100)).split(" ").slice(1).join(" "); }

function expect(css: string, w: float64, h: float64, want: string): void {
	const got = shown(placed(css, w, h));
	if (got !== want) { throw new Error(`${css} in ${w}x${h}: got ${got}, want ${want}`); }
}

function refusal(css: string): string {
	try { cssGradients(css); } catch (e) { return (e as Error).message; }
	return "";
}

const RED_BLUE = "0:255,0,0,1 1:0,0,255,1";

test "an angle and a side run through the box as CSS has them, downwards when none is given" {
	expect("linear-gradient(red, blue)", 200, 100, `100,0,100,100 ${RED_BLUE}`);
	expect("linear-gradient(to right, red, blue)", 200, 100, `0,50,200,50 ${RED_BLUE}`);
	expect("linear-gradient(0deg, red, blue)", 200, 100, `100,100,100,0 ${RED_BLUE}`);
	expect("linear-gradient(0.25turn, red, blue)", 200, 100, `0,50,200,50 ${RED_BLUE}`);
	expect("linear-gradient(100grad, red, blue)", 200, 100, `0,50,200,50 ${RED_BLUE}`);
	expect("linear-gradient(-90deg, red, blue)", 200, 100, `200,50,0,50 ${RED_BLUE}`);
	expect("linear-gradient(45deg, red, blue)", 100, 100, `0,100,100,0 ${RED_BLUE}`);
	expect("linear-gradient(45deg, red, blue)", 200, 100, `25,125,175,-25 ${RED_BLUE}`);
}

test "to a corner, the two corners beside it have the middle colour" {
	expect("linear-gradient(to bottom right, red, blue)", 200, 100, `60,-30,140,130 ${RED_BLUE}`);
	expect("linear-gradient(to left top, red, blue)", 200, 100, `140,130,60,-30 ${RED_BLUE}`);
}

test "RN: case, spaces and new lines do not matter" {
	const want = `100,0,100,100 ${RED_BLUE}`;
	expect("LiNeAr-GradieNt(To Bottom, Red, Blue)", 200, 100, want);
	expect(" linear-gradient(  to   bottom  ,  red   ,   blue  )  ", 200, 100, want);
	expect("linear-gradient(\n\tto bottom,\n\tred,\n\tblue\n)", 200, 100, want);
}

test "RN: stops without a place are spread, and none goes back" {
	assert stops("linear-gradient(red, green, blue)") === "0:255,0,0,1 0.5:0,128,0,1 1:0,0,255,1", "#1";
	assert stops("linear-gradient(red 0%, green, blue 60%, purple)") === "0:255,0,0,1 0.3:0,128,0,1 0.6:0,0,255,1 1:128,0,128,1", "#2";
	assert stops("linear-gradient(red 40%, blue 20%, green)") === "0:255,0,0,1 0.625:255,0,0,1 0.625:0,0,255,1 1:0,128,0,1", stops("linear-gradient(red 40%, blue 20%, green)");
	assert stops("linear-gradient(red 0% 50%, blue 50% 100%)") === "0:255,0,0,1 0.5:255,0,0,1 0.5:0,0,255,1 1:0,0,255,1", "two places";
}

test "a px place counts from the start of the line, which is cut to its stops" {
	expect("linear-gradient(red 20px, blue 80%)", 100, 200, `50,20,50,160 ${RED_BLUE}`);
	expect("linear-gradient(red -50%, blue 150%)", 100, 100, `50,-50,50,150 ${RED_BLUE}`);
	expect("linear-gradient(red 50%, blue 50%)", 100, 100, "50,-50,50,150 0:255,0,0,1 0.5:255,0,0,1 0.5:0,0,255,1 1:0,0,255,1");
}

test "a radial gradient's stops before its centre give the colour there, and the last one goes on" {
	expect("radial-gradient(circle 50px, red -50%, blue 50%)", 100, 100, "50,50,25,25 0:128,0,128,1 1:0,0,255,1");
	expect("radial-gradient(circle 50px, red 50%, blue 50%)", 100, 100, "50,50,75,75 0:255,0,0,1 0.333:255,0,0,1 0.333:0,0,255,1 1:0,0,255,1");
	expect("radial-gradient(circle 50px, red -20%, blue -10%)", 100, 100, "50,50,50,50 0:0,0,255,1 1:0,0,255,1");
}

test "RN: a hint bends the mix in nine stops, and one in the middle changes nothing" {
	assert stops("linear-gradient(red, 50%, blue)") === RED_BLUE, "middle";
	const bent = placed("linear-gradient(red, 20%, blue)", 100, 100).stops;
	assert bent.length === 11, `${bent.length} stops`;
	const middle = bent.filter(s => Math.abs(s.offset - 0.2) < 1e-6)[0].color;
	assert middle.r === 128 && middle.b === 128, `halfway at the hint: ${middle.r},${middle.b}`;
}

test "a clear stop fades its neighbour's colour and not to black" {
	assert stops("linear-gradient(red, transparent)") === "0:255,0,0,1 1:255,0,0,0", "after";
	assert stops("linear-gradient(red, transparent, blue)") === "0:255,0,0,1 0.5:255,0,0,0 0.5:0,0,255,0 1:0,0,255,1", "between";
}

test "a radial gradient takes the four extents, as a circle and as an ellipse" {
	const at = "at 50px 20px, red, blue)";
	expect("radial-gradient(red, blue)", 200, 100, `100,50,141.42,70.71 ${RED_BLUE}`);
	expect(`radial-gradient(circle closest-side ${at}`, 200, 100, `50,20,20,20 ${RED_BLUE}`);
	expect(`radial-gradient(circle farthest-side ${at}`, 200, 100, `50,20,150,150 ${RED_BLUE}`);
	expect(`radial-gradient(circle closest-corner ${at}`, 200, 100, `50,20,53.85,53.85 ${RED_BLUE}`);
	expect(`radial-gradient(circle ${at}`, 200, 100, `50,20,170,170 ${RED_BLUE}`);
	expect(`radial-gradient(closest-side ${at}`, 200, 100, `50,20,50,20 ${RED_BLUE}`);
	expect(`radial-gradient(farthest-side ${at}`, 200, 100, `50,20,150,80 ${RED_BLUE}`);
}

test "a radial gradient takes sizes, and one size is a circle" {
	expect("radial-gradient(40px, red, blue)", 200, 100, `100,50,40,40 ${RED_BLUE}`);
	expect("radial-gradient(40px 25%, red, blue)", 200, 100, `100,50,40,25 ${RED_BLUE}`);
	expect("radial-gradient(40px circle, red, blue)", 200, 100, `100,50,40,40 ${RED_BLUE}`);
	expect("radial-gradient(circle 40px, red, blue 20px)", 200, 100, `100,50,20,20 ${RED_BLUE}`);
	expect("radial-gradient(0px, red, blue)", 200, 100, `100,50,0,0 ${RED_BLUE}`);
}

test "RN: a position takes one, two or four words in either order" {
	const centre = (at: string): string => shown(placed(`radial-gradient(1px at ${at}, red, blue)`, 200, 100)).split(",").slice(0, 2).join(",");
	assert centre("left") === "0,50" && centre("bottom") === "100,100" && centre("30px") === "30,50", "one";
	assert centre("top left") === "0,0" && centre("right bottom") === "200,100" && centre("25% 75%") === "50,75" && centre("center top") === "100,0", "two";
	assert centre("top 10px right 20px") === "180,10" && centre("left 10% bottom 25%") === "20,75", "four";
}

test "the first gradient is the topmost, so the paints list it last" {
	const list = cssGradients("linear-gradient(rgba(255, 0, 0, 0.5), blue), radial-gradient(1px, white, black)");
	assert list.length === 2 && !list[0].radial && list[1].radial, "order as written";
	assert gradientPaints(list, 10, 20) === "r 1 0 0 1 5 10 0 0 1 0 0 2 0 255 255 255 1 1 0 0 0 1 l 1 0 0 1 0 0 5 0 5 20 2 0 255 0 0 0.5 1 0 0 255 1",
		gradientPaints(list, 10, 20);
	assert gradientPaints(list, 0, 20) === "" && gradientPaints([], 10, 20) === "", "nothing to paint";
	assert cssGradients(null).length === 0 && cssGradients("none").length === 0, "none";
}

test "what is not drawn is refused with its name" {
	for (const [css, why] of [
		["url(a.png)", "\"url\" is not drawn here"], ["conic-gradient(red, blue)", "conic-gradient"],
		["repeating-linear-gradient(red, blue)", "repeating-linear-gradient"], ["red", "\"red\""],
		["linear-gradient(red, nocolor)", "\"nocolor\" is not a colour"], ["linear-gradient(45, red, blue)", "\"45\""],
		["linear-gradient(to middle, red, blue)", "\"to middle\""], ["linear-gradient(to left right, red, blue)", "\"to left right\""],
		["linear-gradient(red 5em, blue)", "\"5em\""], ["linear-gradient(red, 20%)", "hint \"20%\""],
		["linear-gradient(red, 20%, 30%, blue)", "hint \"30%\""], ["linear-gradient(red)", "two colour stops"],
		["radial-gradient(circle 10px 20px, red, blue)", "one size"], ["radial-gradient(ellipse 10px, red, blue)", "two sizes"],
		["radial-gradient(-5px, red, blue)", "\"-5px\" is negative"], ["radial-gradient(circle at, red, blue)", "not a position"],
		["radial-gradient(at left right, red, blue)", "not a position"], ["radial-gradient(circle square, red, blue)", "\"square\""],
		["linear-gradient(red, blue", "linear-gradient"],
	]) {
		const message = refusal(css);
		assert message.startsWith(`backgroundImage "${css}"`) && message.indexOf(why) >= 0, `${css}: "${message}"`;
	}
}
