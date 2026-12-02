import { ScrollAxis, ScrollSource, scrollSource } from "pulse/src/scroll";
import { nativeLayerEngine, nativeViewOf, runApp } from "../../src/platform/native/host";
import { Pressable } from "../../src/components/primitives";
import { ElementHandle } from "../../src/render/measure";
import { NeonNode } from "../../src/render/node";
import { MotionElement, motionElements } from "../../src/motion/waapi";
import { NativeMotionPlayer, nativeMotionPlayer } from "../../src/motion/native";
import { MotionRoute, TrackRoute } from "../../src/motion/route";
import { frameClock } from "../../src/motion/waapi";
import { ManualFrames, setFrameDriver, useManualFrames } from "../../src/animation/frame";
import { controlledAt, handedHeld, handedLive, markHands, mockLayerEngine, wallLikeDriver } from "./layerSupport";
import { presentedComponent } from "../../src/platform/native/layerMotion";
import { LayerComponent, installLayerEngine } from "../../src/platform/native/layerEngine";
import { Clock, ManualClock } from "pulse/src/clock";
import { MotionDocument, MotionTrack, MotionValue, linearKeyframe } from "pulse/src/document";
import { MotionBinding, MotionOptions, MotionPlayer, motionOptions } from "pulse/src/player";
import { LayerEngine } from "../../src/platform/native/layerEngine";
import {
	nmTeardown,
	nmLastPressableTag,
	nmOpacity,
	nmTranslateX,
	nmTranslateY,
	nmRotation,
	nmLayerAnimates,
	nmLayerRemoves,
	nmLayerLive,
	nmLayerKeyCount,
	nmLayerKeyTime,
	nmLayerValue,
	nmLayerTiming,
	nmLayerSetNow,
} from "./nativeBridgeMock.h";

const OPACITY: int32 = 0;
const TRANSFORM: int32 = 1;
const OFFSET: int32 = 4;
const SPEED: int32 = 5;

function ramp(property: string, from: float64, to: float64): MotionTrack {
	return {
		slot: "box",
		property,
		kind: linearKeyframe("a", 0, from).value.kind,
		keyframes: [linearKeyframe("a", 0, from), linearKeyframe("b", 1000, to)],
	};
}

function documentOf(tracks: MotionTrack[]): MotionDocument {
	return {
		version: 1,
		root: "main",
		clips: [{ id: "main", duration: 1000, tracks, placements: [], labels: [] }],
	};
}

function near(a: float64, b: float64): boolean { return Math.abs(a - b) < 1e-4; }

class Stage {
	tag: int32;
	handles: ElementHandle[] = [];
	clock: ManualClock = new ManualClock();

	constructor() {
		runApp((): NeonNode => <Pressable onPress={() => {}}
			ref={(h: ElementHandle): void => { this.handles.push(h); }}
			style={{ width: 100, height: 40 }} />);
		if (this.handles.length !== 1) { throw new Error("no ref"); }
		this.tag = nmLastPressableTag();
		installLayerEngine(nativeLayerEngine());
	}

	options(): MotionOptions { return motionOptions(this.clock.clock); }

	play(tracks: MotionTrack[], options: MotionOptions): MotionPlayer {
		const element: MotionElement = { slot: "box", node: this.handles[0].node };
		return nativeMotionPlayer(
			documentOf(tracks),
			motionElements([element]),
			[],
			options,
		);
	}

	shownOpacity(atMs: float64): float64 {
		nmLayerSetNow(atMs);
		return presentedComponent(nativeViewOf(this.handles[0].node), LayerComponent.Opacity);
	}

	close(): void {
		nmLayerSetNow(0);
		installLayerEngine(null);
		nmTeardown();
	}
}

