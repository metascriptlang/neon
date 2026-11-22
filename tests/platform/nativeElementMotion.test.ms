import { controlledAt, heldOnly, markSteps, mockLayerEngine, wallLikeDriver } from "./layerSupport";
import { nativeLayerEngine, nativeViewOf, runApp } from "../../src/platform/native/host";
import { presentedComponent } from "../../src/platform/native/layerMotion";
import { MotionRoute } from "../../src/motion/route";
import { NativeElementValue } from "../../src/motion/native";
import { motionSettle } from "../../src/motion/settle";
import { Pressable, View, ViewHandle } from "../../src/components/primitives";
import { NeonNode } from "../../src/render/node";
import { HostNode } from "../../src/render/hostTypes";
import { MotionSignals, useAnimatedValue, useMotion } from "../../src/motion/neon";
import {
	LayerComponent,
	installLayerEngine,
	layerEngine,
	LayerEngine,
} from "../../src/platform/native/layerEngine";
import { ManualFrames, setFrameDriver, useManualFrames } from "../../src/animation/frame";
import { Accessor, createSignal } from "../../src/core/signal";
import { createEffect } from "../../src/core/effect";
import { createRoot } from "../../src/core/owner";
import { flush } from "../../src/core/runtime";
import { Cleanup } from "../../src/core/types";
import { Show } from "../../src/macros/ui/flow";
import { LayoutAnimation } from "../../src/motion/layoutAnimation";
import { Easing } from "pulse/src/easing";
import {
	MotionDocument,
	MotionTrack,
	colorValue,
	MotionValue,
	linearKeyframe,
} from "pulse/src/document";
import { MotionPlayer, motionOptions } from "pulse/src/player";
import { ManualClock } from "pulse/src/clock";
import { motionElements } from "../../src/motion/waapi";
import { nativeElementValue, nativeMotionPlayer, nativeOwns } from "../../src/motion/native";
import { MotionPolicy } from "pulse/src/policy";
import { decayConfig } from "pulse/src/decay";
import { AnimatedValue, decay, spring, timing } from "pulse/src/value";
import {
	nmTeardown,
	nmLastPressableTag,
	nmOpacity,
	nmLayerAnimates,
	nmLayerLive,
	nmLayerKeyCount,
	nmLayerValue,
	nmLayerTiming,
	nmLayerRemoves,
	nmLoop,
} from "./nativeBridgeMock.h";

const OPACITY: int32 = 0;
const TRANSFORM: int32 = 1;

function ramp(property: string, to: float64): MotionTrack {
	return {
		slot: "box",
		property,
		kind: linearKeyframe("a", 0, 0).value.kind,
		keyframes: [linearKeyframe("a", 0, 0), linearKeyframe("b", 1000, to)],
	};
}

function tint(): MotionTrack {
	return {
		slot: "box",
		property: "backgroundColor",
		kind: colorValue(0, 0, 0, 1).kind,
		keyframes: [
			{ ...linearKeyframe("a", 0, 0), value: colorValue(0, 0, 0, 1) },
			{ ...linearKeyframe("b", 1000, 0), value: colorValue(1, 0, 0, 1) },
		],
	};
}

function entrance(): MotionDocument {
	return {
		version: 1,
		root: "main",
		clips: [{
			id: "main",
			duration: 1000,
			tracks: [ramp("opacity", 1), ramp("translateX", 100), tint()],
			placements: [],
			labels: [],
		}],
	};
}

class Showcase {
	signals: MotionSignals = new MotionSignals();
	opacity: Accessor<float64>;
	color: Accessor<string>;
	player: MotionPlayer | null = null;
	tag: int32 = 0;

	constructor() {
		this.opacity = this.signals.number("box", "opacity", 0);
		this.signals.number("box", "translateX", 0);
		this.color = this.signals.color("box", "backgroundColor", colorValue(0, 0, 0, 1));
		runApp((): NeonNode => {
			const ref = this.signals.ref("box");
			this.player = useMotion(entrance(), this.signals.bindings);
			return <Pressable onPress={() => {}} ref={ref}
				style={[{ width: 100, height: 40 }, this.signals.style("box")]} />;
		});
		this.tag = nmLastPressableTag();
	}
}

function close(): void {
	nmTeardown();
	installLayerEngine(null);
	setFrameDriver(null);
}

