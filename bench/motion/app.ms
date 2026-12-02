import {
	MotionDocument,
	MotionKeyframe,
	MotionTrack,
	ValueKind,
	colorValue,
	linearKeyframe,
	numberValue,
} from "pulse/src/document";
import { motionOptions } from "pulse/src/player";
import { Composition } from "pulse/src/target";
import { MotionPolicy } from "pulse/src/policy";
import { AnimatedValue, spring } from "pulse/src/value";
import {
	browserMotionPlayer,
	elementValue,
	motionElements,
} from "../../src/motion/waapi";
import { neonClock } from "../../src/motion/neon";
import { HostNode } from "../../src/render/hostTypes";

extern class HTMLElement {
	extern animate(frames: unknown, options: unknown): unknown;
}

extern function query(name: string): string from "(n => new URLSearchParams(location.search).get(n) ?? '')(#)";

extern function makeField(count: int32): HTMLElement[] from
	"(n => { const root = document.createElement('div'); root.style.cssText = 'position:relative;width:800px;height:600px'; document.body.style.margin = '0'; document.body.append(root); const out = []; for (let i = 0; i < n; i++) { const d = document.createElement('div'); d.style.cssText = 'position:absolute;width:6px;height:6px;background:rgb(200,50,50);top:' + ((i * 7) % 590) + 'px;left:0'; root.append(d); out.push(d); } return out; })(#)";

extern function rawAnimate(el: HTMLElement, property: string, index: int32): void from
	"((el, p, i) => { const f = { translate: ['0px 0px', '780px 0px'], opacity: ['0.2', '1'], width: ['6px', '60px'], left: ['0px', '780px'], backgroundColor: ['rgb(200, 50, 50)', 'rgb(50, 50, 200)'] }[p]; el.animate({ [p]: f }, { duration: 3000 + (i % 7), iterations: Infinity, direction: 'alternate', easing: 'linear' }); })(#, #, #)";

extern function rawOklab(el: HTMLElement, index: int32): void from
	"((el, i) => { el.animate({ backgroundColor: ['oklab(0.62 0.12 0.05)', 'oklab(0.45 -0.02 -0.2)'] }, { duration: 3000 + (i % 7), iterations: Infinity, direction: 'alternate', easing: 'linear' }); })(#, #)";

extern function rafLoop(els: HTMLElement[], property: string): void from
	"((els, p) => { const t0 = performance.now(); const loop = (now) => { const t = now - t0; for (let i = 0; i < els.length; i++) { const k = ((t + (i % 7)) % 6000) / 3000; const v = k < 1 ? k : 2 - k; const s = els[i].style; if (p === 'translate') s.translate = (v * 780) + 'px 0px'; else if (p === 'opacity') s.opacity = String(0.2 + v * 0.8); else if (p === 'width') s.width = (6 + v * 54) + 'px'; else if (p === 'left') s.left = (v * 780) + 'px'; else s.backgroundColor = 'rgb(' + (200 - v * 150) + ', 50, ' + (50 + v * 150) + ')'; } requestAnimationFrame(loop); }; requestAnimationFrame(loop); })(#, #)";

extern function libAnimate(lib: string, els: HTMLElement[], property: string): void from
	"((lib, els, p) => { const to = { translate: 780, width: 60, left: 780 }[p]; const from = { translate: 0, width: 6, left: 0 }[p]; if (lib === 'motion') { const key = p === 'translate' ? 'x' : p; const unit = p === 'translate' ? [from, to] : [from + 'px', to + 'px']; globalThis.__motion.animate(els, { [key]: unit }, { duration: 3, ease: 'linear', repeat: Infinity, repeatType: 'reverse', onUpdate: () => {} }); } else { const key = p === 'translate' ? 'translateX' : p; globalThis.anime.animate(els, { [key]: p === 'translate' ? [from, to] : [from + 'px', to + 'px'], duration: 3000, ease: 'linear', loop: true, alternate: true }); } })(#, #, #)";

