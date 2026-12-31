import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { createSignal } from "../../src/core/signal";

const [side, setSide] = createSignal<string>("middle");
export const view = element(<View style={{ alignItems: side(), opacity: 1 }} />);