test "useMotion on a slot named by signals.ref hands opacity and transform to the layer, keeping the rest on signals" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const before = nmLayerAnimates();
	const app = new Showcase();
	frames.step(1);
	assert nmLayerAnimates() === before + 2, "animations " + (nmLayerAnimates() - before).toString();
	assert nmLayerLive(app.tag, OPACITY) === 1 && nmLayerLive(app.tag, TRANSFORM) === 1;
	const colour = app.color();
	frames.step(20);
	assert app.opacity() === 0, "a handed track leaves its signal alone: " + app.opacity().toString();
	assert nmOpacity(app.tag) === 1, "the style no longer writes opacity over the model: " + nmOpacity(app.tag).toString();
	assert app.color() !== colour, "the colour the layer cannot carry still plays on its signal";
	frames.runAll();
	assert nmLayerLive(app.tag, OPACITY) === 0 && nmOpacity(app.tag) === 1;
	close();
}

test "with no layer engine the same program writes its signals and styles each frame" {
	const frames = useManualFrames();
	const before = nmLayerAnimates();
	const app = new Showcase();
	frames.step(1);
	frames.step(30);
	assert nmLayerAnimates() === before, "nothing handed over";
	assert app.opacity() > 0.3 && app.opacity() < 0.7, "signal " + app.opacity().toString();
	assert Math.abs(nmOpacity(app.tag) - app.opacity()) < 1e-6, "the style carries the signal";
	frames.runAll();
	assert app.opacity() === 1;
	close();
}

class Like {
	signals: MotionSignals = new MotionSignals();
	value: AnimatedValue | null = null;
	read: Accessor<float64> | null = null;
	mirror: Accessor<float64>;
	tag: int32 = 0;

	constructor() {
		this.mirror = this.signals.number("like", "scale", 1);
		runApp((): NeonNode => {
			const ref = this.signals.ref("like");
			const [read, value] = useAnimatedValue(
				1,
				new MotionPolicy(),
				this.signals.target("like", "scale"),
			);
			this.read = read;
			this.value = value;
			return <Pressable onPress={() => {}} ref={ref}
				style={[{ width: 40, height: 40 }, this.signals.style("like")]} />;
		});
		this.tag = nmLastPressableTag();
	}

	get animated(): AnimatedValue { return this.value as AnimatedValue; }

	get node(): HostNode { return this.signals.elements.node("like") as HostNode; }

	model(): float64 {
		return (layerEngine() as LayerEngine).read(this.node, LayerComponent.ScaleX);
	}
}

test "useAnimatedValue on a named slot hands a spring and a timing to the layer and keeps decay on the evaluator" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const like = new Like();
	const before = nmLayerAnimates();
	like.animated.animate(spring(1.5));
	assert nmLayerAnimates() === before + 1 && nmLayerLive(like.tag, TRANSFORM) === 1;
	const keys = nmLayerKeyCount(like.tag, TRANSFORM);
	assert Math.abs(nmLayerValue(like.tag, TRANSFORM, 0) - 1) < 1e-9, "starts at the value";
	assert Math.abs(nmLayerValue(like.tag, TRANSFORM, (keys - 1) * 5) - 1.5) < 1e-3, "ends on the target";
	assert Math.abs(nmLayerValue(like.tag, TRANSFORM, (keys - 1) * 5 + 1) - 1.5) < 1e-3, "scale moves both axes";
	assert nmLayerTiming(like.tag, TRANSFORM, 0) > 0, "the sampled spring has a duration";
	assert like.model() === 1.5, "the model holds the target";
	frames.step(5);
	assert like.animated.get() > 1 && (like.read as Accessor<float64>)() === like.animated.get(),
		"the value and its signal still advance on the app thread";
	like.animated.animate(timing(1, { duration: 200 }));
	assert nmLayerAnimates() === before + 2, "the retarget hands over again";
	assert nmLayerKeyCount(like.tag, TRANSFORM) === 20, "keys " + nmLayerKeyCount(like.tag, TRANSFORM).toString();
	assert nmLayerTiming(like.tag, TRANSFORM, 0) === 200;
	frames.runAll();
	assert nmLayerLive(like.tag, TRANSFORM) === 0 && like.model() === 1, "the end leaves the model on the target";
	like.animated.animate(decay(decayConfig(), 2));
	frames.step(3);
	assert nmLayerAnimates() === before + 2, "decay is not handed over";
	assert like.model() > 1, "decay writes the model each frame: " + like.model().toString();
	close();
}

class ForeignNode {
	name: string = "a node another host made";
}

