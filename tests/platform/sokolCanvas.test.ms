import {
	runCanvas, canvasOptions, canvasFrameCounts,
} from "../../src/platform/sokol/canvas";
import {
	requestFrame, requestInputFrame, setFrameDriver,
} from "../../src/animation/frame";
import { Void, View } from "../../src/components/primitives";
import { Scene3D, Camera3D } from "../../src/components/scene3d";
import { element } from "../../src/macros/ui/element";
import { flush } from "../../src/core/runtime";
import { render } from "../../src/render/host";
import { NeonNode } from "../../src/render/node";
import { WindowArea, drawArea, windowHost, windowNode } from "../../src/platform/void/windowHost";
import { vec3 } from "../../../void/src/math/math3d";
import { addFont } from "../../../void/src/void2d/font";

@include("../../../void/src/platform/swapchain.h");
extern function voidSwapchainSampleCount(): int32;

when (voidDummy) {
	test "the canvas delivers input and animation before its first paint, at the samples the app asked for" {
		setFrameDriver(null);
		const log: string[] = [];
		const paints: number[] = [];
		const opts = canvasOptions(200, 100);
		opts.font = "../void/assets/font.ttf";
		opts.samples = 1;
		let result: int32 = -1;
		let failure = "";
		try { result = runCanvas(opts, (): NeonNode => {
			requestFrame((time: number): void => {
				log.push("animation");
				paints.push(canvasFrameCounts()[2]);
				requestFrame((next: number): void => { log.push("next frame"); });
			});
			requestInputFrame((time: number): void => {
				log.push("input");
				paints.push(canvasFrameCounts()[2]);
			});
			return <Void><View style={{ width: 20, height: 10 }} /></Void>;
		}); } catch (e) { failure = e.message; }
		setFrameDriver(null);
		assert failure === "", failure;
		assert result === 0;
		assert log.join(",") === "input,animation", log.join(",");
		assert paints.join(",") === "0,0", paints.join(",");
		assert canvasFrameCounts()[0] === 1;
		assert canvasFrameCounts()[2] === 1;
		assert voidSwapchainSampleCount() === 1, `the dummy swapchain runs at ${voidSwapchainSampleCount()} samples, its default being 4`;
	}

	import { DOOR_STAT_DRAWS, doorFrameStat } from "../../../void/src/gpu/doorGpu.ms";
	import { setup2d } from "../../../void/src/void2d/draw";
	import { gfxSetup } from "../../../void/src/host/gpu";

	@include("../../../void/src/host/bridge.h");
	extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

	function drawsOf(color: string, content: () => NeonNode): int64 {
		const font = addFont("../void/assets/font.ttf");
		if (!font.ok) { throw new Error("run from the Neon checkout root beside ../void"); }
		const areas: WindowArea[] = [];
		const dispose = render(element(
			<Void><View style={{ width: 200, height: 100, backgroundColor: color }}>{content()}</View></Void>
		), windowHost({
			name: "test window",
			font: font.value,
			pixelWidth: (): int32 => 200,
			pixelHeight: (): int32 => 100,
			requestFrame: (): void => {},
			dirty: (): void => {},
			setImeRect: (x: int32, y: int32, w: int32, h: int32): void => {},
			opened: (area: WindowArea): void => { areas.push(area); },
			released: (area: WindowArea): void => {},
		}), windowNode("window"));
		flush();
		if (!drawArea(areas[0])) { throw new Error("the area drew no frame"); }
		const draws = doorFrameStat(DOOR_STAT_DRAWS);
		dispose();
		return draws;
	}

	test "an opaque background over the whole window costs no draw, alone and under a Scene3D, and a translucent one costs one" {
		const nothing = (): NeonNode => element(<View />);
		const scene = (): NeonNode => element(
			<Scene3D><Camera3D active={true} position={vec3(0.0, 0.0, 5.0)} /></Scene3D>
		);
		const counts: string[] = [];
		voidRun(200, 100, (): void => {
			gfxSetup();
			setup2d();
		}, (): void => {
			for (const content of [nothing, scene]) {
				counts.push(`${drawsOf("transparent", content)} ${drawsOf("#121116", content)} ${drawsOf("#12111680", content)}`);
			}
		});
		assert counts.join(", ") === "0 0 1, 1 1 2", `draws with no background, an opaque and a translucent one, alone, then under a Scene3D: ${counts.join(", ")}`;
	}
}