test "opacity and the merged transform go to the compositor once, with the final value in the model" {
	const stage = new Stage();
	const before = nmLayerAnimates();
	stage.play(
		[ramp("opacity", 0, 1), ramp("translateX", 0, 100), ramp("rotate", 0, 90)],
		stage.options(),
	);
	stage.clock.advance(16);
	const tag = stage.tag;
	assert nmLayerAnimates() === before + 2, "one animation per layer property";
	assert nmLayerKeyCount(tag, OPACITY) === 101, "keys " + nmLayerKeyCount(tag, OPACITY).toString();
	assert nmLayerKeyTime(tag, OPACITY, 0) === 0 && nmLayerKeyTime(tag, OPACITY, 100) === 1;
	assert near(nmLayerKeyTime(tag, OPACITY, 50), 0.5);
	assert near(nmLayerValue(tag, OPACITY, 50), 0.5), nmLayerValue(tag, OPACITY, 50).toString();
	assert nmLayerKeyCount(tag, TRANSFORM) === 101;
	assert near(nmLayerValue(tag, TRANSFORM, 50 * 5 + 0), 1), "scaleX keeps the model";
	assert near(nmLayerValue(tag, TRANSFORM, 50 * 5 + 2), 50), "translateX at the half";
	assert near(nmLayerValue(tag, TRANSFORM, 50 * 5 + 3), 0), "translateY keeps the model";
	assert near(nmLayerValue(tag, TRANSFORM, 50 * 5 + 4), 45), "rotation at the half";
	assert nmLayerTiming(tag, OPACITY, 0) === 1000 && nmLayerTiming(tag, OPACITY, 1) === 1;
	assert nmLayerTiming(tag, OPACITY, OFFSET) === 16, "starts at the playhead";
	assert nmOpacity(tag) === 1 && nmTranslateX(tag) === 100 && nmRotation(tag) === 90,
		"the model holds the end";
	stage.clock.advance(16);
	stage.clock.advance(16);
	assert nmLayerAnimates() === before + 2, "frames hand nothing more";
	stage.clock.advance(2000);
	assert nmLayerLive(tag, OPACITY) === 0 && nmOpacity(tag) === 1, "the end removes it";
	stage.close();
}

test "cancel writes what the compositor shows now into the model and removes the animation" {
	const stage = new Stage();
	const player = stage.play([ramp("opacity", 0, 1), ramp("translateX", 0, 100)], stage.options());
	stage.clock.advance(16);
	const removes = nmLayerRemoves();
	stage.clock.time = 600;
	player.cancel();
	assert nmLayerRemoves() === removes + 2;
	assert nmLayerLive(stage.tag, OPACITY) === 0 && nmLayerLive(stage.tag, TRANSFORM) === 0;
	assert near(nmOpacity(stage.tag), 0.6), "opacity " + nmOpacity(stage.tag).toString();
	assert Math.abs(nmTranslateX(stage.tag) - 60) < 0.001, "translateX " + nmTranslateX(stage.tag).toString();
	assert player.cancelled;
	stage.close();
}

test "pause holds the playhead, seek writes the model, play hands over again from the playhead" {
	const stage = new Stage();
	const player = stage.play([ramp("opacity", 0, 1)], stage.options());
	stage.clock.advance(16);
	stage.clock.advance(184);
	player.pause();
	assert nmLayerLive(stage.tag, OPACITY) === 0, "paused runs no animation";
	assert near(nmOpacity(stage.tag), 0.2), "pause " + nmOpacity(stage.tag).toString();
	player.seek(250);
	assert nmLayerLive(stage.tag, OPACITY) === 0 && near(nmOpacity(stage.tag), 0.25);
	const animates = nmLayerAnimates();
	player.play();
	assert nmLayerAnimates() === animates + 1 && nmLayerLive(stage.tag, OPACITY) === 1;
	assert nmLayerTiming(stage.tag, OPACITY, OFFSET) === 250, "resumes at the playhead";
	assert nmOpacity(stage.tag) === 1;
	player.reverse();
	assert nmLayerTiming(stage.tag, OPACITY, SPEED) === 1, "reverse plays forward in time";
	assert nmLayerTiming(stage.tag, OPACITY, OFFSET) === 750, "on mirrored keys";
	assert near(nmLayerValue(stage.tag, OPACITY, 0), 1) && near(nmLayerValue(stage.tag, OPACITY, 100), 0);
	assert nmOpacity(stage.tag) === 0, "the model holds where reverse ends";
	stage.close();
}

