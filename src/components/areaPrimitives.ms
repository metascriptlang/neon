import { Accessor } from "../core/signal";
import { NeonNode, VAttr, dynAttr } from "../render/node";
import { TextProps, View, ViewProps, textWith } from "./primitives";

export { ImeRect } from "./primitives";

export interface GridTextProps extends TextProps {
	// Where glyphs must not join, in UTF-16 units of the whole text: 1 keeps "fi" two letters in a font that joins them. One
	// at or past the end of the text does nothing, so a row may shrink before its breaks do.
	shapingBreaks?: Accessor<int32[]> | null;
}

export interface TextClientProps extends ViewProps {}

export function GridText(props: GridTextProps): NeonNode {
	const attrs: VAttr[] = [];
	const breaks = props.shapingBreaks;
	if (breaks !== null) {
		const read = breaks as Accessor<int32[]>;
		attrs.push(dynAttr("shapingBreaks", (): string | null => read().join(",")));
	}
	return textWith(props, attrs);
}

export function TextClient(props: TextClientProps): NeonNode { return View(props); }
