import { createSignal } from "../../../src/core/signal";
import { flush } from "../../../src/core/runtime";
import { NeonNode } from "../../../src/render/hostTypes";
import { mountGuest } from "../../../src/platform/raiser/guest";
import { GraphContent, DrawnContent, TableContent, InScene } from "./scene3dViews";

export { raiserDispatch, raiserDispose } from "../../../src/platform/raiser/guest";

const [items, setItemList] = createSignal<string[]>(["a", "b"]);
const [height, setHeightValue] = createSignal<float32>(1.0);

export function orbit(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(GraphContent(items, height)));
}

export function orbitDrawn(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(DrawnContent(items, height)));
}

export function table(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(TableContent()));
}

export function setItems(list: string): void {
	setItemList(list === "" ? [] : list.split(","));
	flush();
}

export function setHeight(y: number): void {
	setHeightValue(y as float32);
	flush();
}
