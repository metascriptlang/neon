import { NeonNode } from "../render/hostTypes";
import { Text, TextProps, View, ViewProps } from "./primitives";

export { ImeRect } from "./primitives";

export interface GridTextProps extends TextProps {}

export interface TextClientProps extends ViewProps {}

export function GridText(props: GridTextProps): NeonNode { return Text(props); }

export function TextClient(props: TextClientProps): NeonNode { return View(props); }
