import { ionCursor, imageCursorOf } from "../../src/platform/ion/cursor";
import { Cursor, ImageCursorSpec, imageCursor, parseImageCursor } from "../../src/render/style";
import { CursorArrow, CursorGrab, CursorGrabbing, CursorHand, CursorNotAllowed } from "../../../ion/src/index";

function specOf(cursor: Cursor): ImageCursorSpec {
	const spec = parseImageCursor(cursor);
	if (spec === null) { throw new Error(`"${cursor}" is not an image cursor`); }
	return spec as ImageCursorSpec;
}

test "a cursor Ion has no shape for shows the arrow" {
	assert ionCursor("pointer") === CursorHand;
	assert ionCursor("grab") === CursorGrab && ionCursor("grabbing") === CursorGrabbing && ionCursor("not-allowed") === CursorNotAllowed;
	assert ionCursor("wait") === CursorArrow && ionCursor("auto") === CursorArrow;
}

test "an image cursor that cannot be read, or is no image, leaves the cursor named after it" {
	const missing = imageCursor("tests/platform/fixtures/missing.png", 0, 0, "pointer");
	assert imageCursorOf(missing, specOf(missing)) === null && imageCursorOf(missing, specOf(missing)) === null, "a missing file";
	const text = imageCursor("tests/platform/ionCursor.test.ms", 0, 0);
	assert imageCursorOf(text, specOf(text)) === null, "a file that is no image";
	assert specOf(missing).fallback === "pointer";
}

test "an image cursor's file may hold a closing bracket" {
	const spec = specOf("url(/Users/a b/pointer (1).png) 3 4, default");
	assert spec.src === "/Users/a b/pointer (1).png" && spec.hotX === 3 && spec.hotY === 4, spec.src;
}