test "a node no native host made keeps its track on signals while a layer engine is installed" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const app = new Showcase();
	const foreign: HostNode = new ForeignNode();
	assert nativeOwns(app.signals.elements.node("box") as HostNode), "a native view is owned";
	assert !nativeOwns(foreign), "a foreign node is not owned";
	const signals = new MotionSignals();
	signals.number("box", "opacity", 0);
	const before = nmLayerAnimates();
	const clock = new ManualClock();
	nativeMotionPlayer(
		{
			version: 1,
			root: "main",
			clips: [{ id: "main", duration: 1000, tracks: [ramp("opacity", 1)], placements: [], labels: [] }],
		},
		motionElements([{ slot: "box", node: foreign }]),
		signals.bindings,
		motionOptions(clock.clock),
	);
	clock.advance(16);
	clock.advance(484);
	const written = (signals.bindings[0].read as () => MotionValue)().number;
	assert nmLayerAnimates() === before, "nothing handed to a layer";
	assert Math.abs(written - 0.5) < 1e-9, "the binding carries the track: " + written.toString();
	frames.runAll();
	close();
}

class Toggled {
	signals: MotionSignals = new MotionSignals();
	present: Accessor<boolean>;
	setPresent: (present: boolean) => void;
	value: AnimatedValue | null = null;

	constructor(player: boolean) {
		const [present, setPresent] = createSignal(true);
		this.present = present;
		this.setPresent = (next: boolean): void => { setPresent(next); };
		this.signals.number("box", "opacity", 0);
		this.signals.number("box", "translateX", 0);
		this.signals.number("box", "scale", 1);
		this.signals.color("box", "backgroundColor", colorValue(0, 0, 0, 1));
		runApp((): NeonNode => {
			const ref = this.signals.ref("box");
			if (player) {
				useMotion(entrance(), this.signals.bindings);
			} else {
				this.value = useAnimatedValue(1, new MotionPolicy(), this.signals.target("box", "scale"))[1];
			}
			return <View style={{ width: 200, height: 200 }}>
				<Show when={this.present()}>
					<Pressable onPress={() => {}} ref={ref}
						style={[{ width: 40, height: 40 }, this.signals.style("box")]} />
				</Show>
			</View>;
		});
	}

	toggle(present: boolean): void {
		this.setPresent(present);
		nmLoop();
	}

	scale(): float64 {
		const node = this.signals.elements.node("box") as HostNode;
		return (layerEngine() as LayerEngine).read(node, LayerComponent.ScaleX);
	}
}

test "an animated value on a slot inside a Show drives the remounted view and leaves the removed one alone" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const app = new Toggled(false);
	const first = nmLastPressableTag();
	const value = app.value as AnimatedValue;
	value.animate(timing(2, { duration: 1000, easing: Easing.linear }));
	assert nmLayerLive(first, TRANSFORM) === 1, "handed to the first view";
	frames.step(10);
	app.toggle(false);
	assert app.signals.elements.node("box") === null, "the slot names no view while unmounted";
	const removes = nmLayerRemoves();
	frames.step(10);
	app.toggle(true);
	const second = nmLastPressableTag();
	assert second !== first, "a new view mounted";
	frames.step(1);
	const mid = app.scale();
	assert mid > 1.2 && mid < 2, "the remounted view shows the running value: " + mid.toString();
	frames.runAll();
	assert app.scale() === 2, "the remounted view ends on the target: " + app.scale().toString();
	assert nmLayerRemoves() === removes, "the removed view gets no layer call: " +
		(nmLayerRemoves() - removes).toString();
	close();
}

test "a player on a slot inside a Show hands its remaining tracks to the remounted view" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const app = new Toggled(true);
	const first = nmLastPressableTag();
	frames.step(1);
	assert nmLayerLive(first, OPACITY) === 1, "handed to the first view";
	frames.step(10);
	app.toggle(false);
	frames.step(5);
	app.toggle(true);
	const second = nmLastPressableTag();
	assert second !== first, "a new view mounted";
	frames.step(1);
	assert nmLayerLive(second, OPACITY) === 1 && nmLayerLive(second, TRANSFORM) === 1,
		"the remounted view carries the tracks";
	frames.runAll();
	assert nmLayerLive(second, OPACITY) === 0 && nmOpacity(second) === 1,
		"the end leaves the remounted view on the last frame: " + nmOpacity(second).toString();
	close();
}

class Contested {
	signals: MotionSignals = new MotionSignals();
	setDim: (dim: float64) => void;
	tag: int32 = 0;