extern function ready(report: string): void from "(r => { globalThis.benchReady = r; })(#)";
extern function rawPlayerBlock(): void from "(() => { globalThis.block = (ms) => { const e = performance.now() + ms; while (performance.now() < e) {} }; })()";

function colorKeyframe(id: string, time: float64, r: float64, g: float64, b: float64): MotionKeyframe {
	const base = linearKeyframe(id, time, 0);
	return {
		id,
		time,
		value: colorValue(r, g, b, 1),
		handles: base.handles,
		connectedRight: true,
	};
}

function ramp(slot: string, property: string, kind: ValueKind): MotionTrack {
	if (kind === ValueKind.Color) {
		return {
			slot,
			property,
			kind,
			keyframes: [
				colorKeyframe("a", 0, 0.78, 0.2, 0.2),
				colorKeyframe("b", 3000, 0.2, 0.2, 0.78),
			],
		};
	}
	const to = property === "translateX" ? 780 : property === "width" ? 60 : property === "rotate" ? 90 :
		property === "left" ? 780 : property === "height" ? 60 : property === "borderRadius" ? 3 : 1;
	const from = property === "opacity" ? 0.2 : property === "width" || property === "height" ? 6 :
		property === "scale" ? 0.5 : 0;
	return {
		slot,
		property,
		kind,
		keyframes: [linearKeyframe("a", 0, from), linearKeyframe("b", 3000, to)],
	};
}

function documentOf(track: MotionTrack): MotionDocument {
	return {
		version: 1,
		root: "main",
		clips: [{ id: "main", duration: 3000, tracks: [track], placements: [], labels: [] }],
	};
}

function motionProperty(property: string): string {
	return property === "translate" ? "translateX" : property;
}

function springLoop(value: AnimatedValue, to: float64): void {
	value.animate(spring(to), (finished: boolean): void => {
		if (finished) { springLoop(value, to === 0 ? 780 : 0); }
	});
}

function start(): void {
	const count = parseInt(query("n")) as int32;
	const mode = query("mode");
	const property = query("prop");
	const els = makeField(count);
	rawPlayerBlock();
	if (mode === "motion" || mode === "anime") {
		libAnimate(mode, els, property);
	} else if (mode === "raf") {
		rafLoop(els, property);
	} else if (mode === "rawoklab") {
		for (let i = 0; i < els.length; i++) { rawOklab(els[i], i); }
	} else if (mode === "raw") {
		for (let i = 0; i < els.length; i++) { rawAnimate(els[i], property, i); }
	} else if (property === "spring") {
		for (let i = 0; i < els.length; i++) {
			const node = els[i] as unknown as HostNode;
			if (mode === "handed") {
				const value = elementValue(0, new MotionPolicy(), motionElements([{ slot: "e", node }]), "e", "translateX");
				springLoop(value, 780);
			} else {
				const value = new AnimatedValue(0, neonClock(), new MotionPolicy());
				const el = els[i];
				value.subscribe((next: float64): void => { setTranslate(el, next); });
				springLoop(value, 780);
			}
		}
	} else {
		const name = motionProperty(property);
		const kind = property === "backgroundColor" || property === "color" || property === "borderColor" ? ValueKind.Color : numberValue(0).kind;
		for (let i = 0; i < els.length; i++) {
			const options = {
				...motionOptions(neonClock()),
				repeat: -1,
				yoyo: true,
				composition: mode === "evaluator" ? Composition.Blend : Composition.Replace,
			};
			const player = browserMotionPlayer(
				documentOf(ramp("e", name, kind)),
				motionElements([{ slot: "e", node: els[i] as unknown as HostNode }]),
				[],
				options,
			);
			player.play();
		}
	}
	ready("started " + mode + " " + property + " " + count.toString());
}

extern function setTranslate(el: HTMLElement, x: float64): void from "((el, x) => { el.style.translate = x + 'px 0px'; })(#, #)";

start();
