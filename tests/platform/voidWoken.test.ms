import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { HostNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { Image } from "../../src/components/image";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { Text, View } from "../../src/components/primitives";
import { createVoidHost, familyFont, VoidHost } from "../../src/platform/void/host";
import { registerFace, FontStyle } from "../../../void/src/void2d/font";
import { clearChanges } from "../../../void/src/void2d/node";
import { paint as paintScene, isDirty } from "../../../void/src/void2d/scene";
import { frameEnd } from "../../../void/src/void2d/draw";
import { sleepAsync } from "std/core/promise";

const GREEN = "tests/device/assets/green.png";
const FONT = "../void/assets/font.ttf";

// A host that draws only the frames it is asked for, as an area of a phone and a canvas do. The first frame is painted;
// the later ones only settle the scene, because painting a picture needs a device this test has none of.
class WokenHost {
	vh: VoidHost;
	owed: boolean = true;
	frames: int32 = 0;

	constructor() {
		this.vh = createVoidHost();
		this.vh.onDirty((): void => { this.owed = true; });
	}

	turn(): void {
		if (!this.owed) { return; }
		this.owed = false;
		this.frames += 1;
		this.vh.layout(200.0, 200.0, 1.0);
		if (this.frames === 1) {
			this.vh.scene.paintScene(200.0, 200.0, 1.0);
			frameEnd();
		}
		this.vh.scene.clearChanges();
	}

	state(): string {
		return `${this.frames} frames drawn, scene dirty ${this.vh.scene.isDirty()}, owed ${this.owed}`;
	}
}

test "an Image that arrives after the frame that asked for it is drawn, and so is what changes after it" {
	const h = new WokenHost();
	let loaded = 0;
	const [ticks, setTicks] = createSignal(0);
	const dispose = render(element(<View style={{ width: 200, height: 200 }}>
		<Image source={{ uri: GREEN }} style={{ width: 100, height: 100 }} onLoad={(): void => { loaded += 1; }} />
		<Text>{ticks().toString()}</Text>
	</View>), h.vh.host, h.vh.root as HostNode);
	for (let turn = 0; turn < 200 && loaded === 0; turn += 1) {
		h.turn();
		await sleepAsync(5);
	}
	assert loaded === 1, `the picture never showed: ${h.state()}`;
	h.turn();
	h.turn();
	assert !h.owed, `a picture that is there asks for no more frames: ${h.state()}`;
	const before = h.frames;
	setTicks(1);
	flush();
	h.turn();
	assert h.frames === before + 1, `the next change is drawn: ${h.state()}`;
	dispose();
}

test "a picture another Image already holds is heard to load, on a host that draws only when woken" {
	const h = new WokenHost();
	const heard: string[] = [];
	const [second, setSecond] = createSignal(false);
	const dispose = render(element(<View style={{ width: 200, height: 200 }}>
		<Image source={{ uri: GREEN }} style={{ width: 50, height: 50 }} onLoad={(): void => { heard.push("first"); }} />
		<Show when={second()}>
			<Image source={{ uri: GREEN }} style={{ width: 50, height: 50 }} onLoad={(): void => { heard.push("second"); }} />
		</Show>
	</View>), h.vh.host, h.vh.root as HostNode);
	for (let turn = 0; turn < 200 && heard.length === 0; turn += 1) {
		h.turn();
		await sleepAsync(5);
	}
	for (let turn = 0; turn < 3; turn += 1) { h.turn(); }
	setSecond(true);
	flush();
	for (let turn = 0; turn < 20 && heard.length < 2; turn += 1) {
		h.turn();
		await sleepAsync(5);
	}
	assert heard.join("|") === "first|second", `${heard.join("|")}: ${h.state()}`;
	dispose();
}

test "a font another host resolves between two frames does not stop this host from asking for its next one" {
	const h = new WokenHost();
	const [ticks, setTicks] = createSignal(0);
	const dispose = render(element(<View style={{ width: 200, height: 200 }}><Text>{ticks().toString()}</Text></View>), h.vh.host, h.vh.root as HostNode);
	h.turn();
	h.turn();
	assert !h.owed && !h.vh.scene.isDirty(), `at rest: ${h.state()}`;
	registerFace(FONT, "Another Host", 400, FontStyle.Normal);
	assert familyFont("Another Host", 400, false).ok, "the other host's font resolves";
	const before = h.frames;
	setTicks(1);
	flush();
	h.turn();
	assert h.frames === before + 1, `the change is drawn: ${h.state()}`;
	dispose();
}
