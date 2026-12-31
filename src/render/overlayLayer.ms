import { Host, HostNode } from "./hostTypes";
import { Style } from "./style";
import { setStyle } from "./hostStyle";

export const TOP_LAYER: int32 = 2147483647;

const COVER: Style = { position: "absolute", top: 0, left: 0, right: 0, bottom: 0, zIndex: TOP_LAYER, pointerEvents: "box-none" };

export function overlayLayer(host: Host, root: HostNode): (node: HostNode) => HostNode {
	let layer: HostNode | null = null;
	return (node: HostNode): HostNode => {
		if (layer === null) {
			const made = host.createElement("view");
			setStyle(host, made, COVER);
			host.append(root, made);
			layer = made;
		}
		return layer as HostNode;
	};
}
