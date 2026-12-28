import { Accessor } from "../../core/signal";
import { HostNode, NeonNode } from "../../render/hostTypes";
import { Color } from "../../../../void/src/void2d/color";
import { Align } from "../../../../void/src/void2d/textStyle";
import { PropKind } from "./wire";
import { GuestSpace, colorProp, elementIn, follow, real, textProp } from "./scene3d";

// Void's own, whose module loads native code.
struct Local2D {
	x: float32;
	y: float32;
	scaleX: float32;
	scaleY: float32;
	rotation: float32;
	pivotX: float32;
	pivotY: float32;
}

export interface Scene2DProps {
	clear?: Accessor<Color> | null;
	children?: NeonNode | null;
}

export interface LabelProps {
	text: Accessor<string>;
	size: Accessor<float32>;
	color: Accessor<Color>;
	maxWidth?: Accessor<float32> | null;
	textAlign?: Accessor<Align> | null;
	local?: Accessor<Local2D> | null;
}

export function Scene2D(props: Scene2DProps): NeonNode {
	return elementIn(GuestSpace.Picture, "scene2d", (node: HostNode): void => { colorProp(node, "clear", props.clear); }, props.children, GuestSpace.Scene2D);
}

export function Label(props: LabelProps): NeonNode {
	return elementIn(GuestSpace.Scene2D, "label", (node: HostNode): void => {
		textProp(node, "text", props.text);
		real(node, "size", props.size);
		colorProp(node, "color", props.color);
		real(node, "maxWidth", props.maxWidth);
		const align = props.textAlign;
		if (align !== null) { follow<Align>(node, "textAlign", PropKind.Number, align, (value: Align): number[] => [(value as int32) as number]); }
		follow<Local2D>(node, "local", PropKind.List, props.local,
			(l: Local2D): number[] => [l.x, l.y, l.scaleX, l.scaleY, l.rotation, l.pivotX, l.pivotY]);
	}, null);
}
