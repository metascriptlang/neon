import { createSignal } from "../../src/core/signal";
import { NeonNode } from "../../src/render/node";
import { element } from "../../src/macros/ui/element";

function Badge(props: { title: string }): NeonNode { return element(<b>{props.title}</b>); }
const [n, setN] = createSignal(0);
const page = element(<div><Badge title={n() + "!"} /></div>);
