import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { flush } from "../../src/core/runtime";
import { HostNode, render } from "../../src/render/host";
import { Switch } from "../../src/components/switch";
import { Pressable, View } from "../../src/components/primitives";
import { VoidHost, VoidNode, createVoidHostWith } from "../../src/platform/void/host";
import { Scene2D, NodeRef, local, content, getChildAt } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { Color, rgba } from "../../../void/src/void2d/types";
import { addFont } from "../../../void/src/void2d/font";
import { setAttr } from "../../src/render/hostAttrs";

function host(): VoidHost {
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font did not load; run from the Neon checkout root beside ../void"); }
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), font.value);
}

function firstChild(vh: VoidHost, n: VoidNode): VoidNode { return vh.tree.childrenOf(n)[0]; }

function look(n: NodeRef): string {
	const c: Color = n.scene.paints[n.id.index].color;
	const byte = (v: float32): number => Math.round((v as float64) * 255);
	const at = n.local();
	const size = n.content();
	return `${size.w}x${size.h} at ${at.x},${at.y} in ${byte(c.r)},${byte(c.g)},${byte(c.b)},${byte(c.a)}`;
}

function drawn(sw: VoidNode): string { return look(sw.ref.getChildAt(0)) + "; " + look(sw.ref.getChildAt(1)); }

function press(vh: VoidHost, x: float32, y: float32): void {
	vh.pointerDown(x, y, 1);
	vh.pointerUp(x, y, 1);
	flush();
}

test "a Switch on the Void host is React Native Web's 40 by 20 track and thumb, and moves only when its value follows" {
	const vh = host();
	const [on, setOn] = createSignal(false);
	const heard: string[] = [];
	let accept = false;
	render(element(<View>
		<Switch value={on()} onValueChange={(v: boolean): void => { heard.push(v.toString()); if (accept) { setOn(v); } }} />
	</View>), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	const sw = firstChild(vh, firstChild(vh, vh.root as VoidNode));
	const off = "40x14 at 0,3 in 147,147,147,255; 20x20 at 0,0 in 250,250,250,255";
	assert drawn(sw) === off, drawn(sw);
	press(vh, 30.0, 10.0);
	assert heard.join(",") === "true" && drawn(sw) === off, `${heard.join(",")}: ${drawn(sw)}`;
	accept = true;
	press(vh, 30.0, 10.0);
	assert drawn(sw) === "40x14 at 0,3 in 33,150,243,128; 20x20 at 20,0 in 33,150,243,255", drawn(sw);
	press(vh, 5.0, 10.0);
	assert heard.join(",") === "true,true,false" && drawn(sw) === off, `${heard.join(",")}: ${drawn(sw)}`;
}

test "a Switch keeps its press from the Pressable around it, disabled too" {
	const vh = host();
	const [disabled, setDisabled] = createSignal(false);
	const heard: string[] = [];
	render(element(<Pressable onPress={(): void => { heard.push("row"); }}>
		<Switch value={true} disabled={disabled()} onValueChange={(v: boolean): void => { heard.push(v.toString()); }} />
		<View style={{ height: 20 }} />
	</Pressable>), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	press(vh, 10.0, 10.0);
	press(vh, 10.0, 30.0);
	assert heard.join(",") === "false,row", heard.join(",");
	setDisabled(true);
	flush();
	press(vh, 10.0, 10.0);
	assert heard.join(",") === "false,row", "a disabled Switch: " + heard.join(",");
	const sw = firstChild(vh, firstChild(vh, vh.root as VoidNode));
	assert drawn(sw) === "40x14 at 0,3 in 213,213,213,255; 20x20 at 20,0 in 189,189,189,255", drawn(sw);
}

test "a Switch takes its colours and its size from its props" {
	const vh = host();
	const [on, setOn] = createSignal(false);
	const [tall, setTall] = createSignal(true);
	render(element(<View>
		<Switch value={on()} thumbColor="#ff0000" trackColorOn="#00ff00" trackColorOff="#0000ff"
			style={tall() ? { height: 30 } : { width: 100, height: 20 }} />
	</View>), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	const sw = firstChild(vh, firstChild(vh, vh.root as VoidNode));
	assert drawn(sw) === "60x21 at 0,4.5 in 0,0,255,255; 30x30 at 0,0 in 255,0,0,255", drawn(sw);
	setOn(true);
	setTall(false);
	flush();
	vh.layout(200.0, 100.0);
	assert drawn(sw) === "100x14 at 0,3 in 0,255,0,255; 20x20 at 80,0 in 255,0,0,255", drawn(sw);
	let thrown = "";
	try { setAttr(vh.host, sw as unknown as HostNode, "thumbColor", "no such colour"); } catch (e) { thrown = String(e); }
	assert thrown.indexOf("Switch thumbColor") >= 0, thrown;
}
