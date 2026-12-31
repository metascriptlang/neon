import { NeonNode } from "../../src/render/node";
import { Host, HostNode, MockNode, mockHost, render } from "../../src/render/host";
import { Style, StyleValue } from "../../src/render/style";
import { View } from "../../src/components/primitives";
import { setFrameDriver, useManualFrames } from "../../src/animation/frame";
import { MotionDocument, MotionKeyframe, ValueKind, colorValue, linearKeyframe } from "pulse/src/document";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { MotionSignals, useMotion } from "../../src/motion/neon";
import { setStylePropOf } from "../../src/render/hostStyle";

class Writes {
	whole: HostNode[] = [];
	keys: string[] = [];
}

function counted(writes: Writes): Host {
	const host = mockHost();
	const setStyle = host.features.setStyle!;
	const setProp = setStylePropOf(host);
	if (setProp === null) { throw new Error("the mock host has no per-key channel"); }
	host.features.setStyle = (node: HostNode, style: Style): void => {
		writes.whole.push(node);
		setStyle(node, style);
	};
	host.features.setStyleProp = (node: HostNode, name: string, value: StyleValue): void => {
		writes.keys.push(name);
		setProp(node, name, value);
	};
	return host;
}

function fade(slot: string): MotionDocument {
	return {
		version: 1,
		root: "main",
		clips: [
			{
				id: "main",
				duration: 160,
				tracks: [
					{
						slot,
						property: "opacity",
						kind: ValueKind.Number,
						keyframes: [linearKeyframe("o0", 0, 0), linearKeyframe("o1", 160, 1)],
					},
					{
						slot,
						property: "translateX",
						kind: ValueKind.Number,
						keyframes: [linearKeyframe("x0", 0, 0), linearKeyframe("x1", 160, 80)],
					},
				],
				placements: [],
				labels: [],
			},
		],
	};
}

const BASE: Style = { backgroundColor: "#2e86de", width: 100 };

function mountOver(host: Host, app: () => NeonNode): [MockNode, () => void] {
	const root = host.createElement("root");
	const node: NeonNode = (h: Host, parent: HostNode, before: HostNode | null): void => {
		app()(h, parent, before);
	};
	const dispose = render(node, host, root);
	return [root as unknown as MockNode, dispose];
}

test "a frame of the signals evaluator writes only the animated keys, through the per-key channel" {
	const frames = useManualFrames();
	const writes = new Writes();
	const signals = new MotionSignals();
	signals.number("a", "opacity", 0);
	signals.number("a", "translateX", 0);
	const [root, dispose] = mountOver(counted(writes), (): NeonNode => {
		useMotion(fade("a"), signals.bindings);
		return <View style={[BASE, { left: 1, top: 2 }, signals.style("a")]} />;
	});
	const view = root.children[0];
	const wholeAtMount = writes.whole.length;
	assert wholeAtMount >= 1 && writes.keys.length === 0, "mount applies the merged style whole";
	for (let frame = 1; frame <= 3; frame += 1) {
		writes.keys = [];
		frames.step(1);
		assert writes.whole.length === wholeAtMount, "frame " + frame.toString() + " rewrote the whole style: setStyle calls " + (writes.whole.length - wholeAtMount).toString();
		assert writes.keys.length === 2 && writes.keys.includes("opacity") && writes.keys.includes("transform"), "frame " + frame.toString() + " wrote per-key: [" + writes.keys.join(",") + "]";
	}
	const style = view.style as Style;
	assert style.left === 1 && style.top === 2 && style.width === 100 && style.backgroundColor === "#2e86de", "static keys keep their values";
	assert (style.opacity as number) > 0 && style.transform !== null, "the animated keys moved";
	dispose();
	setFrameDriver(null);
}

test "a later static layer still wins over the animated key" {
	const frames = useManualFrames();
	const writes = new Writes();
	const signals = new MotionSignals();
	signals.number("a", "opacity", 0);
	signals.number("a", "translateX", 0);
	const [root, dispose] = mountOver(counted(writes), (): NeonNode => {
		useMotion(fade("a"), signals.bindings);
		return <View style={[BASE, signals.style("a"), { opacity: 0.5 }]} />;
	});
	frames.step(3);
	const style = root.children[0].style as Style;
	assert style.opacity === 0.5, "the later layer's opacity wins: " + (style.opacity as number).toString();
	assert !writes.keys.includes("opacity"), "the shadowed key is never written per frame";
	dispose();
	setFrameDriver(null);
}

function tint(slot: string): MotionDocument {
	const red: MotionKeyframe = { ...linearKeyframe("c0", 0, 0), value: colorValue(1, 0, 0, 1) };
	const blue: MotionKeyframe = { ...linearKeyframe("c1", 160, 0), value: colorValue(0, 0, 1, 1) };
	return {
		version: 1,
		root: "main",
		clips: [
			{
				id: "main",
				duration: 160,
				tracks: [{ slot, property: "backgroundColor", kind: ValueKind.Color, keyframes: [red, blue] }],
				placements: [],
				labels: [],
			},
		],
	};
}

