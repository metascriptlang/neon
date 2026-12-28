import { int32From } from "../../src/render/int32From";
import { decodeEntities } from "../../src/components/svg/xml";

test "int32From reads the integer a text starts with" {
	assert int32From("42") === 42 && int32From("-7px") === -7 && int32From("3.9") === 3 && int32From("-3.9") === -3;
	assert int32From("2147483647") === 2147483647 && int32From("-2147483648") === -2147483648;
}

test "a text with no number, or with one an int32 does not hold, is null" {
	for (const text of ["", "none", "NaN", "Infinity", "-", "2147483648", "-2147483649", "1000000000000", "99999999999999999999", "1e+21"]) {
		assert int32From(text) === null, `"${text}" gave ${int32From(text)}`;
	}
}

test "an entity whose number is none, or too large, stays as written" {
	const said = decodeEntities("&#65;&#abc;&#99999999999;&#99999999999999999999;");
	assert said === "A&#abc;&#99999999999;&#99999999999999999999;", said;
}