test "a newer player on the same layer property evicts the older one at its shown value" {
	const stage = new Stage();
	const older = stage.play([ramp("opacity", 0, 1)], stage.options());
	stage.clock.advance(16);
	stage.clock.advance(284);
	stage.clock.time = 400;
	const newer = stage.play([ramp("opacity", 1, 0)], stage.options());
	stage.clock.advance(16);
	assert older.cancelled, "the replaced player cancels";
	assert nmLayerLive(stage.tag, OPACITY) === 1;
	assert near(nmLayerValue(stage.tag, OPACITY, 0), 1), "the newer keys run";
	assert nmOpacity(stage.tag) === 0, "the newer end is the model";
	assert !newer.cancelled;
	older.dispose();
	assert nmLayerLive(stage.tag, OPACITY) === 1 && nmOpacity(stage.tag) === 0,
		"disposing the evicted player leaves the newer animation alone";
	stage.close();
}

test "a repeat with a repeat delay stays on the evaluator and writes the model each frame" {
	const stage = new Stage();
	const options = { ...stage.options(), repeat: 1, repeatDelay: 100 as float64 };
	const animates = nmLayerAnimates();
	stage.play([ramp("translateY", 0, 100)], options);
	stage.clock.advance(16);
	stage.clock.advance(484);
	assert nmLayerAnimates() === animates, "nothing handed over";
	assert Math.abs(nmTranslateY(stage.tag) - 50) < 0.001, "translateY " + nmTranslateY(stage.tag).toString();
	stage.close();
}

test "element tracks refuse to construct on a host with no layer engine" {
	const stage = new Stage();
	installLayerEngine(null);
	let message = "";
	try {
		stage.play([ramp("opacity", 0, 1)], stage.options());
	} catch (e) {
		message = (e as Error).message;
	}
	assert message.includes("no layer engine"), message;
	stage.close();
}

test "a property the layer cannot carry is refused at construction" {
	const stage = new Stage();
	let message = "";
	try {
		stage.play([ramp("width", 0, 1)], stage.options());
	} catch (e) {
		message = (e as Error).message;
	}
	assert message.includes("no native layer binding for track box.width"), message;
	stage.close();
}

test "a player on a scroll source writes the layer model from the scroll offset and hands the layer nothing" {
	const stage = new Stage();
	let offset: float64 = 0;
	const scroller: ScrollSource = {
		offset: (axis: ScrollAxis): float64 => offset,
		max: (axis: ScrollAxis): float64 => 100,
		viewport: (axis: ScrollAxis): float64 => 50,
	};
	const before = nmLayerAnimates();
	stage.play([ramp("opacity", 0, 1)], { ...stage.options(), source: scrollSource(scroller) });
	offset = 25;
	stage.clock.advance(16);
	assert near(nmOpacity(stage.tag), 0.25), "opacity " + nmOpacity(stage.tag).toString();
	offset = 80;
	stage.clock.advance(16);
	assert near(nmOpacity(stage.tag), 0.8), "opacity " + nmOpacity(stage.tag).toString();
	assert nmLayerAnimates() === before, "no layer animation";
	stage.close();
}

function handedAtHalf(options: MotionOptions, stage: Stage): float64 {
	const player = stage.play([ramp("opacity", 0, 1)], options);
	player.pause();
	player.seek(500);
	stage.clock.time = 2000;
	nmLayerSetNow(2000);
	player.play();
	return nmLayerTiming(stage.tag, OPACITY, OFFSET);
}

test "a handover mid-clip ends with the clip and never replays its start" {
	const stage = new Stage();
	assert handedAtHalf(stage.options(), stage) === 500, "handed at the half";
	assert near(stage.shownOpacity(2300), 0.8), "shown " + stage.shownOpacity(2300).toString();
	assert stage.shownOpacity(2700) === 1, "after the clip the model shows, not " + stage.shownOpacity(2700).toString();
	stage.close();
}

test "a yoyo handed over mid-clip ends where its last leg ends" {
	const stage = new Stage();
	assert handedAtHalf({ ...stage.options(), repeat: 1, yoyo: true }, stage) === 500, "handed at the half";
	assert near(stage.shownOpacity(3200), 0.3), "on the way back " + stage.shownOpacity(3200).toString();
	assert stage.shownOpacity(3700) === 0, "after the last leg the model shows, not " + stage.shownOpacity(3700).toString();
	stage.close();
}

