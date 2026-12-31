import { NeonEvent } from "../render/event";
import { int32From } from "../render/int32From";
import { Style, layerStyles } from "../render/style";
import { Accessor } from "../core/signal";
import { onCleanup } from "../core/cleanup";
import { Host, HostNode } from "../render/hostTypes";
import { NeonNode } from "../render/node";
import { HeldElement, NoKids, Wire } from "../render/hostTag";
import { applyRef, bindAttr, bindStyleAll } from "../render/bind";
import { place } from "../render/reconcile";
import { AccessibilityProps } from "./primitives";
import { setAttr } from "../render/hostAttrs";
import { addEvent } from "../render/hostEvents";

when (js && !server) {
	import "../platform/browser/media";
} else when (c && !server && (ios || android || (macos && !testBuild))) {
	import "../platform/native/video";
}

export interface VideoSource {
	uri: string;
}

export type VideoResizeMode = "none" | "contain" | "cover" | "stretch";

export struct VideoNaturalSize {
	width: float64;
	height: float64;
	orientation: string;
}

export struct OnLoadStartData {
	isNetwork: boolean;
	type: string;
	uri: string;
}

export struct OnLoadData {
	currentTime: float64;
	duration: float64;
	naturalSize: VideoNaturalSize;
}

export struct OnProgressData {
	currentTime: float64;
	playableDuration: float64;
	seekableDuration: float64;
}

export struct VideoErrorDetail {
	errorString: string;
	localizedDescription: string;
	code: int32;
}

export struct OnVideoErrorData {
	error: VideoErrorDetail;
}

export interface VideoHeldProps {
	source?: Accessor<VideoSource> | null;
	paused?: Accessor<boolean> | null;
	muted?: Accessor<boolean> | null;
	volume?: Accessor<float64> | null;
	rate?: Accessor<float64> | null;
	repeat?: Accessor<boolean> | null;
	resizeMode?: Accessor<VideoResizeMode> | null;
	controls?: Accessor<boolean> | null;
	progressUpdateInterval?: Accessor<float64> | null;
	style?: Accessor<Style> | null;
	ref?: ((handle: VideoHandle) => void) | null;
	onLoadStart?: ((data: OnLoadStartData) => void) | null;
	onLoad?: ((data: OnLoadData) => void) | null;
	onProgress?: ((data: OnProgressData) => void) | null;
	onEnd?: (() => void) | null;
	onError?: ((data: OnVideoErrorData) => void) | null;
}

export interface VideoProps extends AccessibilityProps, VideoHeldProps {
	onLayout?: ((e: NeonEvent) => void) | null;
}

class VideoSlot {
	host: Host;
	node: HostNode;
	mounted: boolean = true;

	constructor(host: Host, node: HostNode) {
		this.host = host;
		this.node = node;
	}

	command(name: string, argument: string): void {
		if (!this.mounted) {
			throw new Error(`Video.${name} was called while the Video is not mounted`);
		}
		setAttr(this.host, this.node, "command", name + "\x1f" + argument);
	}
}

export class VideoHandle {
	private slot: VideoSlot;

	constructor(slot: VideoSlot) {
		this.slot = slot;
	}

	seek(seconds: float64): void {
		if (!(seconds >= 0)) { throw new Error(`Video.seek needs a time of 0 or more seconds, got ${seconds}`); }
		this.slot.command("seek", seconds.toString());
	}

	pause(): void { this.slot.command("pause", ""); }
	resume(): void { this.slot.command("resume", ""); }
}

function fieldNumber(fields: string[], at: int32): float64 {
	if (at >= fields.length || fields[at] === "") { return 0; }
	return parseFloat(fields[at]);
}

export function isNetworkUri(uri: string): boolean {
	return uri.startsWith("http://") || uri.startsWith("https://");
}

function flag(host: Host, node: HostNode, name: string, value: Accessor<boolean> | null): void {
	bindAttr(host, node, name, (): string | null => value !== null && value() ? "true" : "false");
}

