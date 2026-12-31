import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/hostTypes";
interface HostElement<Tag, H, K> { tag: Tag; held: H; kids: K; }
function Chip(props: { label: string }): HostElement<string, string, string> { return { tag: "", held: "", kids: "" }; }
export const x: NeonNode = element(<Chip label="x" />);
