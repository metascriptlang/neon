import { Host, HostNode, NeonNode } from "./hostTypes";

export type Wire = (host: Host, node: HostNode) => void;

// A tag the element macro writes out where it stands: the host element, then one call per prop written. `held` names the
// props that need each other, and builds the element when one of them is written.
export interface HostTag<Tag extends string, P, H> {
	tag: Tag;
	held: (tag: string, props: H, wire: Wire, kids: NeonNode | null, take: Wire | null) => NeonNode;
}