class LateClock {
	manual: ManualClock = new ManualClock();
	lag: float64 = 0;
	clock: Clock;

	constructor() {
		this.clock = {
			now: (): float64 => this.manual.time + this.lag,
			request: (callback: (time: float64) => void): int32 => this.manual.request(callback),
			cancel: (id: int32): void => this.manual.cancel(id),
		};
	}
}

function lateHandover(lag: float64): float64[] {
	const stage = new Stage();
	const late = new LateClock();
	const player = stage.play([ramp("opacity", 0, 1)], motionOptions(late.clock));
	late.lag = lag;
	nmLayerSetNow(16 + lag);
	late.manual.advance(16);
	const shown = stage.shownOpacity(16 + lag);
	player.cancel();
	const mirrored = nmOpacity(stage.tag);
	stage.close();
	return [shown, mirrored];
}

test "the layer and its mirror start from the frame stamp, or from now when the record is over 40 ms late" {
	for (const [lag, expected] of [[30, 0.046], [40, 0.056], [60, 0.016]] as [float64, float64][]) {
		const [shown, mirrored] = lateHandover(lag);
		assert near(shown, expected), "lag " + lag.toString() + " shows " + shown.toString();
		assert near(mirrored, expected), "lag " + lag.toString() + " mirrors " + mirrored.toString();
	}
}

test "a handover whose begin lands on layer time zero keeps that begin" {
	const stage = new Stage();
	stage.play([ramp("opacity", 0, 1)], stage.options());
	nmLayerSetNow(16);
	stage.clock.advance(16);
	assert nmLayerTiming(stage.tag, OPACITY, OFFSET) === 16;
	assert near(stage.shownOpacity(516), 0.516), "shown " + stage.shownOpacity(516).toString();
	stage.close();
}

class CountingClock {
	manual: ManualClock = new ManualClock();
	frames: int32 = 0;
	deadlines: int32 = 0;
	clock: Clock;

	constructor() {
		this.clock = {
			now: (): float64 => this.manual.time,
			request: (callback: (time: float64) => void): int32 => {
				this.frames += 1;
				return this.manual.request(callback);
			},
			cancel: (id: int32): void => this.manual.cancel(id),
			requestAt: (time: float64, callback: (time: float64) => void): int32 => {
				this.deadlines += 1;
				return this.manual.requestAt(time, callback);
			},
		};
	}
}

test "a fully handed-over player asks for no frame while it plays, and still reports its repeat and its end" {
	const stage = new Stage();
	const counting = new CountingClock();
	const player = stage.play([ramp("opacity", 0, 1)], { ...motionOptions(counting.clock), repeat: 1 });
	let repeated: int32 = 0;
	let completed: int32 = 0;
	player.onRepeat = (): void => { repeated += 1; };
	player.onComplete = (): void => { completed += 1; };
	counting.manual.advance(16);
	assert nmLayerLive(stage.tag, OPACITY) === 1, "handed to the layer";
	const started = counting.frames;
	for (let i: int32 = 0; i < 70; i += 1) { counting.manual.advance(16); }
	assert counting.frames === started, "frames while playing: " + (counting.frames - started).toString();
	assert counting.deadlines > 0, "it sleeps to a mark";
	assert repeated === 1, "repeat " + repeated.toString();
	assert completed === 0;
	assert near(player.totalTime, 1136) && near(player.time, 136) && player.iteration === 2,
		"a read catches up: " + player.totalTime.toString();
	assert counting.frames === started, "a read asks for no frame";
	for (let i: int32 = 0; i < 80; i += 1) { counting.manual.advance(16); }
	assert completed === 1 && player.time === 1000, "completed " + completed.toString() + " at " + player.time.toString();
	stage.close();
}

