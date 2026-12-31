import { Accessor } from "../core/signal";
import { HostElement } from "../render/hostTag";
import { TextHeldProps, TextProps, ViewHeldProps, ViewProps, heldText, respondingView } from "./primitives";

export { ImeRect } from "./primitives";

export interface GridTextProps extends TextProps {
	// Where glyphs must not join, in UTF-16 units of the whole text: 1 keeps "fi" two letters in a font that joins them. One
	// at or past the end of the text does nothing, so a row may shrink before its breaks do.
	shapingBreaks?: Accessor<int32[]> | null;
}

export interface TextClientProps extends ViewProps {}

export function GridText(props: GridTextProps): HostElement<"text", TextHeldProps> { return { tag: "text", held: heldText }; }

export function TextClient(props: TextClientProps): HostElement<"view", ViewHeldProps> { return { tag: "view", held: respondingView }; }