	constructor(animatedLast: boolean) {
		const [dim, setDim] = createSignal(0.5);
		this.setDim = (next: float64): void => { setDim(next); };
		this.signals.number("box", "opacity", 0);
		runApp((): NeonNode => {
			const ref = this.signals.ref("box");
			useMotion({
				version: 1,
				root: "main",
				clips: [{ id: "main", duration: 1000, tracks: [ramp("opacity", 1)], placements: [], labels: [] }],
			}, this.signals.bindings);
			if (animatedLast) {
				return <Pressable onPress={() => {}} ref={ref}
					style={[{ width: 40, height: 40, opacity: dim() }, this.signals.style("box")]} />;
			}
			return <Pressable onPress={() => {}} ref={ref}
				style={[{ width: 40, height: 40 }, this.signals.style("box"), { opacity: dim() }]} />;
		});
		this.tag = nmLastPressableTag();
	}
}

test "an animated opacity after a style entry that sets opacity wins over that entry, as RN's flattened style" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const app = new Contested(true);
	frames.step(1);
	assert nmLayerLive(app.tag, OPACITY) === 1, "handed to the layer";
	app.setDim(0.3);
	nmLoop();
	assert nmOpacity(app.tag) === 1, "the earlier entry does not write over the animated model: " +
		nmOpacity(app.tag).toString();
	frames.runAll();
	assert nmOpacity(app.tag) === 1, "ends on the animation: " + nmOpacity(app.tag).toString();
	close();
}

test "a style entry after an animated opacity wins over the animation, as RN's flattened style" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const app = new Contested(false);
	frames.step(1);
	frames.step(20);
	assert Math.abs(nmOpacity(app.tag) - 0.5) < 1e-6, "the later entry shows: " + nmOpacity(app.tag).toString();
	app.setDim(0.4);
	nmLoop();
	frames.runAll();
	assert Math.abs(nmOpacity(app.tag) - 0.4) < 1e-6, "ends on the later entry: " + nmOpacity(app.tag).toString();
	close();
}

class Grown {
	signals: MotionSignals = new MotionSignals();
	value: AnimatedValue | null = null;
	setShown: (shown: boolean) => void;

	constructor(fadeTo: float64) {
		const [shown, setShown] = createSignal(false);
		this.setShown = (next: boolean): void => { setShown(next); };
		this.signals.number("box", "translateX", 0);
		this.signals.number("box", "opacity", 0);
		runApp((): NeonNode => {
			const ref = this.signals.ref("box");
			this.value = useAnimatedValue(0, new MotionPolicy(), this.signals.target("box", "translateX"))[1];
			if (fadeTo > 0) {
				useMotion({
					version: 1,
					root: "main",
					clips: [{ id: "main", duration: 1000, tracks: [ramp("opacity", fadeTo)], placements: [], labels: [] }],
				}, this.signals.bindings);
			}
			return <View style={{ width: 200, height: 200 }}>
				<Show when={shown()}>
					<Pressable onPress={() => {}} ref={ref}
						style={[{ width: 40, height: 40 }, this.signals.style("box")]} />
				</Show>
			</View>;
		});
	}

	get node(): HostNode { return this.signals.elements.node("box") as HostNode; }

	model(component: LayerComponent): float64 {
		return (layerEngine() as LayerEngine).read(this.node, component);
	}
}

test "a handover during a create tween takes the view's own scale as its base, not the tween's" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const app = new Grown(0);
	LayoutAnimation.configureNext(LayoutAnimation.create(160, "linear", "scaleXY"));
	app.setShown(true);
	nmLoop();
	frames.step(5);
	const tag = nmLastPressableTag();
	(app.value as AnimatedValue).animate(timing(100, { duration: 200, easing: Easing.linear }));
	assert nmLayerLive(tag, TRANSFORM) === 1, "handed to the layer";
	assert nmLayerValue(tag, TRANSFORM, 0) === 1, "the first key keeps scale 1: " + nmLayerValue(tag, TRANSFORM, 0).toString();
	frames.runAll();
	assert app.model(LayerComponent.ScaleX) === 1 && app.model(LayerComponent.TranslateX) === 100,
		"ends at scale 1, x 100: " + app.model(LayerComponent.ScaleX).toString();
	close();
}