test "a player wakes to its controls: a pause between marks holds the time it was paused at" {
	const stage = new Stage();
	const counting = new CountingClock();
	const player = stage.play([ramp("opacity", 0, 1)], motionOptions(counting.clock));
	counting.manual.advance(16);
	counting.manual.advance(384);
	player.pause();
	assert near(player.time, 400), "paused at " + player.time.toString();
	assert nmLayerLive(stage.tag, OPACITY) === 0 && near(nmOpacity(stage.tag), 0.4),
		"the layer holds the paused value: " + nmOpacity(stage.tag).toString();
	stage.close();
}

class Shown {
	opacity: float64 = 0;
	translateX: float64 = 0;
}

class Controlled {
	stage: Stage = new Stage();
	frames: ManualFrames;
	shown: Shown = new Shown();
	reference: MotionPlayer | null = null;

	constructor(engine: LayerEngine, controlled: boolean = true) {
		installLayerEngine(engine);
		if (controlled) {
			this.frames = useManualFrames();
		} else {
			this.frames = new ManualFrames();
			setFrameDriver(wallLikeDriver(this.frames));
		}
	}

	options(): MotionOptions { return motionOptions(frameClock()); }

	play(tracks: MotionTrack[]): NativeMotionPlayer {
		const element: MotionElement = { slot: "box", node: this.stage.handles[0].node };
		this.reference = new MotionPlayer(
			documentOf(tracks),
			tracks.map((track: MotionTrack): MotionBinding => ({
				slot: "box",
				property: track.property,
				write: (value: MotionValue): void => {
					if (track.property === "opacity") { this.shown.opacity = value.number; }
					else { this.shown.translateX = value.number; }
				},
				read: null,
			})),
			this.options(),
		);
		return nativeMotionPlayer(documentOf(tracks), motionElements([element]), [], this.options()) as NativeMotionPlayer;
	}

	presentedOpacity(): float64 {
		return presentedComponent(nativeViewOf(this.stage.handles[0].node), LayerComponent.Opacity);
	}

	presentedTranslateX(): float64 {
		return presentedComponent(nativeViewOf(this.stage.handles[0].node), LayerComponent.TranslateX);
	}

	close(): void {
		this.stage.close();
		setFrameDriver(null);
	}
}

function routeOf(routes: TrackRoute[], property: string): TrackRoute {
	for (const route of routes) {
		if (route.property === property) { return route; }
	}
	throw new Error("no route for " + property);
}

test "under a controlled clock an engine that cannot hold runs handed tracks on the evaluator at the stepped time" {
	const run = new Controlled(nativeLayerEngine());
	const before = nmLayerAnimates();
	const player = run.play([ramp("opacity", 0, 1), ramp("translateX", 0, 100)]);
	for (let i: int32 = 0; i < 5; i += 1) {
		run.frames.step(3);
		const reference = run.shown;
		assert near(nmOpacity(run.stage.tag), reference.opacity), "opacity " + nmOpacity(run.stage.tag).toString() + " vs " + reference.opacity.toString();
		assert near(nmTranslateX(run.stage.tag), reference.translateX), "translateX " + nmTranslateX(run.stage.tag).toString();
	}
	assert near(nmOpacity(run.stage.tag), run.frames.time / 1000), "opacity " + nmOpacity(run.stage.tag).toString();
	assert nmLayerAnimates() === before, "nothing handed over";
	const routes = player.routes();
	assert routes.length === 2, "one route per run";
	assert routeOf(routes, "opacity").route === MotionRoute.Evaluator && routeOf(routes, "transform").route === MotionRoute.Evaluator;
	assert routeOf(routes, "opacity").reason === "motion: the layer engine cannot follow a controlled clock",
		routeOf(routes, "opacity").reason;
	assert routeOf(routes, "opacity").slot === "box";
	run.close();
}

