import { scrollSource } from "pulse/src/scroll";
import { domHost, documentBody } from "../../src/platform/browser/dom";
import { HostNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View, ViewHandle } from "../../src/components/primitives";
import { ManualFrames, setFrameDriver, useManualFrames } from "../../src/animation/frame";
import { MotionRoute, TrackRoute } from "../../src/motion/route";
import { wakeFires } from "../../src/motion/wake";
import { sleepAsync } from "std/core/promise";
import {
	MotionDocument,
	MotionTrack,
	linearKeyframe,
	numberValue,
} from "pulse/src/document";
import { MotionOptions, MotionPlayer, motionOptions } from "pulse/src/player";
import {
	ElementValue,
	MotionElement,
	BrowserMotionPlayer,
	browserMotionPlayer,
	elementScrollSource,
	elementValue,
	frameClock,
	motionElements,
} from "../../src/motion/waapi";
import { MotionPolicy } from "pulse/src/policy";
import { timing } from "pulse/src/value";
import { Easing } from "pulse/src/easing";

extern class HTMLElement {
	extern getAnimations(): Animation[];
	extern remove(): void;
}

extern class Animation {}

extern function computed(
	el: HTMLElement,
	property: string,
): string from "getComputedStyle(#)[#]";

extern function animationTime(el: HTMLElement): float64 from
	"(el => el.getAnimations()[0].currentTime)(#)";

extern function animationState(el: HTMLElement): string from
	"(el => el.getAnimations().map(a => a.playState).join())(#)";

extern function makeScroller(): HTMLElement from
	"(() => { const s = document.createElement('div'); s.style.cssText = 'height: 50px; width: 50px; overflow-y: scroll; overflow-x: hidden'; const c = document.createElement('div'); c.style.height = '150px'; s.append(c); document.body.append(s); return s; })()";

extern function hideTimelines(): () => void from
	"(() => { const saved = [globalThis.ScrollTimeline, globalThis.ViewTimeline]; delete globalThis.ScrollTimeline; delete globalThis.ViewTimeline; return () => { globalThis.ScrollTimeline = saved[0]; globalThis.ViewTimeline = saved[1]; }; })()";

function mount(): HostNode {
	const nodes: HostNode[] = [];
	render(
		element(
			<View
				ref={(h: ViewHandle): void => { nodes.push(h.node); }}
				style={{ width: 40, height: 40, backgroundColor: "#333" }}
			/>,
		),
		domHost(),
		documentBody(),
	);
	return nodes[0];
}

function dom(node: HostNode): HTMLElement {
	return node as unknown as HTMLElement;
}

function ramp(slot: string, property: string, to: float64): MotionTrack {
	return {
		slot,
		property,
		kind: numberValue(0).kind,
		keyframes: [linearKeyframe("a", 0, 0), linearKeyframe("b", 1000, to)],
	};
}

function fadeAndSlide(node: HostNode, options: MotionOptions): MotionPlayer {
	const doc: MotionDocument = {
		version: 1,
		root: "main",
		clips: [
			{
				id: "main",
				duration: 1000,
				tracks: [ramp("box", "opacity", 1), ramp("box", "translateX", 100)],
				placements: [],
				labels: [],
			},
		],
	};
	return browserMotionPlayer(doc, motionElements([{ slot: "box", node }]), [], options);
}

function boxValue(node: HostNode, property: string): ElementValue {
	const elements = motionElements([{ slot: "box", node }]);
	return elementValue(0, new MotionPolicy(), elements, "box", property) as ElementValue;
}

function near(a: float64, b: float64, tolerance: float64): boolean {
	return Math.abs(a - b) <= tolerance;
}

function onManualClock(): ManualFrames {
	const clock = useManualFrames();
	clock.time = performance.now();
	return clock;
}

function routeOf(routes: TrackRoute[], property: string): TrackRoute {
	for (const route of routes) {
		if (route.property === property) { return route; }
	}
	throw new Error("no route for " + property);
}

test "a handed player follows the stepped clock and holds while wall time passes" {
	const node = mount();
	const el = dom(node);
	const clock = onManualClock();
	try {
		const player = fadeAndSlide(node, motionOptions(frameClock()));
		let completed = 0;
		player.onComplete = (): void => { completed += 1; };
		clock.step(1);
		assert el.getAnimations().length === 2, "animations: " + el.getAnimations().length.toString();
		const fires = wakeFires();
		clock.step(5);
		const first = animationTime(el);
		clock.step(5);
		const second = animationTime(el);
		assert near(second - first, 80, 1e-6), "ten stepped frames moved the animation " +
			(second - first).toString() + " ms, first " + first.toString();
		assert near(parseFloat(computed(el, "opacity")), second / 1000, 1e-3), "computed opacity " +
			computed(el, "opacity") + " at " + second.toString();
		assert animationState(el) === "paused,paused", "held: " + animationState(el);
		assert wakeFires() === fires, "the app thread took motion steps: " + (wakeFires() - fires).toString();
		await sleepAsync(200);
		assert animationTime(el) === second, "wall time moved it: " + animationTime(el).toString() +
			" from " + second.toString();
		assert near(player.time, second, 1e-6), "the evaluator reads " + player.time.toString() +
			" where the animation shows " + second.toString();
		clock.step(70);
		await sleepAsync(60);
		assert completed === 1, "completed: " + completed.toString();
		assert el.getAnimations().length === 0, "a finished animation is cancelled";
		assert parseFloat(computed(el, "opacity")) === 1 && computed(el, "translate") === "100px",
			computed(el, "opacity") + " " + computed(el, "translate");
		player.dispose();
	} finally {
		setFrameDriver(null);
		el.remove();
	}
}

