import { wordSegments } from "../../../void/src/void2d/wordBreak";
import { codePoint, paragraphStart, TextRange, textRange } from "./textEditing";

interface Piece {
	range: TextRange;
	isWord: boolean;
}

function paragraphAt(text: string, at: int32): TextRange {
	const end = text.indexOf("\n", at) as int32;
	return textRange(paragraphStart(text, at), end < 0 ? text.length : end);
}

function piecesOf(text: string, paragraph: TextRange): Piece[] {
	const codepoints: int32[] = [];
	const offsets: int32[] = [];
	for (let i = paragraph.start; i < paragraph.end;) {
		const c = codePoint(text, i);
		codepoints.push(c);
		offsets.push(i);
		i += c > 0xffff ? 2 : 1;
	}
	offsets.push(paragraph.end);
	const pieces: Piece[] = [];
	for (const s of wordSegments(codepoints)) {
		pieces.push({ range: textRange(offsets[s.start], offsets[s.end]), isWord: s.wordLike });
	}
	return pieces;
}

// Forward to the end of a word, back to the start of one, and each side of a line feed is a stop.
export function wordBeyond(text: string, from: int32, forward: boolean): int32 {
	const paragraph = paragraphAt(text, from);
	if (forward) {
		if (from === paragraph.end) { return Math.min(from + 1, text.length); }
		for (const p of piecesOf(text, paragraph)) {
			if (p.isWord && p.range.end > from) { return p.range.end; }
		}
		return paragraph.end;
	}
	if (from === paragraph.start) { return Math.max(from - 1, 0); }
	const pieces = piecesOf(text, paragraph);
	for (let i = pieces.length - 1; i >= 0; i -= 1) {
		if (pieces[i].isWord && pieces[i].range.start < from) { return pieces[i].range.start; }
	}
	return paragraph.start;
}

// The word that holds the character at `at`, or the spaces or the sign that does.
export function wordAt(text: string, at: int32): TextRange {
	const paragraph = paragraphAt(text, at);
	const pieces = piecesOf(text, paragraph);
	for (const p of pieces) {
		if (at < p.range.end) { return p.range; }
	}
	return pieces.length === 0 ? paragraph : pieces[pieces.length - 1].range;
}
