import { View, Text } from "../../src/components/primitives";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/hostTypes";
export function f(off: boolean): NeonNode { return element(<View onKeyDown={off ? null : (e) => { console.log(e.nope); }} />); }
