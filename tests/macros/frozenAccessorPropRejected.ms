import { createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { element } from "../../src/macros/ui/element";

function Badge(props: { count: number }): NeonNode { return element(<b>{props.count}</b>); }
const [n, setN] = createSignal<number>(0);
const page = element(<div><Badge count={n} /></div>);
