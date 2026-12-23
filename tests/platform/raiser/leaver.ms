import { mountGuest } from "../../../src/platform/raiser/guest";
import { View, Text, Pressable, TextInput } from "../../../src/components/primitives";
import { Show } from "../../../src/macros/ui/flow";
import { NeonNode } from "../../../src/render/hostTypes";
import { createSignal } from "../../../src/core/signal";
import { flush } from "../../../src/core/runtime";
import { element } from "../../../src/macros/ui/element";

export { raiserDispatch, raiserDispose } from "../../../src/platform/raiser/guest";

function Leaver(): NeonNode {
	const [first, setFirst] = createSignal(true);
	const [second, setSecond] = createSignal(false);
	const [heard, setHeard] = createSignal<string>("");
	const add = (what: string): void => { setHeard(`${heard()} ${what}`); };
	return element(<View>
		<Pressable onPress={(): void => { setFirst(false); }}><Text>close</Text></Pressable>
		<Pressable onPress={(): void => { setFirst(false); flush(); setSecond(true); flush(); }}><Text>replace</Text></Pressable>
		<Text>{`heard${heard()}`}</Text>
		<Show when={first}><TextInput onBlur={(): void => { add("blur"); }} /></Show>
		<Show when={second}><TextInput onFocus={(): void => { add("focus"); }} /></Show>
	</View>);
}

export function leaver(root: int32): void {
	mountGuest(root, Leaver);
}
