import { NeonEvent } from "../render/event";
import { Style, layerStyles } from "../render/style";
import { Accessor, createSignal } from "../core/signal";
import { onCleanup } from "../core/cleanup";
import { Host, HostNode } from "../render/hostTypes";
import { NeonNode } from "../render/node";
import { HeldElement, NoKids, Wire } from "../render/hostTag";
import { applyRef, bindAttr, bindStyleAll } from "../render/bind";
import { place } from "../render/reconcile";
import { AccessibilityProps } from "./primitives";
import { Permissions, PermissionResponse } from "../api/permissions";
import { setAttr } from "../render/hostAttrs";
import { addEvent } from "../render/hostEvents";

when (js && !server) {
	import "../platform/browser/camera";
} else when (c && !server && (ios || android || (macos && !testBuild))) {
	import "../platform/native/camera";
}

export type CameraType = "back" | "front";
export type FlashMode = "off" | "on" | "auto";

export struct CameraMountError {
	message: string;
}

export interface CameraPictureOptions {
	quality?: number | null;
	base64?: boolean | null;
	skipProcessing?: boolean | null;
}

export interface CameraCapturedPicture {
	uri: string;
	width: number;
	height: number;
	format: string;
	base64: string | null;
}

export interface CameraViewHeldProps {
	facing?: Accessor<CameraType> | null;
	flash?: Accessor<FlashMode> | null;
	active?: Accessor<boolean> | null;
	mirror?: Accessor<boolean> | null;
	style?: Accessor<Style> | null;
	ref?: ((handle: CameraViewHandle) => void) | null;
	onCameraReady?: (() => void) | null;
	onMountError?: ((error: CameraMountError) => void) | null;
}

export interface CameraViewProps extends AccessibilityProps, CameraViewHeldProps {
	onLayout?: ((e: NeonEvent) => void) | null;
}

interface PendingPicture {
	id: int32;
	resolve: (reply: string) => void;
}

const FIELD = "\x1f";
let nextPicture: int32 = 1;

class CameraSlot {
	host: Host;
	node: HostNode;
	mounted: boolean = false;
	pictures: PendingPicture[] = [];

	constructor(host: Host, node: HostNode) {
		this.host = host;
		this.node = node;
	}

	command(name: string, argument: string): void {
		if (!this.mounted) {
			throw new Error(`CameraView.${name} was called while the CameraView is not mounted`);
		}
		setAttr(this.host, this.node, "command", name + FIELD + argument);
	}

	settle(value: string): void {
		const cut = value.indexOf(FIELD);
		const id = parseInt(cut < 0 ? value : value.substring(0, cut)) as int32;
		for (let i = 0; i < this.pictures.length; i += 1) {
			if (this.pictures[i].id === id) {
				const pending = this.pictures[i];
				this.pictures.splice(i, 1);
				pending.resolve(cut < 0 ? "" : value.substring(cut + 1, value.length));
				return;
			}
		}
	}

	unmount(): void {
		this.mounted = false;
		const pending = this.pictures.slice(0, this.pictures.length);
		this.pictures.splice(0, this.pictures.length);
		for (const picture of pending) { picture.resolve("error" + FIELD + "the CameraView was unmounted before the picture was taken"); }
	}
}

function fieldNumber(fields: string[], at: int32): number {
	if (at >= fields.length || fields[at] === "") { return 0; }
	return parseFloat(fields[at]);
}

export function decodePicture(reply: string): CameraCapturedPicture {
	const fields = reply.split(FIELD);
	if (fields[0] === "error") {
		throw new Error("CameraView.takePictureAsync: " + (fields.length > 1 ? fields[1] : "the picture failed"));
	}
	if (fields[0] !== "ok" || fields.length < 4) { throw new Error("CameraView: the host sent a malformed picture: " + reply); }
	const base64 = fields.length > 4 && fields[4] !== "" ? fields[4] : null;
	return { uri: fields[1], width: fieldNumber(fields, 2), height: fieldNumber(fields, 3), format: "jpg", base64 };
}

