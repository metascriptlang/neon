// A scoped capture returns the pixels of the frame it was drawn in, cropped to the scope's root,
// with that area's frame number, once that frame is presented; a read outside the drawn callback and a capture outliving
// its area are refused.
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { render, HostNode } from "../../src/render/host";
import { Void, View } from "../../src/components/primitives";
import { VoidNode } from "../../src/platform/void/host";
import { AreaWindow, WindowArea, windowHost, windowNode, deliverResize, drawArea, readDrawnFrame } from "../../src/platform/void/windowHost";
import { DevScope, DevRefusal, DevActRefusal, ScopeFrame, AreaReadRefusal, openDevScope, scopeCapture } from "../../src/devtools/scope";
import { addFont } from "../../../void/src/void2d/font";
import { setup2d, preparePipelines } from "../../../void/src/void2d/draw";
import { BlendMode } from "../../../void/src/gpu/state";
import { setPresentHook } from "../../../void/src/gpu/frameCommit";
import { gfxSetup, fbWidth, fbHeight } from "../../../void/src/host/gpu";
import { voidCaptureEnvInt } from "../../../void/tests/capture/capture.h";

@include("../../../void/src/host/bridge.h");
extern function voidRunConfigured(
	w: int32, h: int32, sampleCount: int32, highDpi: int32,
	init: () => void, frame: () => void,
): void;

const RED = "#ff0000";
const BLUE = "#0000ff";
const [color, setColor] = createSignal(RED);
const areas: WindowArea[] = [];
let scope: DevScope | null = null;
let dispose: (() => void) | null = null;
let frames: int32 = 0;
let step: int32 = 0;
let firstFrame: int32 = 0;
let dropped: int32 = 0;
let presented: int32 = 0;

function fail(message: string): void {
	console.log("FAIL frame capture device:", message);
	process.exit(1);
}

function expectUniform(shot: ScopeFrame, r: int32, g: int32, b: int32, label: string): void {
	if (shot.x !== (20 as int32) || shot.y !== (10 as int32) || shot.width !== (60 as int32) || shot.height !== (30 as int32)) {
		fail(`${label}: crop ${shot.x},${shot.y} ${shot.width}x${shot.height}, expected 20,10 60x30`);
	}
	for (let i = 0; i < shot.rgba.length; i += 4) {
		if (shot.rgba[i] !== r || shot.rgba[i + 1] !== g || shot.rgba[i + 2] !== b || shot.rgba[i + 3] !== (255 as int32)) {
			fail(`${label}: pixel ${i / 4} is ${shot.rgba[i]},${shot.rgba[i + 1]},${shot.rgba[i + 2]},${shot.rgba[i + 3]}, expected ${r},${g},${b},255`);
		}
	}
}

function capture(onShot: (shot: ScopeFrame) => void): void {
	const asked = scopeCapture(scope as DevScope, (r: Result<ScopeFrame, DevActRefusal>): void => {
		if (!r.ok) {
			if (step === (3 as int32) && r.error.reason === DevRefusal.ScopeClosed) {
				dropped += 1;
				return;
			}
			fail(`capture refused at step ${step}: ${r.error.detail}`);
			return;
		}
		const shot = r.value;
		if (presented !== frames + 1) { fail(`the shot of frame ${frames} came after ${presented} presents, so the window waited for its receiver`); }
		if (shot.frame !== areas[0].drawn) { fail(`shot frame ${shot.frame}, area drew ${areas[0].drawn}`); }
		onShot(shot);
	});
	if (!asked.ok) { fail(`capture not taken: ${asked.error.detail}`); }
}

function init(): void {
	gfxSetup();
	setPresentHook((begin: int32): void => { if (begin === 0) { presented += 1; } });
	setup2d();
	preparePipelines([BlendMode.Alpha]);
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { fail("the test font did not load; run from the Neon checkout root beside ../void"); return; }
	const window: AreaWindow = {
		name: "frame capture device",
		font: font.value,
		family: null,
		pixelWidth: (): int32 => fbWidth(),
		pixelHeight: (): int32 => fbHeight(),
		requestFrame: (): void => {},
		dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		setCursor: null,
		opened: (area: WindowArea): void => { areas.push(area); },
		released: (area: WindowArea): void => {},
	};
	dispose = render(element(
		<Void style={{ backgroundColor: "#000000" }}>
			<View style={{ marginLeft: 20, marginTop: 10, width: 60, height: 30, backgroundColor: color() }} />
		</Void>
	), windowHost(window), windowNode("window"));
}

function frame(): void {
	if (areas.length !== 1) { fail(`the window opened ${areas.length} areas`); return; }
	const area = areas[0];
	if (frames === 0) { deliverResize(area, fbWidth(), fbHeight(), 1.0); }
	if (frames === 1) {
		let outside: Vec<uint8> = new Array(fbWidth() * fbHeight() * 4);
		if (readDrawnFrame(area, outside) !== AreaReadRefusal.OutsideDrawn) { fail("a read outside the drawn callback was not refused"); }
		const box = area.vh.tree.childrenOf(area.vh.root as VoidNode)[0] as unknown as HostNode;
		const opened = openDevScope(area.vh.host, box);
		if (!opened.ok) { fail("the box could not be scoped"); return; }
		scope = opened.value;
		capture((shot: ScopeFrame): void => {
			expectUniform(shot, 255, 0, 0, "capture asked before the change");
			firstFrame = shot.frame;
			step = 1;
		});
	}
	if (step === (1 as int32)) {
		setColor(BLUE);
		flush();
		step = 2;
		capture((shot: ScopeFrame): void => {
			expectUniform(shot, 0, 0, 255, "capture asked after the change");
			if (shot.frame <= firstFrame) { fail(`the second shot's frame ${shot.frame} is not after ${firstFrame}`); }
			step = 3;
		});
	}
	if (step === (3 as int32)) {
		capture((shot: ScopeFrame): void => { fail("a capture outliving its area was answered with a frame"); });
		(dispose as () => void)();
		if (dropped !== (1 as int32)) { fail(`the release refused ${dropped} pending captures, expected 1`); }
		console.log(`PASS frame capture device: ${fbWidth()}x${fbHeight()}, red then blue cropped to the box at frames ${firstFrame} and after; outside read and released area refused`);
		process.exit(0);
	}
	if (!drawArea(area)) { fail("the area did not draw"); return; }
	frames += 1;
	if (frames > 10) { fail(`no capture answered by frame ${frames}, step ${step}`); }
}

voidRunConfigured(200, 120, voidCaptureEnvInt("SAMPLES", 1), 0, init, frame);