test "a create tween leaves a property the layer animates alone" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const app = new Grown(0.4);
	LayoutAnimation.configureNext(LayoutAnimation.create(160, "linear", "opacity"));
	app.setShown(true);
	nmLoop();
	frames.step(1);
	const tag = nmLastPressableTag();
	assert nmLayerLive(tag, OPACITY) === 1, "opacity handed to the layer";
	frames.step(20);
	assert Math.abs(nmOpacity(tag) - 0.4) < 1e-6, "the view model holds the animation's end: " + nmOpacity(tag).toString();
	frames.runAll();
	assert Math.abs(nmOpacity(tag) - 0.4) < 1e-6, "ends on the animation: " + nmOpacity(tag).toString();
	close();
}

class Box {
	node: HostNode | null = null;
	tag: int32 = 0;

	constructor() {
		runApp((): NeonNode => <Pressable onPress={() => {}}
			ref={(h: ViewHandle): void => { this.node = h.node; }}
			style={{ width: 40, height: 40 }} />);
		this.tag = nmLastPressableTag();
	}

	value(property: string, initial: float64): AnimatedValue {
		const elements = motionElements([{ slot: "box", node: this.node as HostNode }]);
		return nativeElementValue(initial, new MotionPolicy(), elements, "box", property);
	}
}

test "a handed value nobody subscribes to sleeps through its flight, reads its exact value and still ends" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const box = new Box();
	const value = box.value("opacity", 0);
	let ended = "";
	value.animate(timing(1, { duration: 200, easing: Easing.linear }), (finished: boolean): void => {
		ended = finished ? "finished" : "interrupted";
	});
	assert nmLayerLive(box.tag, OPACITY) === 1, "handed to the layer";
	frames.step(1);
	const fired = frames.frames;
	const mark1 = markSteps(frames);
	frames.step(5);
	const bad1 = heldOnly(mark1, frames, 5);
	assert bad1 === "", "frames in flight, one per step for the held engine: " + bad1;
	assert Math.abs(value.get() - 0.48) < 1e-9, "the exact value at 96 ms: " + value.get().toString();
	assert value.isAnimating() && ended === "";
	frames.runAll();
	assert ended === "finished" && value.get() === 1 && !value.isAnimating(), ended;
	assert nmLayerLive(box.tag, OPACITY) === 0 && nmOpacity(box.tag) === 1;
	close();
}

test "a handed value with a subscriber keeps a frame per tick, and sleeps again once it leaves" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const box = new Box();
	const value = box.value("opacity", 0);
	const seen: float64[] = [];
	const leave = value.subscribe((next: float64): void => { seen.push(next); });
	value.animate(timing(1, { duration: 400, easing: Easing.linear }));
	const fired = frames.frames;
	frames.step(4);
	assert frames.frames === fired + 4 && seen.length >= 4, "a subscriber hears each frame: " + seen.length.toString();
	leave();
	frames.step(1);
	const after = frames.frames;
	const mark2 = markSteps(frames);
	frames.step(6);
	const bad2 = heldOnly(mark2, frames, 6);
	assert bad2 === "", "frames after the last subscriber left, one per step for the held engine: " + bad2;
	frames.runAll();
	assert value.get() === 1;
	close();
}

test "an element-bound useAnimatedValue sleeps while nobody reads it, and a tracked read of its accessor or its signals mirror keeps a frame per tick" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const like = new Like();
	like.animated.animate(timing(2, { duration: 600, easing: Easing.linear }));
	assert nmLayerLive(like.tag, TRANSFORM) === 1, "handed to the layer";
	frames.step(1);
	const asleep = frames.frames;
	const mark3 = markSteps(frames);
	frames.step(5);
	const bad3 = heldOnly(mark3, frames, 5);
	assert bad3 === "", "frames while nobody reads, one per step for the held engine: " + bad3;
	for (const name of ["mirror", "accessor"]) {
		const source = name === "mirror" ? like.mirror : like.read as Accessor<float64>;
		const seen: float64[] = [];
		let stop: (() => void) | null = null;
		createRoot((dispose: () => void): void => {
			stop = dispose;
			createEffect<float64>(
				(p: float64 | null): float64 => source(),
				(v: float64, p: float64 | null): Cleanup | null => { seen.push(v); return null; },
			);
		});
		flush();
		assert seen.length === 1 && seen[0] === like.animated.get(),
			name + ": the first tracked read is exact, not the last mark";
		const awake = frames.frames;
		frames.step(3);
		assert frames.frames === awake + 3, name + ": frames while read: " + (frames.frames - awake).toString();
		assert seen.length === 4, name + ": the reader heard " + seen.length.toString() + " values";
		(stop as () => void)();
		flush();
		frames.step(1);
		const after = frames.frames;
		const mark5 = markSteps(frames);
		frames.step(4);
		const bad5 = heldOnly(mark5, frames, 4);
		assert bad5 === "", name + ": frames after the reader left, one per step for the held engine: " + bad5;
	}
	frames.runAll();
	assert like.mirror() === 2 && (like.read as Accessor<float64>)() === 2, "both end on the target";
	close();
}

