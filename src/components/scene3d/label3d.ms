import { Accessor, untrack } from "../../core/signal";
import { createRenderEffect } from "../../core/effect";
import { Cleanup } from "../../core/types";
import { onCleanup } from "../../core/cleanup";
import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import { useContext } from "../../render/context";
import { getAreaFaceContext } from "../../platform/void/areaScope";
import { FontId } from "../../../../void/src/void2d/font";
import { Mat4, vec3, identity, determinant3x3 } from "../../../../void/src/math/math3d";
import { Color, rgba } from "../../../../void/src/void2d/types";
import { TextStyle } from "../../../../void/src/void2d/textLayout";
import { setColor, textStyle, setTextStyle } from "../../../../void/src/void2d/node";
import { Anchor, ANCHOR_CENTER } from "../../../../void/src/void3d/billboard";
import { CameraBasis, CameraView } from "../../../../void/src/void3d/camera";
import { NodeId3D, Transform3D, addGroup, setLocal, worldOf } from "../../../../void/src/void3d/scene";
import {
	WorldLabel, WorldLabelError, WorldLabelStyle, plainStyle, setLabelText, setLabelOutline, refreshLabel, faceCamera, closeLabel,
} from "../../../../void/src/void3d/worldLabel";
import { GROWING_POOL_LIMIT } from "../../../../void/src/void3d/uniformPool";
import {
	NodeProps, mountOwned, requireScene, localOf, bindNode, ownNode, mountNodeChildren, onBeforeRefresh, valueOr,
} from "./core";

export interface Label3DProps extends NodeProps {
	text: Accessor<string>;
	size?: Accessor<float32> | null;
	color?: Accessor<Color> | null;
	textStyle?: Accessor<TextStyle> | null;
	outlineWidth?: Accessor<float32> | null;
	outlineColor?: Accessor<Color> | null;
	pixelsPerUnit?: Accessor<float32> | null;
	anchor?: Accessor<Anchor> | null;
	billboard?: Accessor<boolean> | null;
}

const DEFAULT_SIZE: float32 = 16.0;
const DEFAULT_PIXELS_PER_UNIT: float32 = 100.0;

function sizeOf(props: Label3DProps): float32 {
	return valueOr<float32>(props.size, DEFAULT_SIZE);
}

function colorOf(props: Label3DProps): Color {
	return valueOr<Color>(props.color, rgba(1.0, 1.0, 1.0, 1.0));
}

function styleLabel(label: WorldLabel, style: TextStyle | null, size: float32, font: FontId): void {
	if (!(size > 0.0)) { throw new Error("Label3D: size must be positive"); }
	const base: TextStyle = style === null ? { ...label.text.textStyle(), font: font } : style as TextStyle;
	label.text.setTextStyle({ ...base, size: size });
	label.stale = true;
}

function colorLabel(label: WorldLabel, color: Color): void {
	label.text.setColor(color);
	label.stale = true;
}

function outlineLabel(label: WorldLabel, width: float32, color: Color): void {
	if (!(width >= 0.0)) { throw new Error("Label3D: outlineWidth must be nonnegative"); }
	when (voidTextOutline) {
		setLabelOutline(label, width, color);
	} else {
		if (width > 0.0) { throw new Error("Label3D: positive outlineWidth requires -d:voidTextOutline"); }
		setLabelOutline(label, width, color);
	}
}

