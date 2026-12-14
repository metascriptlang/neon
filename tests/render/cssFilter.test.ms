import { cssFilterSteps, isIdentityMatrix, FilterStepKind } from "../../src/render/cssFilter";

function near(a: float64, b: float64): boolean { return Math.abs(a - b) < 1e-6; }

function refusal(css: string): string {
	try { cssFilterSteps(css); } catch (e) { return (e as Error).message; }
	return "";
}

test "brightness multiplies R, G and B and leaves the offset at 0, as a number or a percentage" {
	for (const css of ["brightness(1.4)", "brightness(140%)"]) {
		const steps = cssFilterSteps(css);
		const m = steps[0].matrix;
		assert steps.length === 1 && steps[0].kind === FilterStepKind.Color, css;
		assert near(m[0], 1.4) && near(m[5], 1.4) && near(m[10], 1.4) && near(m[1], 0) && near(m[3], 0) && near(m[11], 0), `${css}: ${m.join(",")}`;
	}
}

test "contrast and invert carry the offset the spec gives them" {
	const c = cssFilterSteps("contrast(0.5)")[0].matrix;
	assert near(c[0], 0.5) && near(c[3], 0.25) && near(c[11], 0.25), `contrast(0.5): ${c.join(",")}`;
	const i = cssFilterSteps("invert(1)")[0].matrix;
	assert near(i[0], -1) && near(i[3], 1), `invert(1): ${i.join(",")}`;
}

test "grayscale(1) gives every channel the luminance weights, and saturate, sepia and hue-rotate at their neutral values change nothing" {
	const g = cssFilterSteps("grayscale(1)")[0].matrix;
	assert near(g[0], 0.2126) && near(g[1], 0.7152) && near(g[2], 0.0722) && near(g[4], 0.2126) && near(g[8], 0.2126), g.join(",");
	for (const css of ["saturate(1)", "sepia(0)", "hue-rotate(0deg)", "brightness(1)", "contrast(100%)"]) {
		assert isIdentityMatrix(cssFilterSteps(css)[0].matrix), `${css} is the identity`;
	}
}

test "adjacent colour functions multiply into one step in the order written, and blur and drop-shadow are steps of their own" {
	const merged = cssFilterSteps("brightness(2) contrast(0.5)");
	assert merged.length === 1, `one colour step: ${merged.length}`;
	const m = merged[0].matrix;
	assert near(m[0], 1) && near(m[3], 0.25), `brightness then contrast: x2, then x0.5 + 0.25: ${m.join(",")}`;
	const chain = cssFilterSteps("brightness(1.2) blur(4px) drop-shadow(2px 3px 5px #102030)");
	assert chain.length === 3 && chain[1].kind === FilterStepKind.Blur && chain[1].radius === 4, "blur splits the chain";
	const shadow = chain[2];
	assert shadow.kind === FilterStepKind.DropShadow && shadow.dx === 2 && shadow.dy === 3 && shadow.radius === 5 && shadow.color === "#102030", "drop-shadow reads its offsets, radius and colour";
	assert cssFilterSteps("none").length === 0 && cssFilterSteps(null).length === 0, "none is no step";
}

test "a function Neon does not draw, or a bad amount, is refused by name" {
	assert refusal("url(#f)").includes("url() is not a filter function"), refusal("url(#f)");
	assert refusal("brightness(-1)").includes("at or above 0"), refusal("brightness(-1)");
	assert refusal("hue-rotate(30)").includes("deg, turn or rad"), refusal("hue-rotate(30)");
}
