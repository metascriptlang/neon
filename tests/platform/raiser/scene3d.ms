import { accessor, createSignal } from "../../../src/core/signal";
import { flush } from "../../../src/core/runtime";
import { NeonNode } from "../../../src/render/hostTypes";
import { mountGuest } from "../../../src/platform/raiser/guest";
import { GraphContent, DrawnContent, CameraContent, TableContent, ShadowContent, RibbonContent, BareContent, EditedModelContent, FontLabelContent, PlainLabelContent, ParticlesContent, InScene, ScaledScene, GlowingContent, WarmedScene, MorphFlagContent, PictureScene, ShownPicture, OrphanedPicture, PictureList, LooseSceneContent } from "./scene3dViews";
import { Pointer3DEvent } from "../../../src/components/scene3d";
import { stopPropagation } from "../../../src/render/event";
import { vec3 } from "../../../../void/src/math/math3d";
import { element } from "../../../src/macros/ui/element";
import { View, Void } from "../../../src/components/primitives";
import { useContext } from "../../../src/render/context";
import { getVoidAreaContext } from "../../../src/render/voidScope";
import { Host, HostNode, VoidArea } from "../../../src/render/hostTypes";
import { AreaResize, AreaPointerEvent, AreaPointerDevice, AreaPointerKind } from "../../../src/render/voidAreaHandle";

export { raiserDispatch, raiserDispose } from "../../../src/platform/raiser/guest";

const [items, setItemList] = createSignal<string[]>(["a", "b"]);
const [height, setHeightValue] = createSignal<float32>(1.0);

export function orbit(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(GraphContent(items, height)));
}

export function orbitDrawn(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(DrawnContent(items, height)));
}

const [words, setWordsValue] = createSignal<string>("words");
const [pictureWidth, setPictureWidthValue] = createSignal<int32>(128);

export function picture(root: int32): void {
	mountGuest(root, (): NeonNode => PictureScene(words, pictureWidth));
}

const [pictureShown, setPictureShownValue] = createSignal<boolean>(true);

export function shownPicture(root: int32): void {
	mountGuest(root, (): NeonNode => ShownPicture(words, pictureWidth, pictureShown));
}

export function orphanedPicture(root: int32): void {
	mountGuest(root, (): NeonNode => OrphanedPicture(words, pictureWidth, pictureShown));
}

export function pictureList(root: int32): void {
	mountGuest(root, (): NeonNode => PictureList(items, pictureWidth));
}

export function showPicture(shown: boolean): void {
	setPictureShownValue(shown);
	flush();
}

export function looseScene(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(LooseSceneContent()));
}

export function setWords(text: string, width: int32): void {
	setWordsValue(text);
	setPictureWidthValue(width);
	flush();
}

export function table(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(TableContent()));
}

const [shadowRed, setShadowRedValue] = createSignal<float32>(1.0);

const [flagWeights, setFlagWeightList] = createSignal<number[]>([]);

export function morphFlag(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(MorphFlagContent(flagWeights)));
}

export function setFlagWeights(list: string): void {
	const out: number[] = [];
	for (const w of list.split(",")) { out.push(parseFloat(w)); }
	setFlagWeightList(out);
	flush();
}

export function scaledScene(root: int32): void {
	mountGuest(root, (): NeonNode => ScaledScene(2.0));
}

export function glowing(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(GlowingContent()));
}

export function shadowCard(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(ShadowContent(shadowRed)));
}

export function ribbonOverCards(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(RibbonContent()));
}

export function setShadowRed(red: number): void {
	setShadowRedValue(red as float32);
	flush();
}

export function setItems(list: string): void {
	setItemList(list === "" ? [] : list.split(","));
	flush();
}

export function setHeight(y: number): void {
	setHeightValue(y as float32);
	flush();
}

let areaLog: string[] = [];

