import { Style, setStyleField, mergeStyle } from "../../src/render/style";
import { styleToCss } from "../../src/render/css";
import { GridTemplate } from "../../../yoga/src/style";

const FILL_120: GridTemplate = {
	tracks: [{ size: { kind: "points", value: 120.0 }, max: { kind: "fr", value: 1.0 } }],
	repeat: "auto-fill", repeatStart: null, repeatCount: null,
};

test "grid keys write the CSS names with CSS track syntax" {
	const css = styleToCss({
		display: "grid",
		gridTemplateColumns: FILL_120,
		gridTemplateRows: { tracks: [{ size: { kind: "auto", value: null }, max: null }, { size: { kind: "fr", value: 2.0 }, max: null }], repeat: null, repeatStart: null, repeatCount: null },
		gridAutoRows: [{ size: { kind: "points", value: 40.0 }, max: null }],
		gridAutoFlow: "row dense",
		gridTemplateAreas: { rows: 1, columns: 2, areas: [{ name: "a", rowStart: 1, rowEnd: 2, columnStart: 1, columnEnd: 2 }] },
		gridArea: "a",
		gridColumnStart: 2,
		gridRowEnd: "span 2",
		order: 3,
		justifyItems: "stretch",
		boxSizing: "content-box",
		width: "fit-content",
	});
	assert css.includes("display:grid;"), css;
	assert css.includes("grid-template-columns:repeat(auto-fill, minmax(120px, 1fr));"), css;
	assert css.includes("grid-template-rows:auto 2fr;"), css;
	assert css.includes("grid-auto-rows:40px;"), css;
	assert css.includes("grid-auto-flow:row dense;"), css;
	assert css.includes("grid-template-areas:\"a .\";"), css;
	assert css.includes("grid-area:a;"), css;
	assert css.includes("grid-column-start:2;"), css;
	assert css.includes("grid-row-end:span 2;"), css;
	assert css.includes("order:3;"), css;
	assert css.includes("justify-items:stretch;"), css;
	assert css.includes("box-sizing:content-box;"), css;
	assert css.includes("width:fit-content;"), css;
}

test "a repeat window keeps the tracks around it" {
	const t: GridTemplate = {
		tracks: [
			{ size: { kind: "points", value: 10.0 }, max: null },
			{ size: { kind: "fr", value: 1.0 }, max: null },
			{ size: { kind: "points", value: 20.0 }, max: null },
		],
		repeat: "auto-fit", repeatStart: 1, repeatCount: 1,
	};
	assert styleToCss({ gridTemplateColumns: t }) === "grid-template-columns:10px repeat(auto-fit, 1fr) 20px;";
}

test "a track list refuses the per-property channel by name" {
	const s: Style = {};
	let said = "";
	try { setStyleField(s, "gridTemplateColumns", "1fr"); } catch (e) { said = e.message; }
	assert said.includes("gridTemplateColumns") && said.includes("track list"), said;
	setStyleField(s, "gridColumnStart", 3);
	setStyleField(s, "gridArea", "hero");
	assert s.gridColumnStart === 3 && s.gridArea === "hero";
	const merged = mergeStyle({ gridTemplateColumns: FILL_120 }, { gridArea: "x" });
	assert merged.gridTemplateColumns === FILL_120 && merged.gridArea === "x";
}
