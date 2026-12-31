import { mountGuest, HostPlace } from "../../../src/platform/raiser/guest";
import { View, Text } from "../../../src/components/primitives";
import { Show, For } from "../../../src/macros/ui/flow";
import { element } from "../../../src/macros/ui/element";
import { createSignal } from "../../../src/core/signal";
import { flush } from "../../../src/core/runtime";
import { NeonNode } from "../../../src/render/hostTypes";
import { NeonEvent } from "../../../src/render/event";

export { raiserDispatch, raiserDispose } from "../../../src/platform/raiser/guest";

const [placeShown, setPlaceShown] = createSignal(true);

export function showPlace(shown: boolean): void {
	setPlaceShown(shown);
	flush();
}

const [placeNames, setPlaceNames] = createSignal<string[]>(["preview"]);

export function dropPlaces(): void {
	setPlaceNames([]);
	flush();
}

export function listed(root: int32): void {
	mountGuest(root, (): NeonNode => element(<View>
		<Text>editor</Text>
		<For each={placeNames()}>{(name: string): NeonNode => element(<HostPlace name={name} />)}</For>
	</View>));
}

const [placeKeys, setPlaceKeys] = createSignal<string[]>(["first"]);

export function keepPlaces(keys: string): void {
	setPlaceKeys(keys.split(","));
	flush();
}

export function rekeyed(root: int32): void {
	mountGuest(root, (): NeonNode => element(<View>
		<For each={placeKeys()}>{(key: string): NeonNode => element(<View><Text>{key}</Text><HostPlace name="preview" /></View>)}</For>
	</View>));
}

export function canvas(root: int32): void {
	const own = (e: NeonEvent): void => { if (e.button !== 1) { e.stopPropagation(); } };
	mountGuest(root, (): NeonNode => element(<View style={{ width: 200, height: 100 }} onPointerDownCapture={own} onPointerUpCapture={own}
		onWheelCapture={(e: NeonEvent): void => { if (e.metaKey) { e.stopPropagation(); } }}>
		<HostPlace name="preview" style={{ width: 200, height: 100 }} />
	</View>));
}

export function editor(root: int32): void {
	mountGuest(root, (): NeonNode => element(<View>
		<Text>editor</Text>
		<Show when={placeShown}><HostPlace name="preview" /></Show>
	</View>));
}

export function twoPlaces(root: int32): void {
	mountGuest(root, (): NeonNode => element(<View>
		<HostPlace name="preview" />
		<HostPlace name="preview" />
	</View>));
}
