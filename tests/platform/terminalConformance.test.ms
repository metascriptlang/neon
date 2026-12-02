import { createRoot, runWithOwner } from "../../src/core/owner";
import { flush, getOwner } from "../../src/core/runtime";
import { Computation } from "../../src/core/types";
import { NeonNode } from "../../src/render/node";
import { Host, HostNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { Text } from "../../src/components/primitives";
import { TerminalNode, createTerminalNode } from "../../src/platform/terminal/types";
import { terminalHost } from "../../src/platform/terminal/host";
import { paintTree } from "../../src/platform/terminal/paint";
import { ManualFrames, setFrameDriver, useManualFrames } from "../../src/animation/frame";
import { MotionSignals, neonClock, useAnimatedValue, useMotion } from "../../src/motion/neon";
import { Clock } from "pulse/src/clock";
import { flatten } from "pulse/src/compose";
import {
	ConformanceAdapter,
	ConformanceCase,
	ConformancePlayer,
	ConformanceProperty,
	ConformanceSupport,
	ConformanceTiming,
	ConformanceValue,
	runConformance,
} from "pulse/src/conformance";
import { conformanceCases } from "pulse/src/conformanceCases";
import { CONFORMANCE_GOLDEN } from "pulse/src/conformanceGolden";
import { CONFORMANCE_FRAME_MS } from "pulse/src/headless";
import { MotionDocument } from "pulse/src/document";
import { MotionBinding, MotionPlayer, motionOptions } from "pulse/src/player";
import { MotionPolicy } from "pulse/src/policy";
import { Composition } from "pulse/src/target";
import { AnimatedValue, AnimationSpec } from "pulse/src/value";
import { CHANNEL, boundDocument, conformanceReport } from "../motion/conformanceBindings";

const SCREEN_WIDTH = 80;

// The terminal drops transform, so each conformance property is a line of text on the screen:
// a read paints the tree and parses the line, the value as a terminal user sees it.
class Stage {
	frames: ManualFrames = useManualFrames();
	policy: MotionPolicy;
	signals: MotionSignals = new MotionSignals();
	names: string[] = [];
	root: TerminalNode;
	disposers: (() => void)[] = [];
	owner: Computation | null = null;

	constructor(properties: ConformanceProperty[], policy: MotionPolicy) {
		this.policy = policy;
		this.root = createTerminalNode("box");
		const host = terminalHost();
		for (const property of properties) {
			this.names.push(property.name);
			const read = this.signals.number(property.name, CHANNEL, property.initial);
			const view = (): NeonNode => <Text>{read().toString()}</Text>;
			const line: NeonNode = (h: Host, parent: HostNode, before: HostNode | null): void => {
				view()(h, parent, before);
			};
			this.disposers.push(render(line, host, this.root as unknown as HostNode));
		}
		this.owner = createRoot((dispose: () => void): Computation | null => {
			this.disposers.push(dispose);
			return getOwner();
		});
	}

	bindings(document: MotionDocument): MotionBinding[] {
		const slots: string[] = flatten(document).map((writer): string => writer.slot);
		return this.signals.bindings.filter((binding: MotionBinding): boolean => slots.includes(binding.slot));
	}

	player(document: MotionDocument, timing: ConformanceTiming, emit: (event: string) => void): ConformancePlayer {
		const bound = boundDocument(document);
		const player = runWithOwner(this.owner, (): MotionPlayer => useMotion(bound, this.bindings(bound), {
			...motionOptions(neonClock()),
			delay: timing.delay,
			repeat: timing.repeat,
			repeatDelay: timing.repeatDelay,
			yoyo: timing.yoyo,
			timeScale: timing.timeScale,
			paused: timing.paused,
			composition: timing.composition,
		}));
		player.onStart = (): void => { emit("start"); };
		player.onRepeat = (): void => { emit("repeat"); };
		player.onComplete = (): void => { emit("complete"); };
		player.onInterrupt = (): void => { emit("interrupt"); };
		player.onReverseComplete = (): void => { emit("reverseComplete"); };
		return {
			play: (): void => { player.play(); },
			pause: (): void => { player.pause(); },
			seek: (position: float64, suppressEvents: boolean): void => { player.seek(position, suppressEvents); },
			reverse: (): void => { player.reverse(); },
			setTimeScale: (rate: float64): void => { player.setTimeScale(rate); },
			cancel: (): void => { player.cancel(); },
			finish: (): void => { player.finish(); },
			revert: (): void => { player.revert(); },
			dispose: (): void => { player.dispose(); },
		};
	}

	value(property: string, composition: Composition): ConformanceValue {
		const target = this.signals.target(property, CHANNEL);
		const value = runWithOwner(this.owner, (): AnimatedValue => {
			const [_, made] = useAnimatedValue(target.read!().number, this.policy, target, composition);
			return made;
		});
		return {
			get: (): float64 => value.get(),
			set: (next: float64): void => { value.set(next); },
			animate: (spec: AnimationSpec, onEnd: ((finished: boolean) => void) | null): void => {
				value.animate(spec, onEnd);
			},
			cancel: (): void => { value.cancel(); },
			dispose: (): void => { value.dispose(); },
			subscribe: (callback: (next: float64) => void): (() => void) => value.subscribe(callback),
		};
	}

	advanceTo(time: float64): void {
		while (this.frames.time < time) {
			this.frames.advance(Math.min(CONFORMANCE_FRAME_MS, time - this.frames.time));
		}
	}

	read(property: string): float64 {
		flush();
		const index = this.names.indexOf(property) as int32;
		if (index < 0) { throw new Error("conformance terminal: unknown property " + property); }
		const lines = paintTree(this.root, SCREEN_WIDTH);
		if (index >= lines.length) { throw new Error("conformance terminal: " + property + " painted no line"); }
		return parseFloat(lines[index]);
	}

	close(): void {
		for (const dispose of this.disposers) { dispose(); }
		setFrameDriver(null);
	}
}

class TerminalConformance {
	stage: Stage | null = null;
	adapter: ConformanceAdapter;

	constructor() {
		this.adapter = {
			name: "neon terminal",
			support: (testCase: ConformanceCase): ConformanceSupport => ConformanceSupport.Evaluator,
			begin: (properties: ConformanceProperty[], policy: MotionPolicy): void => {
				this.stage = new Stage(properties, policy);
			},
			player: (document: MotionDocument, timing: ConformanceTiming, emit: (event: string) => void): ConformancePlayer =>
				this.live().player(document, timing, emit),
			value: (property: string, composition: Composition): ConformanceValue => this.live().value(property, composition),
			clock: (): Clock => neonClock(),
			advanceTo: (time: float64): void => { this.live().advanceTo(time); },
			read: (property: string): float64 => this.live().read(property),
			end: (): void => {
				const stage = this.stage;
				this.stage = null;
				if (stage !== null) { stage.close(); }
			},
		};
	}

	live(): Stage {
		const stage = this.stage;
		if (stage === null) { throw new Error("conformance terminal: no case running"); }
		return stage;
	}
}

test "the terminal host passes Pulse's conformance suite, a line of text per property" {
	const results = runConformance(new TerminalConformance().adapter, conformanceCases(), CONFORMANCE_GOLDEN);
	const failures = conformanceReport("neon terminal", results);
	assert results.length > 0;
	assert failures.length === 0, failures.join("\n");
}