test "under a controlled clock an engine that holds shows the stepped time itself, opacity and transform" {
	const run = new Controlled(mockLayerEngine());
	const before = nmLayerAnimates();
	const player = run.play([ramp("opacity", 0, 1), ramp("translateX", 0, 100)]);
	run.frames.step(1);
	assert nmLayerAnimates() === before + 2, "both properties are handed over";
	for (let i: int32 = 0; i < 6; i += 1) {
		run.frames.step(7);
		const reference = run.shown;
		assert near(run.presentedOpacity(), reference.opacity), "opacity " + run.presentedOpacity().toString() + " vs " + reference.opacity.toString() + " at " + run.frames.time.toString();
		assert near(run.presentedTranslateX(), reference.translateX), "translateX " + run.presentedTranslateX().toString() + " vs " + reference.translateX.toString();
	}
	assert near(run.presentedOpacity(), run.frames.time / 1000), "opacity " + run.presentedOpacity().toString();
	const routes = player.routes();
	assert routeOf(routes, "opacity").route === MotionRoute.EngineFollowing && routeOf(routes, "opacity").reason === "";
	assert routeOf(routes, "transform").route === MotionRoute.EngineFollowing;
	run.frames.runAll();
	assert nmLayerLive(run.stage.tag, OPACITY) === 0 && nmOpacity(run.stage.tag) === 1, "the end removes the animation";
	run.close();
}

test "under the wall driver a handed run reports the engine following and the engine keeps its own clock" {
	const stage = new Stage();
	setFrameDriver(null);
	const element: MotionElement = { slot: "box", node: stage.handles[0].node };
	const player = nativeMotionPlayer(
		documentOf([ramp("opacity", 0, 1)]),
		motionElements([element]),
		[],
		stage.options(),
	) as NativeMotionPlayer;
	stage.clock.advance(16);
	const routes = player.routes();
	assert routes.length === 1 && routes[0].route === MotionRoute.EngineFollowing && routes[0].reason === "";
	assert nmLayerLive(stage.tag, OPACITY) === 1, "handed to the compositor";
	stage.close();
}

test "a clock taken over after a handed start re-plans the run onto the evaluator and follows the stepped clock" {
	const run = new Controlled(nativeLayerEngine(), false);
	const wall = run.frames;
	const player = run.play([ramp("opacity", 0, 1)]);
	wall.step(2);
	assert routeOf(player.routes(), "opacity").route === MotionRoute.EngineFollowing, "handed under the wall";
	assert nmLayerLive(run.stage.tag, OPACITY) === 1;
	const taken = controlledAt(wall.time);
	taken.step(10);
	assert player.time > 0, "the player reads the stepped clock";
	assert routeOf(player.routes(), "opacity").route === MotionRoute.Evaluator, "re-planned";
	assert nmLayerLive(run.stage.tag, OPACITY) === 0, "the compositor animation is removed";
	assert near(nmOpacity(run.stage.tag), taken.time / 1000), "opacity at the stepped time " + nmOpacity(run.stage.tag).toString();
	run.close();
}

test "a clock taken over while a handed player sleeps re-plans at the swap and the engine shows the stepped time with no read in between" {
	const run = new Controlled(mockLayerEngine(), false);
	const wall = run.frames;
	const player = run.play([ramp("opacity", 0, 1), ramp("translateX", 0, 100)]);
	wall.step(2);
	assert nmLayerLive(run.stage.tag, OPACITY) === 1 && nmLayerLive(run.stage.tag, TRANSFORM) === 1, "handed under the wall";
	const taken = controlledAt(wall.time);
	taken.step(5);
	assert near(run.presentedOpacity(), taken.time / 1000), "opacity " + run.presentedOpacity().toString() + " at " + taken.time.toString();
	assert near(run.presentedTranslateX(), taken.time / 10), "translateX " + run.presentedTranslateX().toString();
	assert routeOf(player.routes(), "opacity").route === MotionRoute.EngineFollowing && nmLayerLive(run.stage.tag, OPACITY) === 1;
	run.close();
}

test "a controlled clock swapped for another controlled clock re-plans a sleeping handed player onto the new one" {
	const run = new Controlled(mockLayerEngine());
	run.play([ramp("opacity", 0, 1)]);
	run.frames.step(2);
	const second = controlledAt(500);
	second.step(3);
	assert near(run.presentedOpacity(), 0.548), "opacity " + run.presentedOpacity().toString();
	run.close();
}

