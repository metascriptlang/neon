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

// A tag with parts nobody writes, a default role or a style of its own: `base` gives them to the element before any prop,
// and `held` gives them to the one it builds.
export interface BasedTag<Tag extends string, P, H> extends HostTag<Tag, P, H> {
	base: Wire;
}

// A tag that holds something for every element, a content container or a handle's state: `held` always builds it.
export interface HeldTag<Tag extends string, P, H> extends HostTag<Tag, P, H> {}
