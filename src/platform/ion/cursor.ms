import {
	Window, setCursor, CursorArrow, CursorHand, CursorIbeam, CursorCross, CursorResizeH, CursorResizeV,
	CursorGrab, CursorGrabbing, CursorNotAllowed, createCursor, setImageCursor, ImageCursor,
} from "../../../../ion/src/index";
import { Cursor, ImageCursorSpec, parseImageCursor } from "../../render/style";
import { decodeImage } from "../../../../void/src/assets/image";
import { LoadState } from "../../../../void/src/loader/load";
import { finishLoad, loadFile, releaseFile } from "../../../../void/src/loader/file";

// Ion keeps each image cursor until exit and holds at most 64, so one per image text, made the first time it shows; null
// for one that cannot be made.
const imageCursors = new Map<string, ImageCursor | null>();

function makeImageCursor(spec: ImageCursorSpec): ImageCursor {
	const file = loadFile(spec.src);
	defer releaseFile(file);
	if (finishLoad(file) === LoadState.Failed) { throw new Error(`cursor image "${spec.src}" cannot be read: ${file.error}`); }
	const decoded = decodeImage(file.bytes());
	if (!decoded.ok) { throw new Error(`cursor image "${spec.src}" does not decode: ${decoded.error}`); }
	const pixels = decoded.value;
	const rgba: uint8[] = [];
	for (const p of pixels.pixels) {
		for (let shift: uint32 = 0; shift < 32; shift += 8) { rgba.push(((p >> shift) & (255 as uint32)) as uint8); }
	}
	const made = createCursor(rgba, pixels.width, pixels.height, Math.round(spec.hotX) as int32, Math.round(spec.hotY) as int32);
	if (!made.ok) { throw new Error(`cursor image "${spec.src}": ${made.error}`); }
	return made.value;
}

// The image, or null for one that cannot be shown, which is said once: the cursor named after it shows, as in CSS.
export function imageCursorOf(cursor: Cursor, spec: ImageCursorSpec): ImageCursor | null {
	if (imageCursors.has(cursor)) { return imageCursors.get(cursor); }
	let made: ImageCursor | null = null;
	try {
		made = makeImageCursor(spec);
	} catch (error) {
		console.error(error.message);
	}
	imageCursors.set(cursor, made);
	return made;
}

export function showCursorOn(win: Window, cursor: Cursor): void {
	const spec = parseImageCursor(cursor);
	if (spec === null) {
		setCursor(win, ionCursor(cursor));
		return;
	}
	const image = imageCursorOf(cursor, spec);
	if (image === null) { setCursor(win, ionCursor(spec.fallback)); } else { setImageCursor(win, image as ImageCursor); }
}

// A cursor Ion has no shape for shows the arrow, as in Flutter (FlutterMouseCursorPlugin.mm:60 @f101991).
export function ionCursor(name: string): int32 {
	if (name === "pointer") { return CursorHand; }
	if (name === "text") { return CursorIbeam; }
	if (name === "crosshair") { return CursorCross; }
	if (name === "col-resize") { return CursorResizeH; }
	if (name === "row-resize") { return CursorResizeV; }
	if (name === "grab") { return CursorGrab; }
	if (name === "grabbing") { return CursorGrabbing; }
	if (name === "not-allowed") { return CursorNotAllowed; }
	return CursorArrow;
}