test "a controlled clock that starts earlier than the player's time holds the player at its last time until the clock passes it" {
	const run = new Controlled(nativeLayerEngine(), false);
	const wall = run.frames;
	wall.time = 5000;
	run.play([ramp("opacity", 0, 1)]);
	wall.step(1);
	const last = nmOpacity(run.stage.tag);
	const taken = controlledAt(0);
	taken.step(3);
	assert near(nmOpacity(run.stage.tag), last), "held " + nmOpacity(run.stage.tag).toString();
	taken.time = wall.time + 100;
	taken.step(1);
	assert near(nmOpacity(run.stage.tag), (taken.time - 5000) / 1000), "resumed " + nmOpacity(run.stage.tag).toString();
	run.close();
}

test "a clock returning to the wall releases the hold, so both handed tracks are re-handed live and none stays held" {
	const run = new Controlled(mockLayerEngine());
	run.play([ramp("opacity", 0, 1), ramp("translateX", 0, 100)]);
	run.frames.step(2);
	const mark = markHands();
	const wall = new ManualFrames();
	wall.time = run.frames.time;
	setFrameDriver(wallLikeDriver(wall));
	assert nmLayerLive(run.stage.tag, OPACITY) === 1 && nmLayerLive(run.stage.tag, TRANSFORM) === 1, "re-handed on the swap";
	assert handedLive(mark) === 2 && handedHeld(mark) === 0, "live " + handedLive(mark).toString() + ", held " + handedHeld(mark).toString();
	run.close();
}

test "a running player on the evaluator under a controlled clock with no hold is handed to the compositor when the wall takes over" {
	const run = new Controlled(nativeLayerEngine());
	const player = run.play([ramp("opacity", 0, 1)]);
	run.frames.step(3);
	assert nmLayerLive(run.stage.tag, OPACITY) === 0, "evaluator";
	const wall = new ManualFrames();
	wall.time = run.frames.time;
	setFrameDriver(wallLikeDriver(wall));
	assert nmLayerLive(run.stage.tag, OPACITY) === 1, "re-handed on the swap";
	assert routeOf(player.routes(), "opacity").route === MotionRoute.EngineFollowing;
	run.close();
}

function takeWall(at: float64): ManualFrames {
	const wall = new ManualFrames();
	wall.time = at;
	setFrameDriver(wallLikeDriver(wall));
	return wall;
}

test "a player disposed while the clock is held leaves nothing held or re-handed when the wall takes over" {
	const run = new Controlled(mockLayerEngine());
	const player = run.play([ramp("opacity", 0, 1), ramp("translateX", 0, 100)]);
	run.frames.step(10);
	const stepped = player.totalTime;
	player.dispose();
	assert nmLayerLive(run.stage.tag, OPACITY) === 0 && nmLayerLive(run.stage.tag, TRANSFORM) === 0, "disposal removes both held tracks";
	assert near(nmOpacity(run.stage.tag), stepped / 1000), "the model keeps the stepped value " + nmOpacity(run.stage.tag).toString();
	const mark = markHands();
	takeWall(run.frames.time);
	assert handedLive(mark) === 0 && handedHeld(mark) === 0, "live " + handedLive(mark).toString() + ", held " + handedHeld(mark).toString();
	assert nmLayerLive(run.stage.tag, OPACITY) === 0 && nmLayerLive(run.stage.tag, TRANSFORM) === 0, "nothing returns on release";
	assert near(nmOpacity(run.stage.tag), stepped / 1000), "the value stays";
	run.close();
}

test "a track handed after the hold began is held at its own local time and handed live on release beside the first" {
	const run = new Controlled(mockLayerEngine());
	run.play([ramp("opacity", 0, 1)]);
	run.frames.step(10);
	const mark = markHands();
	const late = run.play([ramp("translateX", 0, 100)]);
	run.frames.step(5);
	assert handedHeld(mark) === 1 && handedLive(mark) === 0, "held " + handedHeld(mark).toString() + ", live " + handedLive(mark).toString();
	assert near(run.presentedTranslateX(), run.shown.translateX), "the late track shows its own stepped time " + run.presentedTranslateX().toString();
	assert late.totalTime > 0 && late.totalTime < 200, "late local time " + late.totalTime.toString();
	const release = markHands();
	takeWall(run.frames.time);
	assert handedLive(release) === 2 && handedHeld(release) === 0, "live " + handedLive(release).toString() + ", held " + handedHeld(release).toString();
	assert nmLayerLive(run.stage.tag, OPACITY) === 1 && nmLayerLive(run.stage.tag, TRANSFORM) === 1;
	assert near(nmLayerTiming(run.stage.tag, TRANSFORM, OFFSET), late.rawTime), "re-handed at the late player's own time";
	run.close();
}

