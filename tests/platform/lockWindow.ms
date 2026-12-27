import { render } from "../../src/render/host";
import { NeonNode } from "../../src/render/node";
import { PointerLockOptions } from "../../src/render/pointerLock";
import { WindowPointerLock } from "../../src/platform/void/pointerLock";
import { AreaWindow, WindowArea, windowHost, windowNode, deliverResize } from "../../src/platform/void/windowHost";
import { FontId, addFont } from "../../../void/src/void2d/font";

const FONT_PATH = "../void/assets/font.ttf";

function loadedFont(): FontId {
	const r = addFont(FONT_PATH);
	if (!r.ok) { throw new Error("the test font did not load from " + FONT_PATH + "; run from the Neon checkout root beside ../void"); }
	return r.value;
}

// A window's pointer: `later` answers a request on a coming frame, `refusal` says no at once, `refused` on a coming frame.
export class FakeLock {
	held: boolean = false;
	later: boolean = false;
	refusal: string = "";
	refused: boolean = false;
	raw: boolean[] = [];

	window(): WindowPointerLock {
		return {
			request: (options: PointerLockOptions): Result<void, string> => {
				if (this.refusal !== "") { return Result.err(this.refusal); }
				this.raw.push(options.unadjustedMovement ?? false);
				if (!this.later) { this.held = true; }
				return Result.ok(null);
			},
			release: (): void => { this.held = false; },
			held: (): boolean => this.held,
			refused: (): boolean => this.refused,
		};
	}
}

export function openLockable(app: NeonNode, lock: FakeLock | null, scale: float64 = 1.0): WindowArea {
	const areas: WindowArea[] = [];
	const w: AreaWindow = {
		name: "lock window",
		font: loadedFont(),
		pixelWidth: (): int32 => 400 as int32,
		pixelHeight: (): int32 => 200 as int32,
		requestFrame: (): void => {},
		dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		pointerLock: lock === null ? null : (lock as FakeLock).window(),
		opened: (area: WindowArea): void => { areas.push(area); },
		released: (area: WindowArea): void => {},
	};
	render(app, windowHost(w), windowNode("window"));
	const area = areas[0];
	deliverResize(area, 400 as int32, 200 as int32, scale);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	return area;
}
