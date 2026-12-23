import { LayerAnchor } from "../../render/voidAreaHandle";
import { RenderTarget } from "../../../../void/src/gpu/target";
import { NodeRef, sprite, setTile, setSize, setPosition, setVisible, addChild, dispose, isLive, localToGlobal, globalToLocal, content } from "../../../../void/src/void2d/node";
import { premultipliedTargetTile, vec2 } from "../../../../void/src/void2d/types";
import { VoidHost, VoidNode } from "./host";

// A scene's finished frame drawn as a 2D image over its nested <Void>'s box, as Godot's SubViewportContainer draws its viewport.
export class AreaImage {
	private vh: VoidHost;
	private box: VoidNode;
	private anchor: LayerAnchor;
	private node: NodeRef | null = null;
	private overScreen: () => boolean;
	closed: boolean = false;

	constructor(vh: VoidHost, box: VoidNode, anchor: LayerAnchor, overScreen: () => boolean) {
		this.overScreen = overScreen;
		this.vh = vh;
		this.box = box;
		this.anchor = anchor;
	}

	// Whether the scene draws over the window's own pass this frame, with no image between.
	skipped(): boolean { return this.overScreen(); }

	show(target: RenderTarget): void {
		const slot = this.vh.layerSlot(this.anchor);
		if (slot === null) { return; }
		const size = this.box.ref.content();
		const tile = premultipliedTargetTile(target, size.w, size.h);
		let node = this.node;
		if (node === null || !(node as NodeRef).isLive()) {
			node = this.vh.scene.sprite(tile);
			(slot as NodeRef).addChild(node as NodeRef);
			this.node = node;
		}
		const at = (slot as NodeRef).globalToLocal(this.box.ref.localToGlobal(vec2(0.0, 0.0)));
		(node as NodeRef).setTile(tile).setSize(size.w, size.h).setPosition(at.x, at.y).setVisible(true);
	}

	hide(): void {
		const node = this.node;
		if (node !== null && (node as NodeRef).isLive()) { (node as NodeRef).setVisible(false); }
	}

	close(): void {
		this.closed = true;
		const node = this.node;
		this.node = null;
		if (node !== null && (node as NodeRef).isLive()) { (node as NodeRef).dispose(); }
	}
}
