import { wordAt, wordBeyond } from "../../src/render/textWords";

function stops(text: string, forward: boolean): string {
	const seen: string[] = [];
	let at: int32 = forward ? 0 : text.length;
	const last: int32 = forward ? text.length : 0;
	while (at !== last && seen.length < 20) {
		at = wordBeyond(text, at, forward);
		seen.push(at.toString());
	}
	return seen.join(" ");
}

function word(text: string, at: int32): string {
	const r = wordAt(text, at);
	return text.slice(r.start, r.end);
}

test "a word move stops at the ends of words going on, and at their starts going back" {
	assert stops("two  words, here", true) === "3 10 16", stops("two  words, here", true);
	assert stops("two  words, here", false) === "12 5 0", stops("two  words, here", false);
	assert stops("(end) ", true) === "4 6" && stops("(end) ", false) === "1 0", "signs and spaces at the ends are passed over";
	assert stops("can't", true) === "5", "an apostrophe is inside its word";
}

test "a word move stops on both sides of a line feed" {
	assert stops("ab\n\ncd", true) === "2 3 4 6", stops("ab\n\ncd", true);
	assert stops("ab\n\ncd", false) === "4 3 2 0", stops("ab\n\ncd", false);
}

test "Vietnamese, accents apart from their letter and characters of two units keep their places" {
	assert stops("tiếng Việt", true) === "5 10", stops("tiếng Việt", true);
	assert stops("e\u0301t 𝒳𝒴 z", true) === "3 8 10", stops("e\u0301t 𝒳𝒴 z", true);
	assert stops("👍 ok", true) === "5", "an emoji is no word: " + stops("👍 ok", true);
}

test "a double press takes the word, the spaces or the sign under it" {
	assert word("two  words", 1) === "two" && word("two  words", 5) === "words", "the word";
	assert word("two  words", 3) === "  ", "the spaces between";
	assert word("a, b", 1) === ",", "the sign";
	assert word("one", 3) === "one", "past the last character is its word";
	assert word("a\nbc", 2) === "bc" && word("", 0) === "", "only its own row";
}
