import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { createSignal } from "../../src/core/signal";

const [ink, setInk] = createSignal<string>("red");
export const view = element(<View style={{ colour: ink() }} />);
