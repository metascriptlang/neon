import { createSignal } from "../../../src/core/signal";
import { flush } from "../../../src/core/runtime";
import { NeonNode } from "../../../src/render/hostTypes";
import { mountGuest } from "../../../src/platform/raiser/guest";
import { Orbit } from "./scene3dViews";

export { raiserDispatch, raiserDispose } from "../../../src/platform/raiser/guest";

const [items, setItemList] = createSignal<string[]>(["a", "b"]);
const [height, setHeightValue] = createSignal<float32>(1.0);

export function orbit(root: int32): void {
	mountGuest(root, (): NeonNode => Orbit(items, height));
}

export function setItems(list: string): void {
	setItemList(list === "" ? [] : list.split(","));
	flush();
}

export function setHeight(y: number): void {
	setHeightValue(y as float32);
	flush();
}
