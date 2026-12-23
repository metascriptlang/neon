import { View, Text } from "../../../src/components/primitives";
import { NeonNode } from "../../../src/render/hostTypes";
import { NeonEvent } from "../../../src/render/event";
import { createSignal } from "../../../src/core/signal";
import { element } from "../../../src/macros/ui/element";

export function Listener(): NeonNode {
	const [heard, setHeard] = createSignal<string>("");
	const add = (what: string): void => { setHeard(`${heard()} ${what}`); };
	return element(<View style={{ width: 200, height: 100 }} onPointerDown={(e: NeonEvent): void => { add(`down${e.button}`); }}
		onPointerUp={(e: NeonEvent): void => { add(`up${e.button}`); }} onWheel={(e: NeonEvent): void => { add("wheel"); }}>
		<Text>{`heard${heard()}`}</Text>
	</View>);
}