class Fade {
	signals: MotionSignals = new MotionSignals();
	opacity: Accessor<float64>;
	player: MotionPlayer | null = null;
	tag: int32 = 0;

	constructor() {
		this.opacity = this.signals.number("box", "opacity", 0);
		runApp((): NeonNode => {
			const ref = this.signals.ref("box");
			this.player = useMotion({
				version: 1,
				root: "main",
				clips: [{ id: "main", duration: 1000, tracks: [ramp("opacity", 1)], placements: [], labels: [] }],
			}, this.signals.bindings);
			return <Pressable onPress={() => {}} ref={ref}
				style={[{ width: 100, height: 40 }, this.signals.style("box")]} />;
		});
		this.tag = nmLastPressableTag();
	}
}

test "a handed player's signals mirror read in an effect hears each frame, and the player sleeps again once the reader leaves" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const fade = new Fade();
	const player = fade.player as MotionPlayer;
	frames.step(1);
	assert nmLayerLive(fade.tag, OPACITY) === 1, "handed to the layer";
	const asleep = frames.frames;
	const mark6 = markSteps(frames);
	const rawAsleep = player.rawTime;
	frames.step(5);
	const bad6 = heldOnly(mark6, frames, 5);
	assert bad6 === "" && player.rawTime === rawAsleep, "frames while nobody reads, one per step for the held engine: " + bad6;
	const seen: float64[] = [];
	let stop: (() => void) | null = null;
	createRoot((dispose: () => void): void => {
		stop = dispose;
		createEffect<float64>(
			(p: float64 | null): float64 => fade.opacity(),
			(v: float64, p: float64 | null): Cleanup | null => { seen.push(v); return null; },
		);
	});
	flush();
	assert seen.length === 1 && Math.abs(seen[0] - player.time / 1000) < 1e-9,
		"the first tracked read is the player's value now: " + seen[0].toString() + " at " + player.time.toString();
	const awake = frames.frames;
	frames.step(3);
	assert frames.frames === awake + 3, "frames while read: " + (frames.frames - awake).toString();
	assert seen.length === 4 && seen[3] > seen[0], "the reader heard " + seen.length.toString() + " values";
	(stop as () => void)();
	flush();
	frames.step(1);
	const after = frames.frames;
	const mark8 = markSteps(frames);
	const rawAfter = player.rawTime;
	frames.step(4);
	const bad8 = heldOnly(mark8, frames, 4);
	assert bad8 === "" && player.rawTime === rawAfter && seen.length === 4, "frames after the reader left, one per step for the held engine: " + bad8;
	frames.runAll();
	assert fade.opacity() === 1, "the signal ends on the end: " + fade.opacity().toString();
	close();
}

function elementRoute(value: AnimatedValue): MotionRoute {
	return (value as NativeElementValue).route().route;
}

test "a value under a controlled clock with an engine that cannot hold runs on the evaluator and paints the stepped value" {
	const frames = useManualFrames();
	installLayerEngine(nativeLayerEngine());
	const box = new Box();
	const value = box.value("opacity", 0);
	const before = nmLayerAnimates();
	value.animate(timing(1, { duration: 200, easing: Easing.linear }));
	frames.step(6);
	assert nmLayerAnimates() === before, "nothing handed over";
	const route = (value as NativeElementValue).route();
	assert route.route === MotionRoute.Evaluator && route.reason === "motion: the layer engine cannot follow a controlled clock",
		route.reason;
	assert Math.abs(value.get() - 0.48) < 1e-9, "the evaluator value at 96 ms: " + value.get().toString();
	assert Math.abs(nmOpacity(box.tag) - 0.48) < 1e-6, "painted " + nmOpacity(box.tag).toString();
	frames.runAll();
	assert value.get() === 1 && nmOpacity(box.tag) === 1;
	close();
}

