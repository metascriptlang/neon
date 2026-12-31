import { NeonEvent, neonEvent } from "../render/event";
import { Style } from "../render/style";
import { Accessor, accessor, createSignal, untrack } from "../core/signal";
import { NeonNode } from "../render/node";
import { Host, HostNode } from "../render/hostTypes";
import { BasedElement, NoKids, Wire } from "../render/hostTag";
import { bindAttr } from "../render/bind";
import { setAttr } from "../render/hostAttrs";
import { addEvent } from "../render/hostEvents";
import { place } from "../render/reconcile";
import { AccessibilityProps, ViewHandle } from "./primitives";
import { ImageResizeMode, ImageSource } from "./props";
import { appServices } from "../api/appServices";
export { ImageResizeMode, ImageSource } from "./props";

export interface ImageHeldProps {
	source?: Accessor<ImageSource> | null;
	defaultSource?: Accessor<ImageSource> | null;
	onLoadStart?: (() => void) | null;
	onLoad?: ((e: NeonEvent) => void) | null;
	onError?: ((e: NeonEvent) => void) | null;
	onLoadEnd?: (() => void) | null;
}

export interface ImageProps extends AccessibilityProps, ImageHeldProps {
	resizeMode?: Accessor<ImageResizeMode> | null;
	blurRadius?: Accessor<number> | null;
	style?: Accessor<Style> | null;
	ref?: ((handle: ViewHandle) => void) | null;
	onLayout?: ((e: NeonEvent) => void) | null;
}

// RN's Image statics. A function component cannot carry members in msc (compiler card
// 2026-10-08-function-component-cannot-carry-static-members.md, WORKAROUND.md G1), so RN's
// `Image.getSize` / `Image.prefetch` are `ImageLoader.getSize` / `ImageLoader.prefetch`.
export class ImageLoader {
	static getSize(uri: string, success: (width: number, height: number) => void, failure: ((error: Error) => void) | null = null): void {
		appServices("Image.getSize").imageSize(uri, (width: number, height: number, error: string): void => {
			if (error === "") {
				success(width, height);
			} else if (failure !== null) {
				(failure as (e: Error) => void)(new Error(error));
			}
		});
	}

	static async prefetch(uri: string): Promise<boolean> {
		return await new Promise<boolean>((resolve) => {
			appServices("Image.prefetch").imageSize(uri, (width: number, height: number, error: string): void => {
				resolve(error === "");
			});
		});
	}
}

// RN defaultSource: the placeholder shows until the source is in the image cache, then the
// view switches to the source, which loads from that cache.
function sourceWithDefault(read: Accessor<ImageSource>, fallback: Accessor<ImageSource>, failed: (error: string) => void): Accessor<string> {
	const [ready, setReady] = createSignal<string>("");
	let asked = "";
	return accessor((): string => {
		const uri = read().uri;
		if (ready() === uri) { return uri; }
		if (asked !== uri) {
			asked = uri;
			untrack((): void => {
				appServices("Image.defaultSource").imageSize(uri, (width: number, height: number, error: string): void => {
					if (asked !== uri) { return; }
					if (error === "") { setReady(uri); } else { failed(error); }
				});
			});
		}
		return fallback().uri;
	});
}

export function imageRole(host: Host, node: HostNode): void { setAttr(host, node, "accessibilityRole", "image"); }

export function loadingImage(tag: string, props: ImageHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const { source, defaultSource: fallback, onLoadStart: start, onLoad: load, onError: fail, onLoadEnd: end } = props;
		const node = host.createElement(tag);
		imageRole(host, node);
		let shown = "";
		let wanted = "";
		const failed = (e: NeonEvent): void => {
			if (fail !== null) { fail(e); }
			if (end !== null) { end(); }
		};
		if (source !== null) {
			const pick: Accessor<string> = fallback === null
				? accessor((): string => source().uri)
				: sourceWithDefault(source, fallback as Accessor<ImageSource>, (error: string): void => {
					const e = neonEvent("error");
					e.value = error;
					failed(e);
				});
			bindAttr(host, node, "source", (): string | null => {
				wanted = source().uri;
				shown = pick();
				if (start !== null && shown === wanted) { start(); }
				return shown;
			});
		}
		wire(host, node);
		if (load !== null || end !== null) {
			addEvent(host, node, "onLoad", (e: NeonEvent): void => {
				if (shown !== wanted) { return; }
				if (load !== null) { load(e); }
				if (end !== null) { end(); }
			});
		}
		if (fail !== null || end !== null) { addEvent(host, node, "onError", (e: NeonEvent): void => { if (shown === wanted) { failed(e); } }); }
		if (take !== null) { take(host, node); }
		place(host, parent, node, before);
	};
}

export function Image(props: ImageProps): BasedElement<"image", ImageHeldProps, NoKids> { return { tag: "image", held: loadingImage, base: imageRole }; }
