import { styleTable, stylesOverlap } from "../../src/macros/style/fields";

const fields = @comptime { return styleTable().map((row: string[]): string => row[0]); };

function overlapping(field: string): string {
	return fields.filter((other: string): boolean => other !== field && stylesOverlap(field, other)).join(" ");
}

test "a broad field overlaps each narrower one of its family" {
	assert overlapping("padding") === "paddingHorizontal paddingVertical paddingTop paddingBottom paddingLeft paddingRight paddingStart paddingEnd", overlapping("padding");
	assert overlapping("borderRadius") === "borderTopLeftRadius borderTopRightRadius borderBottomRightRadius borderBottomLeftRadius borderTopStartRadius borderTopEndRadius borderBottomStartRadius borderBottomEndRadius", overlapping("borderRadius");
	assert overlapping("flex") === "flexGrow flexShrink flexBasis", overlapping("flex");
	assert overlapping("overflow") === "overflowX overflowY", overlapping("overflow");
	assert overlapping("gap") === "rowGap columnGap", overlapping("gap");
}

test "a left or right edge overlaps the start and the end, which differ by direction" {
	assert overlapping("marginLeft") === "margin marginHorizontal marginStart marginEnd", overlapping("marginLeft");
	assert overlapping("left") === "inset start end", overlapping("left");
	assert overlapping("borderStartWidth") === "borderWidth borderRightWidth borderLeftWidth", overlapping("borderStartWidth");
}

test "fields of different edges or families do not overlap" {
	assert !stylesOverlap("paddingTop", "paddingBottom");
	assert !stylesOverlap("paddingLeft", "marginLeft");
	assert !stylesOverlap("borderTopWidth", "borderTopColor");
	assert !stylesOverlap("borderTopLeftRadius", "borderBottomLeftRadius");
	assert overlapping("width") === "" && overlapping("color") === "" && overlapping("borderStyle") === "", overlapping("borderStyle");
}