test "a value under a controlled clock with an engine that holds is shown at the stepped time, opacity and scale" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const box = new Box();
	const fade = box.value("opacity", 0);
	const grow = box.value("scale", 1);
	const before = nmLayerAnimates();
	fade.animate(timing(1, { duration: 200, easing: Easing.linear }));
	grow.animate(timing(2, { duration: 400, easing: Easing.linear }));
	assert nmLayerAnimates() === before + 2, "both handed over";
	const view = nativeViewOf(box.node as HostNode);
	for (let i: int32 = 0; i < 5; i += 1) {
		frames.step(1);
		const opacity = presentedComponent(view, LayerComponent.Opacity);
		const scale = presentedComponent(view, LayerComponent.ScaleX);
		assert Math.abs(opacity - fade.get()) < 1e-6, "opacity " + opacity.toString() + " vs " + fade.get().toString();
		assert Math.abs(scale - grow.get()) < 1e-6, "scale " + scale.toString() + " vs " + grow.get().toString();
	}
	assert Math.abs(presentedComponent(view, LayerComponent.Opacity) - 0.4) < 1e-6, "80 ms of 200";
	assert elementRoute(fade) === MotionRoute.EngineFollowing && elementRoute(grow) === MotionRoute.EngineFollowing;
	assert (fade as NativeElementValue).route().reason === "";
	frames.runAll();
	assert fade.get() === 1 && grow.get() === 2 && nmLayerLive(box.tag, OPACITY) === 0;
	close();
}

test "a value handed under the wall clock reports the engine following" {
	setFrameDriver(null);
	installLayerEngine(nativeLayerEngine());
	const box = new Box();
	const value = box.value("opacity", 0);
	value.animate(timing(1, { duration: 200, easing: Easing.linear }));
	assert nmLayerLive(box.tag, OPACITY) === 1 && elementRoute(value) === MotionRoute.EngineFollowing;
	value.cancel();
	close();
}

test "a clock taken over while a value is handed drops the handover and the value follows the stepped clock" {
	const wall = new ManualFrames();
	setFrameDriver(wallLikeDriver(wall));
	installLayerEngine(nativeLayerEngine());
	const box = new Box();
	const value = box.value("opacity", 0);
	value.animate(timing(1, { duration: 1000, easing: Easing.linear }));
	wall.step(2);
	assert nmLayerLive(box.tag, OPACITY) === 1 && elementRoute(value) === MotionRoute.EngineFollowing, "handed under the wall";
	const taken = controlledAt(wall.time);
	taken.step(10);
	assert elementRoute(value) === MotionRoute.Evaluator, "re-planned";
	assert nmLayerLive(box.tag, OPACITY) === 0, "the compositor animation is removed";
	assert Math.abs(value.get() - taken.time / 1000) < 1e-6, "value " + value.get().toString();
	taken.step(5);
	assert Math.abs(nmOpacity(box.tag) - taken.time / 1000) < 1e-6, "painted " + nmOpacity(box.tag).toString();
	close();
}

function presentedOpacity(box: Box): float64 {
	return presentedComponent(nativeViewOf(box.node as HostNode), LayerComponent.Opacity);
}

test "a clock taken over while a handed value sleeps re-plans at the swap and the engine shows the stepped time with no read in between" {
	const wall = new ManualFrames();
	setFrameDriver(wallLikeDriver(wall));
	installLayerEngine(mockLayerEngine());
	const box = new Box();
	const value = box.value("opacity", 0);
	value.animate(timing(1, { duration: 1000, easing: Easing.linear }));
	wall.step(2);
	assert nmLayerLive(box.tag, OPACITY) === 1, "handed under the wall";
	const taken = controlledAt(wall.time);
	taken.step(5);
	assert Math.abs(presentedOpacity(box) - taken.time / 1000) < 1e-6, "engine " + presentedOpacity(box).toString() + " at " + taken.time.toString();
	assert nmLayerLive(box.tag, OPACITY) === 1 && elementRoute(value) === MotionRoute.EngineFollowing, "handed under the controlled clock";
	assert Math.abs(value.get() - taken.time / 1000) < 1e-6, "evaluator " + value.get().toString();
	close();
}

test "a controlled clock swapped for another controlled clock re-plans a sleeping handed value onto the new one" {
	const frames0 = controlledAt(0);
	installLayerEngine(mockLayerEngine());
	const box = new Box();
	const value = box.value("opacity", 0);
	value.animate(timing(1, { duration: 1000, easing: Easing.linear }));
	const first = frames0;
	first.step(2);
	const second = controlledAt(500);
	second.step(3);
	assert Math.abs(presentedOpacity(box) - 0.548) < 1e-6, "engine " + presentedOpacity(box).toString();
	assert Math.abs(value.get() - 0.548) < 1e-6, "evaluator " + value.get().toString();
	close();
}