test "a handed value follows the stepped clock, holds on wall time and finishes with it" {
	const node = mount();
	const el = dom(node);
	const clock = onManualClock();
	try {
		const value = boxValue(node, "translateX");
		let ended = "";
		const fires = wakeFires();
		value.animate(timing(100, { duration: 1000, easing: Easing.linear }), (finished: boolean): void => {
			ended = finished ? "finished" : "interrupted";
		});
		assert value.handedOver, "handed to WAAPI";
		assert animationTime(el) === 0, "starts at its start: " + animationTime(el).toString();
		clock.step(10);
		assert near(animationTime(el), 160, 1e-6), "stepped to " + animationTime(el).toString();
		assert near(parseFloat(computed(el, "translate")), 16, 0.01), computed(el, "translate");
		assert animationState(el) === "paused", animationState(el);
		await sleepAsync(200);
		assert near(animationTime(el), 160, 1e-6), "wall time moved it to " + animationTime(el).toString();
		assert wakeFires() === fires, "the value took motion steps: " + (wakeFires() - fires).toString();
		clock.step(70);
		await sleepAsync(60);
		assert ended === "finished", "ended: " + ended;
		assert value.get() === 100 && el.getAnimations().length === 0, value.get().toString();
		value.dispose();
	} finally {
		setFrameDriver(null);
		el.remove();
	}
}

test "a player handed on the wall continues on a controlled clock and back" {
	const node = mount();
	const el = dom(node);
	const player = fadeAndSlide(node, motionOptions(frameClock()));
	try {
		await sleepAsync(150);
		assert animationState(el) === "running,running", animationState(el);
		const clock = onManualClock();
		clock.step(1);
		const held = animationTime(el);
		assert animationState(el) === "paused,paused" && held > 100, animationState(el) + " at " + held.toString();
		await sleepAsync(200);
		assert animationTime(el) === held, "wall time moved it";
		clock.step(5);
		assert near(animationTime(el) - held, 80, 1e-6), "stepped " + (animationTime(el) - held).toString();
		assert near(player.time, animationTime(el), 1e-6), "the evaluator reads " + player.time.toString();
		const before = animationTime(el);
		setFrameDriver(null);
		await sleepAsync(120);
		assert animationState(el) === "running,running", "back on the wall: " + animationState(el);
		assert animationTime(el) > before + 50, "it runs on the wall again " + animationTime(el).toString();
	} finally {
		setFrameDriver(null);
		player.dispose();
		el.remove();
	}
}

test "a handed track reports engine-following under the wall and a controlled clock" {
	const node = mount();
	const el = dom(node);
	const player = fadeAndSlide(node, motionOptions(frameClock())) as BrowserMotionPlayer;
	const value = boxValue(node, "scaleX");
	try {
		await sleepAsync(40);
		const wall = player.routes();
		assert wall.length === 2 && routeOf(wall, "opacity").route === MotionRoute.EngineFollowing &&
			routeOf(wall, "opacity").reason === "" && routeOf(wall, "translateX").route === MotionRoute.EngineFollowing,
			"wall routes";
		const idle = value.route();
		assert idle.route === MotionRoute.Evaluator && idle.reason !== "", "an idle value hands nothing: " + idle.reason;
		value.animate(timing(2, { duration: 1000, easing: Easing.linear }));
		assert value.route().route === MotionRoute.EngineFollowing && value.route().reason === "", "wall value route";
		const clock = onManualClock();
		clock.step(1);
		const controlled = player.routes();
		assert routeOf(controlled, "opacity").route === MotionRoute.EngineFollowing &&
			routeOf(controlled, "translateX").reason === "", "controlled routes";
		assert value.route().route === MotionRoute.EngineFollowing, "controlled value route";
	} finally {
		setFrameDriver(null);
		value.dispose();
		player.dispose();
		el.remove();
	}
}

test "a scroll-driven run is not participating in the clock and the evaluator fallback says why" {
	const node = mount();
	const el = dom(node);
	const scroller = makeScroller();
	const clock = onManualClock();
	try {
		const source = scrollSource(elementScrollSource(scroller as unknown as HostNode));
		const hidden = hideTimelines();
		const evaluated = fadeAndSlide(node, { ...motionOptions(frameClock()), source }) as BrowserMotionPlayer;
		hidden();
		const fallback = evaluated.routes();
		assert fallback.length === 2 && routeOf(fallback, "opacity").route === MotionRoute.Evaluator &&
			routeOf(fallback, "opacity").reason !== "", "fallback routes";
		evaluated.dispose();
		const real = fadeAndSlide(node, {
			...motionOptions(frameClock()),
			source,
		}) as BrowserMotionPlayer;
		clock.step(2);
		const routes = real.routes();
		assert routeOf(routes, "opacity").route === MotionRoute.NotParticipating &&
			routeOf(routes, "opacity").reason === "motion: a scroll-driven animation follows its scroll, not the clock",
			"scroll routes: " + routeOf(routes, "opacity").reason;
		real.dispose();
	} finally {
		setFrameDriver(null);
		scroller.remove();
		el.remove();
	}
}
