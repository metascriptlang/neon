import { createStore } from "../../src/core/store";
import { NeonNode } from "../../src/render/node";
import { element } from "../../src/macros/ui/element";

interface Named { name: string; }
function Badge(props: { title: string }): NeonNode { return element(<b>{props.title}</b>); }
const [state, setState] = createStore<Named>({ name: "a" });
const page = element(<div><Badge title={state.name} /></div>);