test "the wall taking over ahead of the stepped clock gives the layer the time the player reports" {
	const run = new Controlled(mockLayerEngine());
	const player = run.play([ramp("opacity", 0, 1)]);
	run.frames.step(10);
	const held = player.totalTime;
	takeWall(run.frames.time + 300);
	assert near(player.totalTime, held + 300), "the player takes the wall's elapsed time " + player.totalTime.toString();
	assert near(nmLayerTiming(run.stage.tag, OPACITY, OFFSET), held + 300), "the layer is re-handed at it " + nmLayerTiming(run.stage.tag, OPACITY, OFFSET).toString();
	run.close();
}

test "the wall taking over behind the stepped clock keeps the player at its last time until the wall passes it" {
	const run = new Controlled(mockLayerEngine());
	const player = run.play([ramp("opacity", 0, 1)]);
	run.frames.step(10);
	const held = player.totalTime;
	const mark = markHands();
	const wall = takeWall(run.frames.time - 300);
	assert near(player.totalTime, held), "never earlier than its last time " + player.totalTime.toString();
	assert handedLive(mark) === 1 && handedHeld(mark) === 0, "re-handed live once";
	assert near(nmLayerTiming(run.stage.tag, OPACITY, OFFSET), held), "from the held time";
	assert near(nmLayerTiming(run.stage.tag, OPACITY, 3), 300), "starting when the wall reaches the player's time " + nmLayerTiming(run.stage.tag, OPACITY, 3).toString();
	wall.advance(100);
	assert near(player.totalTime, held), "still held while the wall is 200 ms behind " + player.totalTime.toString();
	wall.advance(300);
	assert near(player.totalTime, held + 100), "runs once the wall passed it " + player.totalTime.toString();
	run.close();
}

test "a yoyo with repeats stepped into its reversed leg is re-handed live on release with its repeat count and reversal" {
	const run = new Controlled(mockLayerEngine());
	const element: MotionElement = { slot: "box", node: run.stage.handles[0].node };
	let options = run.options();
	options.repeat = 2;
	options.yoyo = true;
	const player = nativeMotionPlayer(documentOf([ramp("opacity", 0, 1)]), motionElements([element]), [], options) as NativeMotionPlayer;
	run.frames.step(70);
	const mark = markHands();
	takeWall(run.frames.time);
	assert handedLive(mark) === 1 && handedHeld(mark) === 0;
	assert nmLayerTiming(run.stage.tag, OPACITY, 1) === 1.5, "three legs are one and a half cycles " + nmLayerTiming(run.stage.tag, OPACITY, 1).toString();
	assert nmLayerTiming(run.stage.tag, OPACITY, 2) === 1, "autoreverses";
	assert near(nmLayerTiming(run.stage.tag, OPACITY, OFFSET), player.rawTime), "from the player's playhead " + nmLayerTiming(run.stage.tag, OPACITY, OFFSET).toString();
	assert player.rawTime > 1000, "the playhead is in the second leg " + player.rawTime.toString();
	run.close();
}

test "a controlled clock that starts earlier keeps the held layer at the player's last time until the clock passes it" {
	const run = new Controlled(mockLayerEngine());
	const player = run.play([ramp("opacity", 0, 1)]);
	run.frames.step(10);
	const held = player.totalTime;
	const earlier = controlledAt(run.frames.time - 300);
	earlier.step(3);
	assert near(player.totalTime, held), "the player holds " + player.totalTime.toString();
	assert near(run.presentedOpacity(), held / 1000), "the layer shows the player's time " + run.presentedOpacity().toString();
	earlier.step(20);
	assert player.totalTime > held + 1, "the player runs once the clock passed it " + player.totalTime.toString();
	assert near(run.presentedOpacity(), player.totalTime / 1000), "the layer follows " + run.presentedOpacity().toString();
	run.close();
}
