import { Host, HostNode, NeonNode } from "./hostTypes";

export type Wire = (host: Host, node: HostNode) => void;

// What stands inside a tag.
export interface Kids {}
export interface NoKids {}

// What the function of a tag returns, such as View(props: ViewProps): the element macro reads the function and writes the tag
// out where it stands, one call per prop written, and nothing calls it. `held` takes the props that need each other, and
// builds the element when one of them is written.
export interface HostElement<Tag extends string, H, K = Kids> {
	tag: Tag;
	held: (tag: string, props: H, wire: Wire, kids: NeonNode | null, take: Wire | null) => NeonNode;
}

// A tag with parts nobody writes, a default role or a style of its own: `base` gives them to the element before any prop,
// and `held` gives them to the one it builds.
export interface BasedElement<Tag extends string, H, K = Kids> extends HostElement<Tag, H, K> {
	base: Wire;
}

// A tag that holds something for every element, a content container or a touch: `held` always builds it.
export interface HeldElement<Tag extends string, H, K = Kids> extends HostElement<Tag, H, K> {}