const AreaProbe: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
	const area = useContext(getVoidAreaContext());
	if (area === null) { throw new Error("AreaProbe mounts inside a Void"); }
	const handle = (area as VoidArea).hub.handle;
	handle.onResize((e: AreaResize): void => { areaLog.push(`resize ${e.pixelWidth}x${e.pixelHeight}@${e.scale}`); });
	handle.onFocus((focused: boolean): void => { areaLog.push(`focus ${focused}`); });
	handle.onPointer((e: AreaPointerEvent): void => {
		const kind = e.kind === AreaPointerKind.Motion ? "motion" : e.kind === AreaPointerKind.Leave ? "leave"
			: e.kind === AreaPointerKind.Button ? (e.pressed ? "press" : "release") : "wheel";
		areaLog.push(`${kind}${e.device === AreaPointerDevice.Touch ? " touch" : ""} ${e.pixelX},${e.pixelY}`);
	});
};

export function areaProbe(root: int32): void {
	mountGuest(root, (): NeonNode => element(<Void style={{ width: 300, height: 200 }}><View style={{ flex: 1 }}>{AreaProbe}</View></Void>));
}

export function areaQuiet(root: int32): void {
	mountGuest(root, (): NeonNode => element(<Void style={{ width: 300, height: 200 }}><View style={{ flex: 1 }} /></Void>));
}

export function takeAreaLog(): string {
	const out = areaLog.join(" | ");
	areaLog = [];
	return out;
}

const [cubeTurn, setCubeTurnValue] = createSignal<float32>(0.0);

export function setCubeTurn(turn: number): void {
	setCubeTurnValue(turn as float32);
	flush();
}

export function editedModel(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(EditedModelContent(false, cubeTurn)));
}

export function editedModelBadIndex(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(EditedModelContent(true, cubeTurn)));
}

export function fontLabel(root: int32): void {
	mountGuest(root, (): NeonNode => FontLabelContent("Card"));
}

export function plainLabel(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(PlainLabelContent()));
}

export function fontLabelUndeclared(root: int32): void {
	mountGuest(root, (): NeonNode => FontLabelContent("Nope"));
}

export function sparks(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(ParticlesContent()));
}

export function bare(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(BareContent()));
}

const [cameraX, setCameraXValue] = createSignal<float32>(0.0);
const presses: string[] = [];
const moves: string[] = [];

export function ownCamera(root: int32): void {
	mountGuest(root, (): NeonNode => InScene(CameraContent(cameraX, (e: Pointer3DEvent): void => {
		const { origin, direction } = e.ray;
		const along = vec3(origin.x + direction.x * e.distance, origin.y + direction.y * e.distance, origin.z + direction.z * e.distance);
		const off = Math.max(Math.abs(along.x - e.point.x), Math.abs(along.y - e.point.y), Math.abs(along.z - e.point.z));
		presses.push(off < 0.01 && e.distance > 1.0 ? "on its ray" : `${off} off its ray at ${e.distance}`);
	}, (e: Pointer3DEvent): void => {
		moves.push("card");
		if (moves.length > 1) { e.stopPropagation(); }
	}, (e: Pointer3DEvent): void => { moves.push("around it"); })));
}

export function setCameraX(x: number): void {
	setCameraXValue(x as float32);
	flush();
}

export function pressesHeard(): string {
	return presses.join(" | ");
}

export function movesHeard(): string { return moves.join(" | "); }

const [warming, setWarming] = createSignal<boolean>(true);
let precompiled: string[] = [];

export function warmed(root: int32): void {
	mountGuest(root, (): NeonNode => WarmedScene(warming, 0.0, (progress: float64): void => {
		precompiled.push(progress.toString());
		if (progress === 1.0) { setWarming(false); }
	}));
}

export function warmedBadBudget(root: int32): void {
	mountGuest(root, (): NeonNode => WarmedScene(accessor((): boolean => true), -1.0, (progress: float64): void => {}));
}

export function takePrecompiled(): string {
	const out = precompiled.join(",");
	precompiled = [];
	return out;
}
