// CSS text for a Style at run time — what the string renderer writes into a
// `style="…"` attribute (docs/STYLE.md §5).
//
// Third spelling of the same vocabulary, beside the rule text the macro bakes
// at expansion (macros/ui/style.ms cssDecl) and the CSSOM writes in
// platform/browser/dom.jms. Kept apart for the same reason those two are: each
// consumes a different form — a Node at expansion, a CSSOM object, a runtime
// Style. tests/render/ssrStyle.test.ms pins this one against the macro's rule
// text so the pair cannot drift apart silently.
//
// One emitter per unit rule rather than one emitter plus a name table: the
// call site already knows whether a field is a length, a bare ratio or a word,
// same split as len/num/word in the DOM host.

import { Style } from "./style";
import { GridTemplate, GridTrack, GridTrackSize, GridTemplateAreas } from "../../../yoga/src/style";
import { styleToCssBody } from "../macros/style/fields";

function kebabCase(name: string): string {
	const lower = "abcdefghijklmnopqrstuvwxyz";
	let out = "";
	for (let i = 0; i < name.length; i += 1) {
		const c = name.charCodeAt(i);
		if (c >= 65 && c <= 90) {
			out = out + "-" + lower.charAt(c - 65);
		} else {
			out = out + name.charAt(i);
		}
	}
	return out;
}

// A bare number is points, which on the web is px; a string is already CSS.
function cssLen(name: string, v: number | string | null): string {
	if (v === null) { return ""; }
	if (typeof v === "string") { return v === "" ? "" : kebabCase(name) + ":" + (v as string) + ";"; }
	return kebabCase(name) + ":" + `${v as number}` + "px;";
}

function cssPx(name: string, v: number | null): string {
	if (v === null) { return ""; }
	return kebabCase(name) + ":" + `${v as number}` + "px;";
}

// flex, the flex ratios, aspectRatio, opacity — unitless in CSS too.
function cssRatio(name: string, v: number | null): string {
	if (v === null) { return ""; }
	return kebabCase(name) + ":" + `${v as number}` + ";";
}

function cssWord(name: string, v: string | null): string {
	if (v === null || v === "") { return ""; }
	return kebabCase(name) + ":" + (v as string) + ";";
}

function trackSizeText(t: GridTrackSize, what: string): string {
	return match (t.kind) {
		"auto" => "auto",
		"max-content" => "max-content",
		"points" => `${t.value as number}px`,
		"percent" => `${t.value as number}%`,
		"fr" => `${t.value as number}fr`,
		"fit-content" => `fit-content(${t.value as number}px)`,
	};
}

function trackText(t: GridTrack): string {
	if (t.max === null) { return trackSizeText(t.size, "track"); }
	return `minmax(${trackSizeText(t.size, "min")}, ${trackSizeText(t.max as GridTrackSize, "max")})`;
}

function tracksText(tracks: GridTrack[], from: int32, to: int32): string {
	let out = "";
	for (let i = from; i < to; i += 1) { out = out + (out === "" ? "" : " ") + trackText(tracks[i]); }
	return out;
}

// CSS grid-template-columns/rows text for a typed track list; the repeat window is Yoga's
// (repeatStart, repeatCount) wrapped in repeat(auto-fill | auto-fit, ...).
export function gridTemplateText(t: GridTemplate): string {
	const n = t.tracks.length as int32;
	if (t.repeat === null) { return tracksText(t.tracks, 0, n); }
	const start = t.repeatStart === null ? 0 : t.repeatStart as int32;
	const count = t.repeatCount === null ? n - start : t.repeatCount as int32;
	const head = tracksText(t.tracks, 0, start);
	const body = `repeat(${t.repeat as string}, ${tracksText(t.tracks, start, start + count)})`;
	const tail = tracksText(t.tracks, start + count, n);
	return (head === "" ? "" : head + " ") + body + (tail === "" ? "" : " " + tail);
}

export function gridTracksText(tracks: GridTrack[]): string {
	return tracksText(tracks, 0, tracks.length as int32);
}

// grid-template-areas: one quoted row per grid row, "." for a cell no area covers.
export function gridAreasText(t: GridTemplateAreas): string {
	let out = "";
	for (let r = 1; r <= t.rows; r += 1) {
		let row = "";
		for (let c = 1; c <= t.columns; c += 1) {
			let name = ".";
			for (const a of t.areas) {
				if (r >= a.rowStart && r < a.rowEnd && c >= a.columnStart && c < a.columnEnd) { name = a.name; }
			}
			row = row + (c === 1 ? "" : " ") + name;
		}
		out = out + (r === 1 ? "" : " ") + `"${row}"`;
	}
	return out;
}

// A grid line: a bare number is a line index (no unit), a string is "auto" or "span N".
function cssLine(name: string, v: number | string | null): string {
	if (v === null) { return ""; }
	if (typeof v === "string") { return v === "" ? "" : kebabCase(name) + ":" + (v as string) + ";"; }
	return kebabCase(name) + ":" + `${v as number}` + ";";
}

function cssGridTemplate(name: string, v: GridTemplate | null): string {
	if (v === null) { return ""; }
	return kebabCase(name) + ":" + gridTemplateText(v as GridTemplate) + ";";
}

function cssGridTracks(name: string, v: GridTrack[] | null): string {
	if (v === null) { return ""; }
	return kebabCase(name) + ":" + gridTracksText(v as GridTrack[]) + ";";
}

function cssGridAreas(name: string, v: GridTemplateAreas | null): string {
	if (v === null) { return ""; }
	return kebabCase(name) + ":" + gridAreasText(v as GridTemplateAreas) + ";";
}

// Field by field in declaration order, because unset is `null` rather than
// absence and the flat IR has no key iteration.
styleToCssBody(0);