test "a slot whose only animated key is a colour writes that one key" {
	const frames = useManualFrames();
	const writes = new Writes();
	const signals = new MotionSignals();
	signals.color("a", "backgroundColor", colorValue(1, 0, 0, 1));
	const [root, dispose] = mountOver(counted(writes), (): NeonNode => {
		useMotion(tint("a"), signals.bindings);
		return <View style={[BASE, { left: 1 }, signals.style("a")]} />;
	});
	const wholeAtMount = writes.whole.length;
	for (let frame = 1; frame <= 3; frame += 1) {
		writes.keys = [];
		frames.step(1);
		assert writes.whole.length === wholeAtMount, "frame " + frame.toString() + " rewrote the whole style";
		assert writes.keys.length === 1 && writes.keys[0] === "backgroundColor", "frame " + frame.toString() + " wrote: [" + writes.keys.join(",") + "]";
	}
	const style = root.children[0].style as Style;
	assert style.backgroundColor !== "#2e86de" && style.width === 100 && style.left === 1, "the animated colour replaced the base colour only";
	dispose();
	setFrameDriver(null);
}

test "a rerun of the whole style replaces the per-key effects and the animation continues" {
	const frames = useManualFrames();
	const writes = new Writes();
	const signals = new MotionSignals();
	signals.number("a", "opacity", 0);
	signals.number("a", "translateX", 0);
	const [inset, setInset] = createSignal(1);
	const [root, dispose] = mountOver(counted(writes), (): NeonNode => {
		useMotion(fade("a"), signals.bindings);
		return <View style={[BASE, { left: inset() }, signals.style("a")]} />;
	});
	frames.step(1);
	const wholeBefore = writes.whole.length;
	setInset(7);
	flush();
	assert writes.whole.length === wholeBefore + 1, "the reactive layer rewrote the whole style once";
	assert (root.children[0].style as Style).left === 7, "the new static value applied";
	const opacityBefore = (root.children[0].style as Style).opacity as number;
	writes.keys = [];
	frames.step(1);
	assert writes.whole.length === wholeBefore + 1, "the frame after the rerun wrote no whole style";
	assert writes.keys.length === 2, "one write per animated key, none doubled by the old effects: [" + writes.keys.join(",") + "]";
	assert ((root.children[0].style as Style).opacity as number) > opacityBefore, "the animation continued";
	dispose();
	setFrameDriver(null);
}

test "disposing the root stops every per-key write" {
	const frames = useManualFrames();
	const writes = new Writes();
	const signals = new MotionSignals();
	signals.number("a", "opacity", 0);
	signals.number("a", "translateX", 0);
	const [root, dispose] = mountOver(counted(writes), (): NeonNode => {
		useMotion(fade("a"), signals.bindings);
		return <View style={[BASE, signals.style("a")]} />;
	});
	frames.step(1);
	assert writes.keys.length === 2, "the frame before dispose wrote its keys";
	dispose();
	const keysAfter = writes.keys.length;
	const wholeAfter = writes.whole.length;
	frames.step(3);
	assert writes.keys.length === keysAfter && writes.whole.length === wholeAfter, "no write after dispose";
	setFrameDriver(null);
}

test "a host without a per-key channel animates through the whole style" {
	const frames = useManualFrames();
	const writes = new Writes();
	const host = counted(writes);
	host.features.setStyleProp = null;
	const signals = new MotionSignals();
	signals.number("a", "opacity", 0);
	signals.number("a", "translateX", 0);
	const [root, dispose] = mountOver(host, (): NeonNode => {
		useMotion(fade("a"), signals.bindings);
		return <View style={[BASE, signals.style("a")]} />;
	});
	const wholeAtMount = writes.whole.length;
	frames.step(1);
	const first = (root.children[0].style as Style).opacity as number;
	frames.step(1);
	assert writes.whole.length === wholeAtMount + 2, "each frame rewrote the whole style: " + (writes.whole.length - wholeAtMount).toString();
	assert ((root.children[0].style as Style).opacity as number) > first, "the opacity moved";
	dispose();
	setFrameDriver(null);
}

test "a sheet entry layered under the slot style is merged inline and the animated keys still write per key" {
	const frames = useManualFrames();
	const writes = new Writes();
	const host = counted(writes);
	const classes: string[] = [];
	host.features.setStyleClass = (node: HostNode, id: string, css: string): void => { classes.push(id); };
	const sheet: Style = { cssId: "n_sheet", css: ".n_sheet{width:100px}", width: 100 };
	const signals = new MotionSignals();
	signals.number("a", "opacity", 0);
	signals.number("a", "translateX", 0);
	const [root, dispose] = mountOver(host, (): NeonNode => {
		useMotion(fade("a"), signals.bindings);
		return <View style={[sheet, signals.style("a")]} />;
	});
	writes.keys = [];
	frames.step(2);
	assert classes.length === 0, "the merge carries no class";
	assert writes.keys.length === 4, "two keys per frame: [" + writes.keys.join(",") + "]";
	dispose();
	setFrameDriver(null);
}
