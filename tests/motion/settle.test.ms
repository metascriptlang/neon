import { createRoot } from "../../src/core/owner";
import { setFrameDriver, useManualFrames } from "../../src/animation/frame";
import { MotionDocument, ValueKind, linearKeyframe } from "pulse/src/document";
import { motionOptions } from "pulse/src/player";
import { MotionPolicy } from "pulse/src/policy";
import { spring, timing } from "pulse/src/value";
import { MotionSignals, neonClock, useAnimatedValue, useMotion } from "../../src/motion/neon";
import { MotionRoute } from "../../src/motion/route";
import { motionSettle } from "../../src/motion/settle";
import { createAnimatedValue } from "../../src/motion/neonValues";
import { runLayoutTween, layoutPlan, LayoutAnimationPresets, LayoutPhase } from "../../src/motion/layoutAnimation";

function fade(durationMs: float64, slot: string = "box"): MotionDocument {
	return {
		version: 1,
		root: "main",
		clips: [
			{
				id: "main",
				duration: durationMs,
				tracks: [
					{
						slot,
						property: "opacity",
						kind: ValueKind.Number,
						keyframes: [linearKeyframe("o0", 0, 0), linearKeyframe("o1", durationMs, 1)],
					},
				],
				placements: [],
				labels: [],
			},
		],
	};
}

test "nothing running settles now with no endless motion and no tracks" {
	const frames = useManualFrames();
	frames.advance(40);
	const idle = motionSettle();
	assert idle.settleAt === 40 && idle.endless === 0 && idle.tracks.length === 0, idle.settleAt.toString();
	setFrameDriver(null);
}

test "a timing player settles at its end and leaves the observation when the clock reaches it" {
	const frames = useManualFrames();
	frames.advance(100);
	const signals = new MotionSignals();
	signals.number("box", "opacity", 0);
	createRoot((dispose: () => void): void => {
		useMotion(fade(300), signals.bindings);
		const running = motionSettle();
		assert running.settleAt === 400 && running.endless === 0, running.settleAt.toString();
		assert running.tracks.length === 1 && running.tracks[0].route === MotionRoute.Evaluator &&
			running.tracks[0].reason === "" && running.tracks[0].property === "opacity";
		assert motionSettle().settleAt === 400, "observing moves nothing";
		frames.advance(150);
		assert motionSettle().settleAt === 400 && frames.time === 250;
		frames.advance(150);
		const done = motionSettle();
		assert done.settleAt === frames.time && done.endless === 0, done.settleAt.toString();
		dispose();
	});
	assert motionSettle().tracks.length === 0, "the owner's cleanup removes the track";
	setFrameDriver(null);
}

test "an endless repeat counts as endless and stays out of the settle time" {
	const frames = useManualFrames();
	const signals = new MotionSignals();
	signals.number("box", "opacity", 0);
	const other = new MotionSignals();
	other.number("other", "opacity", 0);
	createRoot((dispose: () => void): void => {
		let options = motionOptions(neonClock());
		options.repeat = -1;
		useMotion(fade(100), signals.bindings, options);
		useMotion(fade(250, "other"), other.bindings);
		frames.advance(32);
		const now = motionSettle();
		assert now.endless === 1 && now.settleAt === 250, now.endless.toString() + " " + now.settleAt.toString();
		dispose();
	});
	setFrameDriver(null);
}

test "a timing value and a spring value drop out of the observation when they end" {
	const frames = useManualFrames();
	createRoot((dispose: () => void): void => {
		const [read, value] = useAnimatedValue(0, new MotionPolicy());
		value.animate(timing(1, { duration: 200 }));
		const first = motionSettle();
		assert first.settleAt === 200 && first.tracks.length === 0, first.settleAt.toString() + " " + first.tracks.length.toString();
		frames.advance(200);
		frames.advance(16);
		assert motionSettle().settleAt === frames.time, "a finished value drops out";
		value.animate(spring(5));
		const sprung = motionSettle();
		assert sprung.settleAt > frames.time && sprung.endless === 0, sprung.settleAt.toString();
		frames.runAll();
		assert motionSettle().settleAt === frames.time, "a settled spring drops out";
		dispose();
	});
	setFrameDriver(null);
}

test "a createAnimatedValue animation settles at its end, and leaves when its owner goes" {
	const frames = useManualFrames();
	frames.advance(100);
	createRoot((dispose: () => void): void => {
		const [read, value] = createAnimatedValue(0);
		value.animate(timing(1, { duration: 250 }));
		assert motionSettle().settleAt === 350, motionSettle().settleAt.toString();
		assert motionSettle().tracks.length === 0, "a value without a slot names no track";
		dispose();
	});
	setFrameDriver(null);
}

test "a layout tween settles at its delay plus duration, and leaves once it finishes" {
	const frames = useManualFrames();
	frames.advance(100);
	let finished = false;
	const fade = layoutPlan(LayoutAnimationPresets.easeInEaseOut).create as LayoutPhase;
	runLayoutTween(fade, (progress: number): void => {}, (): void => { finished = true; });
	assert motionSettle().settleAt === 400, motionSettle().settleAt.toString();
	frames.advance(300);
	assert finished && motionSettle().settleAt === frames.time, motionSettle().settleAt.toString();
	setFrameDriver(null);
}
