import { Accessor } from "../core/signal";
import { Host, HostNode, NeonNode } from "./hostTypes";
import { Style } from "./style";

export type Wire = (host: Host, node: HostNode) => void;

// A tag the element macro writes out where it stands: the host element, then one call per prop written. `held` names the
// props that need each other, and builds the element when one of them is written. Every tag takes a style, so the macro
// writes one without reading the tag's props.
export interface HostTag<Tag extends string, P extends { style?: Accessor<Style> | null }, H> {
	tag: Tag;
	held: (tag: string, props: H, wire: Wire, kids: NeonNode | null, take: Wire | null) => NeonNode;
}