export function Label3D(props: Label3DProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = requireScene("Label3D");
		if ((props.outlineWidth === null) !== (props.outlineColor === null)) {
			throw new Error("Label3D: provide outlineWidth and outlineColor together");
		}
		const font = useContext(getAreaFaceContext()).font;
		mountOwned((): void => {
			const state = scope.state;
			const scene = state.handle.scene;
			const local = localOf(props);
			const node = addGroup(scene, null, local);
			ownNode(state, node);
			let label: WorldLabel | null = null;
			let billboard = props.billboard === null ? false : untrack(props.billboard as () => boolean);
			let unposed = false;
			// What the label last faced; the next frame faces it again only when the label, its pose or the camera moved.
			let faced: WorldLabel | null = null;
			let facedPose = identity();
			let facedBasis: CameraBasis | null = null;
			const close = (): void => {
				const open = label;
				if (open !== null) {
					label = null;
					closeLabel(open);
				}
			};
			onCleanup(close);
			createRenderEffect<[float32, Anchor]>(
				(prev: [float32, Anchor] | null): [float32, Anchor] => [
					valueOr<float32>(props.pixelsPerUnit, DEFAULT_PIXELS_PER_UNIT),
					valueOr<Anchor>(props.anchor, ANCHOR_CENTER),
				],
				(value: [float32, Anchor], prev: [float32, Anchor] | null): Cleanup | null => {
					if (!(value[0] > 0.0)) { throw new Error("Label3D: pixelsPerUnit must be positive"); }
					untrack((): void => {
						const size = sizeOf(props);
						if (!(size > 0.0)) { throw new Error("Label3D: size must be positive"); }
						const made = WorldLabel.create(scene, node, props.text(), {
							...WorldLabelStyle.plainStyle(value[0]), fontSize: size, color: colorOf(props), anchor: value[1],
						});
						if (!made.ok) {
							const pool = made.error === WorldLabelError.Uniforms
								? ` (the scene's uniform pool has ${state.handle.context.uniforms.used} of ${GROWING_POOL_LIMIT} floats reserved)`
								: "";
							throw new Error("Label3D: WorldLabel.create failed: " + made.error.toString() + pool);
						}
						const next = made.value;
						try {
							styleLabel(next, props.textStyle === null ? null : (props.textStyle as () => TextStyle)(), size, font);
							if (props.outlineWidth !== null) {
								outlineLabel(next, (props.outlineWidth as () => float32)(), (props.outlineColor as () => Color)());
							}
						} catch (error) {
							closeLabel(next);
							throw error;
						}
						close();
						label = next;
					});
					state.invalidate();
					return null;
				},
			);
			if (props.billboard !== null) {
				createRenderEffect<boolean>(
					(prev: boolean | null): boolean => (props.billboard as () => boolean)(),
					(value: boolean, prev: boolean | null): Cleanup | null => {
						if (prev === null || value === billboard) { return null; }
						billboard = value;
						faced = null;
						const open = label;
						if (!value && open !== null) {
							open.posed = false;
							unposed = true;
						}
						state.invalidate();
						return null;
					},
				);
			}
			createRenderEffect<string>(
				(prev: string | null): string => props.text(),
				(value: string, prev: string | null): Cleanup | null => {
					const open = label;
					if (prev !== null && open !== null) { setLabelText(open, value); state.invalidate(); }
					return null;
				},
			);
			if (props.size !== null || props.textStyle !== null) {
				createRenderEffect<[TextStyle | null, float32]>(
					(prev: [TextStyle | null, float32] | null): [TextStyle | null, float32] => [
						props.textStyle === null ? null : (props.textStyle as () => TextStyle)(), sizeOf(props),
					],
					(value: [TextStyle | null, float32], prev: [TextStyle | null, float32] | null): Cleanup | null => {
						const open = label;
						if (prev !== null && open !== null) { styleLabel(open, value[0], value[1], font); state.invalidate(); }
						return null;
					},
				);
			}
			if (props.color !== null) {
				createRenderEffect<Color>(
					(prev: Color | null): Color => colorOf(props),
					(value: Color, prev: Color | null): Cleanup | null => {
						const open = label;
						if (prev !== null && open !== null) { colorLabel(open, value); state.invalidate(); }
						return null;
					},
				);
			}
			if (props.outlineWidth !== null) {
				const width = props.outlineWidth as () => float32;
				const color = props.outlineColor as () => Color;
				createRenderEffect<[float32, Color]>(
					(prev: [float32, Color] | null): [float32, Color] => [width(), color()],
					(value: [float32, Color], prev: [float32, Color] | null): Cleanup | null => {
						const open = label;
						if (prev !== null && open !== null) { outlineLabel(open, value[0], value[1]); state.invalidate(); }
						return null;
					},
				);
			}
			onBeforeRefresh(state, (view: CameraView): void => {
				const open = label;
				if (open === null) { return; }
				if (billboard) {
					const world = scene.worldOf(node);
					if (!world.ok) { throw new Error("Label3D: billboard has no world pose: " + world.error.toString()); }
					if (faced !== open || world.value != facedPose || view.basis != facedBasis) {
						if (world.value.determinant3x3() < 0.0) { throw new Error("Label3D: billboard needs ancestors that do not mirror"); }
						faceCamera(open, vec3(world.value.m41, world.value.m42, world.value.m43), view.basis);
						faced = open;
						facedPose = world.value;
						facedBasis = view.basis;
					}
				}
				if ((refreshLabel(open) || unposed) && !billboard) {
					unposed = false;
					setLocal(scene, open.node, {
						...Transform3D.identity(),
						scale: vec3((open.width as float32) / open.pixelsPerUnit, (open.height as float32) / open.pixelsPerUnit, 1.0),
					});
				}
			});
			bindNode(state, node, props, local);
			mountNodeChildren(scope, node, props, host, parent, before);
		});
	};
}
