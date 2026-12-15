import { Style, StyleValue } from "../../render/style";
import { GridTemplate, GridTrack, GridTemplateAreas } from "../../../../yoga/src/style";
import { gridTemplateText, gridTracksText, gridAreasText } from "../../render/css";
import { applyCssPropBody, applyCssBody, cssStyleExternBody } from "../../macros/style/fields";

cssStyleExternBody(0);

// docs/STYLE.md §5 — the browser's projection of the portable Style IR.
// A bare number is points, which on the web means px; a string ("50%", "auto")
// is already CSS.
function len(v: number | string | null): string {
	if (v === null) { return ""; }
	if (typeof v === "string") { return v as string; }
	return `${v as number}px`;
}

function num(v: StyleValue): string {
	if (v === null) { return ""; }
	if (typeof v === "number") { return `${v as number}`; }
	throw new Error(`style value "${v as string}" is not a number`);
}

function word(v: StyleValue): string {
	if (v === null) { return ""; }
	if (typeof v === "string") { return v as string; }
	throw new Error(`style value ${v as number} is not a string`);
}

function line(v: StyleValue): string {
	if (v === null) { return ""; }
	if (typeof v === "string") { return v as string; }
	return `${v as number}`;
}

function gridTemplate(v: GridTemplate | null): string {
	return v === null ? "" : gridTemplateText(v as GridTemplate);
}

function gridTracks(v: GridTrack[] | null): string {
	return v === null ? "" : gridTracksText(v as GridTrack[]);
}

function gridAreas(v: GridTemplateAreas | null): string {
	return v === null ? "" : gridAreasText(v as GridTemplateAreas);
}

applyCssPropBody(0);

applyCssBody(0);
