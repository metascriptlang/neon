import { mountGuest } from "../../../src/platform/raiser/guest";
import { ScrollView, View } from "../../../src/components/primitives";
import { NeonNode } from "../../../src/render/hostTypes";
import { NeonEvent } from "../../../src/render/event";
import { element } from "../../../src/macros/ui/element";
import { motionSettle } from "../../../src/motion/settle";

export { raiserDispatch, raiserDispose, raiserFrame } from "../../../src/platform/raiser/guest";

let scrolls: int32 = 0;
let scrolledY: number = 0;

export function list(root: int32): void {
	mountGuest(root, (): NeonNode => element(
		<ScrollView style={{ width: 100, height: 100 }} onScroll={(e: NeonEvent): void => { scrolls += 1; scrolledY = e.y; }}>
			<View style={{ width: 100, height: 4000 }} />
		</ScrollView>
	));
}

export function scrollState(): string {
	return `${scrolls} ${scrolledY}`;
}

export function settleAhead(): number {
	return motionSettle().settleAt - performance.now();
}