export class CameraViewHandle {
	private slot: CameraSlot;

	constructor(slot: CameraSlot) {
		this.slot = slot;
	}

	async takePictureAsync(options: CameraPictureOptions = {}): Promise<CameraCapturedPicture> {
		const quality = options.quality ?? 1;
		if (!(quality >= 0 && quality <= 1)) {
			throw new Error(`CameraView.takePictureAsync: quality must be between 0 and 1, got ${quality}`);
		}
		const id = nextPicture;
		nextPicture += 1;
		const reply = await new Promise<string>((resolve) => {
			this.slot.command("takePicture", id.toString() + FIELD + quality.toString() + FIELD + ((options.base64 ?? false) ? "1" : "0"));
			this.slot.pictures.push({ id, resolve });
		});
		const picture = decodePicture(reply);
		return picture;
	}

	pausePreview(): void { this.slot.command("pausePreview", ""); }
	resumePreview(): void { this.slot.command("resumePreview", ""); }
}

const CAMERA_BASE: Style = { overflow: "hidden", backgroundColor: "#000000" };

export function liveCamera(tag: string, props: CameraViewHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const { facing, flash, active, mirror, style, onCameraReady: ready, onMountError: failed, ref: grab } = props;
		const node = host.createElement(tag);
		const slot = new CameraSlot(host, node);
		bindAttr(host, node, "facing", (): string | null => { const at: CameraType = facing === null ? "back" : facing(); return at; });
		bindAttr(host, node, "flash", (): string | null => { const mode: FlashMode = flash === null ? "off" : flash(); return mode; });
		bindAttr(host, node, "active", (): string | null => active === null || active() ? "true" : "false");
		bindAttr(host, node, "mirror", (): string | null => mirror !== null && mirror() ? "true" : "false");
		wire(host, node);
		bindStyleAll(host, node, (): Style => style === null ? CAMERA_BASE : layerStyles([CAMERA_BASE, style()]));
		addEvent(host, node, "onPicture", (e: NeonEvent): void => { slot.settle(e.value); });
		if (ready !== null) { addEvent(host, node, "onCameraReady", (e: NeonEvent): void => { ready(); }); }
		if (failed !== null) { addEvent(host, node, "onMountError", (e: NeonEvent): void => { failed({ message: e.value }); }); }
		applyRef(node, (n: HostNode): void => {
			slot.mounted = true;
			onCleanup((): void => { slot.unmount(); });
			if (grab !== null) { grab(new CameraViewHandle(slot)); }
		});
		place(host, parent, node, before);
	};
}

export function CameraView(props: CameraViewProps): HeldElement<"camera", CameraViewHeldProps, NoKids> { return { tag: "camera", held: liveCamera }; }

export class Camera {
	static async requestCameraPermissionsAsync(): Promise<PermissionResponse> {
		const answered = await Permissions.request("camera");
		return answered;
	}

	static async getCameraPermissionsAsync(): Promise<PermissionResponse> {
		const checked = await Permissions.check("camera");
		return checked;
	}

	static async requestMicrophonePermissionsAsync(): Promise<PermissionResponse> {
		const answered = await Permissions.request("microphone");
		return answered;
	}

	static async getMicrophonePermissionsAsync(): Promise<PermissionResponse> {
		const checked = await Permissions.check("microphone");
		return checked;
	}
}

export function useCameraPermissions(): [Accessor<PermissionResponse | null>, () => Promise<PermissionResponse>] {
	const [permission, setPermission] = createSignal<PermissionResponse | null>(null);
	Permissions.check("camera").then((checked: PermissionResponse): void => { setPermission(checked); });
	const request = async (): Promise<PermissionResponse> => {
		const answered = await Permissions.request("camera");
		setPermission(answered);
		return answered;
	};
	return [permission, request];
}
