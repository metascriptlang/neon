import { View, Text } from "../../../src/components/primitives";
import { createSignal, Accessor } from "../../../src/core/signal";
import { NeonNode } from "../../../src/render/hostTypes";
import { NeonEvent } from "../../../src/render/event";
import { fireEvent } from "../../../src/render/host";
import { Style } from "../../../src/render/style";
import { Step, say, traced } from "./record";

export const plainState: string[] = [];
function check(name: string, make: () => NeonNode, steps: Step[]): void { plainState.push(name + " " + traced(make, steps, [])); }

const [n, setN] = createSignal<number>(1);
class Pane { left: number = 0; sizes: number[] = [100, 200]; open: boolean = false; }
const pane = new Pane();
let zoom = 1;
const [tick, setTick] = createSignal<number>(0);
function Split(): NeonNode {
	return <View onLayout={(e: NeonEvent): void => { pane.left = 40; pane.sizes[0] = 300; pane.open = true; zoom = 2; setTick(tick() + 1); }}>
		<View style={{ zIndex: tick(), left: pane.left, width: pane.sizes[0], height: 10 * zoom, opacity: pane.open ? 1 : 0 }} />
		<Text style={[{ fontSize: 12 * zoom, lineHeight: tick() + 20 }]}>t</Text>
	</View>;
}
check("handler moves plain fields, then a signal", Split, [{ name: "layout", run: (r) => { fireEvent(r.children[0], "onLayout"); } }]);
check("prop beside", () => <View accessibilityLabel={(pane.left + tick()).toString()} style={tick() > 0 ? ({ left: pane.left } as Style) : ({ left: 1 } as Style)} />, [{ name: "move", run: (r) => { pane.left = 77; setTick(9); } }]);