test "a controlled clock that starts earlier than the value's time holds the value at its last time until the clock passes it" {
	const wall = new ManualFrames();
	wall.time = 5000;
	setFrameDriver(wallLikeDriver(wall));
	installLayerEngine(nativeLayerEngine());
	const box = new Box();
	const value = box.value("opacity", 0);
	value.animate(timing(1, { duration: 1000, easing: Easing.linear }));
	wall.step(1);
	const last = value.get();
	assert last > 0, "moved under the wall " + last.toString();
	const taken = controlledAt(0);
	taken.step(3);
	assert Math.abs(value.get() - last) < 1e-6, "held " + value.get().toString();
	assert Math.abs(nmOpacity(box.tag) - last) < 1e-6, "painted " + nmOpacity(box.tag).toString();
	taken.time = wall.time + 100;
	taken.step(1);
	assert Math.abs(value.get() - (taken.time - 5000) / 1000) < 1e-6, "resumed " + value.get().toString();
	close();
}

test "a running value on the evaluator under a controlled clock with no hold is handed to the compositor when the wall takes over" {
	const frames = useManualFrames();
	installLayerEngine(nativeLayerEngine());
	const box = new Box();
	const value = box.value("opacity", 0);
	value.animate(timing(1, { duration: 1000, easing: Easing.linear }));
	frames.step(3);
	assert nmLayerLive(box.tag, OPACITY) === 0 && elementRoute(value) === MotionRoute.Evaluator, "evaluator under the controlled clock";
	const wall = new ManualFrames();
	wall.time = frames.time;
	setFrameDriver(wallLikeDriver(wall));
	assert nmLayerLive(box.tag, OPACITY) === 1, "re-handed on the swap";
	assert elementRoute(value) === MotionRoute.EngineFollowing && (value as NativeElementValue).route().reason === "";
	assert Math.abs(value.get() - 0.048) < 1e-6, "value " + value.get().toString();
	close();
}

function routesWith(route: MotionRoute): int32 {
	let count: int32 = 0;
	for (const track of motionSettle().tracks) {
		if (track.route === route) { count += 1; }
	}
	return count;
}

test "a handed player under a controlled clock with a hold settles at its end and reports each track's route" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const app = new Showcase();
	frames.step(1);
	const running = motionSettle();
	assert Math.abs(running.settleAt - 1000) < 1e-6 && running.endless === 0, running.settleAt.toString();
	assert running.tracks.length === 3, "tracks " + running.tracks.length.toString();
	assert routesWith(MotionRoute.EngineFollowing) === 2 && routesWith(MotionRoute.Evaluator) === 1, "opacity and transform handed, colour on signals";
	frames.runAll();
	assert motionSettle().settleAt === frames.time && motionSettle().endless === 0, "the player left the observation";
	close();
	assert motionSettle().tracks.length === 0, "teardown removes the tracks";
}

test "a handed value under a controlled clock with a hold settles at its timing end and a spring's settle time" {
	const frames = useManualFrames();
	installLayerEngine(mockLayerEngine());
	const like = new Like();
	like.animated.animate(timing(2, { duration: 200 }));
	const timed = motionSettle();
	assert timed.settleAt === 200 && timed.tracks.length === 1, timed.settleAt.toString();
	assert timed.tracks[0].route === MotionRoute.EngineFollowing && timed.tracks[0].reason === "" &&
		timed.tracks[0].slot === "like" && timed.tracks[0].property === "scale";
	frames.step(3);
	like.animated.animate(spring(1.5));
	const sprung = motionSettle();
	assert sprung.settleAt > frames.time && sprung.endless === 0, sprung.settleAt.toString();
	frames.runAll();
	assert motionSettle().settleAt === frames.time, "the settled spring left the observation";
	close();
}

test "a value under an engine with no hold reports the evaluator and still counts its end" {
	const frames = useManualFrames();
	installLayerEngine(nativeLayerEngine());
	const like = new Like();
	like.animated.animate(timing(2, { duration: 200 }));
	const running = motionSettle();
	assert running.settleAt === 200, running.settleAt.toString();
	assert running.tracks.length === 1 && running.tracks[0].route === MotionRoute.Evaluator &&
		running.tracks[0].reason === "motion: the layer engine cannot follow a controlled clock", running.tracks[0].reason;
	close();
}
