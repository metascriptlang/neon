import { int32From } from "../../src/render/int32From";
import { fontWeightNumber } from "../../src/render/fontFace";
import { FontWeight } from "../../src/render/style";
import { decodeEntities } from "../../src/components/svg/xml";

// Until msc's parseInt gives NaN for a text with no number (recompiler ca08b4a69ab) it reads 0 there.
const TELLS_NO_NUMBER = Number.isNaN(parseInt("none") as number);

test "int32From reads the integer a text starts with, and gives null past what an int32 holds" {
	assert int32From("42") === 42 && int32From("-7px") === -7 && int32From("3.9") === 3;
	assert int32From("2147483647") === 2147483647 && int32From("-2147483648") === -2147483648;
	assert int32From("2147483648") === null && int32From("-2147483649") === null && int32From("1000000000000") === null;
}

test "a text with no number is null, a weight that is a word is refused by name, and an entity that is none stays as written" {
	assert decodeEntities("&#65;&#99999999999;") === "A&#99999999999;", decodeEntities("&#65;&#99999999999;");
	if (!TELLS_NO_NUMBER) { return; }
	for (const text of ["", "none", "NaN", "Infinity", "-"]) { assert int32From(text) === null, text; }
	assert decodeEntities("a&#abc;b") === "a&#abc;b", decodeEntities("a&#abc;b");
	const word: string = "semibold";
	let said = "";
	try { fontWeightNumber(word as FontWeight); } catch (e) { said = e.message; }
	assert said === "fontWeight \"semibold\" is not normal, bold or a number", said;
}
