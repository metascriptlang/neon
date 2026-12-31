import { Accessor } from "../core/signal";
import { HostTag } from "../render/hostTag";
import { TextHeldProps, TextProps, ViewHeldProps, ViewProps, heldText, respondingView } from "./primitives";

export { ImeRect } from "./primitives";

export interface GridTextProps extends TextProps {
	// Where glyphs must not join, in UTF-16 units of the whole text: 1 keeps "fi" two letters in a font that joins them. One
	// at or past the end of the text does nothing, so a row may shrink before its breaks do.
	shapingBreaks?: Accessor<int32[]> | null;
}

export interface TextClientProps extends ViewProps {}

export const GridText: HostTag<"text", GridTextProps, TextHeldProps> = { tag: "text", held: heldText };

export const TextClient: HostTag<"view", TextClientProps, ViewHeldProps> = { tag: "view", held: respondingView };
