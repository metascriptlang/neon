import { View, Text } from "../../src/components/primitives";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/hostTypes";
import { createSignal } from "../../src/core/signal";
const [n, setN] = createSignal<number>(1);
export const x: NeonNode = element(<View style={{ width: 1, width: n() }} />);