function decimal(host: Host, node: HostNode, name: string, value: Accessor<float64> | null, fallback: float64): void {
	bindAttr(host, node, name, (): string | null => (value === null ? fallback : value()).toString());
}

// react-native-video's default progressUpdateInterval.
const PROGRESS_EVERY_MS: float64 = 250;

const VIDEO_BASE: Style = { overflow: "hidden" };

function setPlayback(host: Host, node: HostNode, props: VideoHeldProps): void {
	const source = props.source;
	let uri = "";
	if (source !== null) {
		const read = source as Accessor<VideoSource>;
		bindAttr(host, node, "source", (): string | null => {
			uri = read().uri;
			return uri;
		});
	}
	flag(host, node, "paused", props.paused);
	flag(host, node, "muted", props.muted);
	decimal(host, node, "volume", props.volume, 1);
	decimal(host, node, "rate", props.rate, 1);
	flag(host, node, "repeat", props.repeat);
	flag(host, node, "controls", props.controls);
	decimal(host, node, "progressUpdateInterval", props.progressUpdateInterval, PROGRESS_EVERY_MS);
	const mode = props.resizeMode;
	if (mode !== null) {
		const read = mode as Accessor<VideoResizeMode>;
		bindAttr(host, node, "resizeMode", (): string | null => { const m: VideoResizeMode = read(); return m; });
	}
	const start = props.onLoadStart;
	if (start !== null) {
		addEvent(host, node, "onLoadStart", (e: NeonEvent): void => {
			const at = e.value !== "" ? e.value : uri;
			start({ isNetwork: isNetworkUri(at), type: "", uri: at });
		});
	}
	const load = props.onLoad;
	if (load !== null) {
		addEvent(host, node, "onLoad", (e: NeonEvent): void => {
			const fields = e.value.split("\x1f");
			load({
				currentTime: fieldNumber(fields, 1),
				duration: fieldNumber(fields, 0),
				naturalSize: {
					width: fieldNumber(fields, 2),
					height: fieldNumber(fields, 3),
					orientation: fieldNumber(fields, 3) > fieldNumber(fields, 2) ? "portrait" : "landscape",
				},
			});
		});
	}
	const progress = props.onProgress;
	if (progress !== null) {
		addEvent(host, node, "onProgress", (e: NeonEvent): void => {
			const fields = e.value.split("\x1f");
			progress({
				currentTime: fieldNumber(fields, 0),
				playableDuration: fieldNumber(fields, 1),
				seekableDuration: fieldNumber(fields, 2),
			});
		});
	}
	const end = props.onEnd;
	if (end !== null) { addEvent(host, node, "onEnd", (e: NeonEvent): void => { end(); }); }
	const fail = props.onError;
	if (fail !== null) {
		addEvent(host, node, "onError", (e: NeonEvent): void => {
			const cut = e.value.indexOf("\x1f");
			const code = cut < 0 ? 0 : int32From(e.value.substring(0, cut)) ?? 0;
			const text = cut < 0 ? e.value : e.value.substring(cut + 1, e.value.length);
			fail({ error: { errorString: text, localizedDescription: text, code } });
		});
	}
}

export function playingVideo(tag: string, props: VideoHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const node = host.createElement(tag);
		setPlayback(host, node, props);
		wire(host, node);
		const user = props.style;
		bindStyleAll(host, node, (): Style => user === null ? VIDEO_BASE : layerStyles([VIDEO_BASE, user()]));
		const grab = props.ref;
		if (grab !== null) {
			applyRef(node, (n: HostNode): void => {
				const slot = new VideoSlot(host, n);
				onCleanup((): void => { slot.mounted = false; });
				grab(new VideoHandle(slot));
			});
		}
		place(host, parent, node, before);
	};
}

export function Video(props: VideoProps): HeldElement<"video", VideoHeldProps, NoKids> { return { tag: "video", held: playingVideo }; }
