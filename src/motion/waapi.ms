import {
	cancelFrame,
	frameClockIsWall,
	frameNow,
	frameMemo,
	frameRequested,
	onFrameDriverChange,
	requestFrame,
	requestFrameAt,
	subscribeFrame,
} from "../animation/frame";
import { HostNode } from "../render/hostTypes";
import { Clock } from "pulse/src/clock";
import { ComposedTrack, flatten } from "pulse/src/compose";
import {
	MotionDocument,
	MotionKeyframe,
	MotionTrack,
	MotionValue,
	ValueKind,
	findClip,
	validate,
} from "pulse/src/document";
import { sampleTrack } from "pulse/src/evaluate";
import { MotionOptions } from "pulse/src/player";
import { MotionRoute, TrackRoute as TrackReport } from "./route";

export struct StyleProperty {
	name: string;
	css: string;
	prefix: string;
	suffix: string;
	kind: ValueKind;
	unit: string;
	axis: int32;
	identity: float64;
	engine: EngineClass;
}

export enum EngineClass {
	Compositor,
	Layout,
	MainThreadPaint,
}

export enum TrackRoute {
	Waapi,
	Style,
	Custom,
}

export struct WaapiKeyframe {
	offset: float64;
	value: string;
	easing: string;
}

export struct WaapiTiming {
	duration: float64;
	delay: float64;
	iterations: float64;
	direction: string;
	playbackRate: float64;
	fill: string;
}

export struct RoutedTrack {
	slot: string;
	property: string;
	route: TrackRoute;
	style: StyleProperty | null;
	keyframes: WaapiKeyframe[];
	delay: float64;
}

export struct CssRun {
	slot: string;
	css: string;
	properties: string[];
	route: TrackRoute;
	keyframes: WaapiKeyframe[];
	delay: float64;
}

export struct WaapiPlan {
	timing: WaapiTiming | null;
	tracks: RoutedTrack[];
	runs: CssRun[];
}

const NO_AXIS: int32 = -1;

function numeric(
	name: string,
	css: string,
	prefix: string,
	suffix: string,
	engine: EngineClass,
): StyleProperty {
	return {
		name,
		css,
		prefix,
		suffix,
		kind: ValueKind.Number,
		unit: suffix,
		axis: NO_AXIS,
		identity: 0,
		engine,
	};
}

function axis(
	name: string,
	css: string,
	unit: string,
	index: int32,
	identity: float64,
	engine: EngineClass,
): StyleProperty {
	const other = formatNumber(identity) + unit;
	return {
		name,
		css,
		prefix: index === 0 ? "" : other + " ",
		suffix: index === 0 && identity !== 0 ? unit + " " + other : unit,
		kind: ValueKind.Number,
		unit,
		axis: index,
		identity,
		engine,
	};
}

function colour(name: string, engine: EngineClass): StyleProperty {
	return {
		name,
		css: name,
		prefix: "",
		suffix: "",
		kind: ValueKind.Color,
		unit: "",
		axis: NO_AXIS,
		identity: 0,
		engine,
	};
}

const STYLE_PROPERTIES: StyleProperty[] = [
	numeric("opacity", "opacity", "", "", EngineClass.Compositor),
	axis("translateX", "translate", "px", 0, 0, EngineClass.Compositor),
	axis("translateY", "translate", "px", 1, 0, EngineClass.Compositor),
	numeric("rotate", "rotate", "", "deg", EngineClass.Compositor),
	numeric("scale", "scale", "", "", EngineClass.Compositor),
	axis("scaleX", "scale", "", 0, 1, EngineClass.Compositor),
	axis("scaleY", "scale", "", 1, 1, EngineClass.Compositor),
	numeric("width", "width", "", "px", EngineClass.Layout),
	numeric("height", "height", "", "px", EngineClass.Layout),
	numeric("left", "left", "", "px", EngineClass.Layout),
	numeric("top", "top", "", "px", EngineClass.Layout),
	numeric("right", "right", "", "px", EngineClass.Layout),
	numeric("bottom", "bottom", "", "px", EngineClass.Layout),
	numeric("borderRadius", "borderRadius", "", "px", EngineClass.MainThreadPaint),
	colour("backgroundColor", EngineClass.Compositor),
	colour("color", EngineClass.MainThreadPaint),
	colour("borderColor", EngineClass.MainThreadPaint),
];

function fail(message: string): never { throw new Error("motion: " + message); }

function formatNumber(value: float64): string {
	const rounded = Math.round(value * 1e6) / 1e6;
	return (rounded === 0 ? 0 : rounded).toString();
}

function engineClassName(engine: EngineClass): string {
	switch (engine) {
		case EngineClass.Layout: return "layout";
		case EngineClass.MainThreadPaint: return "main-thread paint";
		case EngineClass.Compositor: fail("a compositor property has no main-thread reason");
	}
}

function mainThreadReason(style: StyleProperty): string {
	return "motion: " + style.name + " is " + engineClassName(style.engine) +
		", which the browser runs on the main thread, so the evaluator runs it";
}

export function styleProperty(name: string): StyleProperty | null {
	for (const property of STYLE_PROPERTIES) {
		if (property.name === name) { return property; }
	}
	return null;
}

export function styleValue(
	property: StyleProperty,
	value: MotionValue,
): string {
	if (value.kind !== property.kind) {
		fail("value kind does not match CSS " + property.css);
	}
	if (value.kind === ValueKind.Number) {
		return property.prefix + formatNumber(value.number) + property.suffix;
	}
	const c = value.color;
	const channels = [c.r * 255, c.g * 255, c.b * 255].map(
		(channel: float64): string => formatNumber(channel),
	);
	return `rgba(${channels.join(", ")}, ${formatNumber(c.a)})`;
}

export function waapiTiming(
	options: MotionOptions,
	duration: float64,
): WaapiTiming | null {
	if (options.repeat !== 0 && options.repeatDelay !== 0) { return null; }
	return {
		duration,
		delay: options.delay,
		iterations: options.repeat < 0 ? Infinity : (options.repeat + 1) as float64,
		direction: options.yoyo ? "alternate" : "normal",
		playbackRate: options.timeScale,
		fill: "both",
	};
}

struct OffsetKey {
	offset: float64;
	value: MotionValue;
	easing: string;
	linear: boolean;
}

function segmentEasing(left: MotionKeyframe, right: MotionKeyframe): string {
	if (!left.connectedRight) { return "steps(1, end)"; }
	const points = [
		left.handles.rightX,
		left.handles.rightY,
		right.handles.leftX,
		right.handles.leftY,
	];
	const text = points.map((point: float64): string => formatNumber(point));
	return `cubic-bezier(${text.join(", ")})`;
}

const COLOUR_PROBES: float64[] = [0.25, 0.5, 0.75];
const COLOUR_DEPTH: int32 = 6;
const COLOUR_TOLERANCE = 0.5 / 255;

function colourGap(from: MotionValue, to: MotionValue, u: float64, actual: MotionValue): float64 {
	const a = from.color;
	const b = to.color;
	const c = actual.color;
	return Math.max(
		Math.max(Math.abs(a.r + u * (b.r - a.r) - c.r), Math.abs(a.g + u * (b.g - a.g) - c.g)),
		Math.max(Math.abs(a.b + u * (b.b - a.b) - c.b), Math.abs(a.a + u * (b.a - a.a) - c.a)),
	);
}

function bakeColour(
	track: MotionTrack,
	offset: (time: float64) => float64,
	from: float64,
	to: float64,
	left: MotionValue,
	right: MotionValue,
	depth: int32,
	out: OffsetKey[],
): void {
	let flat = true;
	for (const u of COLOUR_PROBES) {
		if (colourGap(left, right, u, sampleTrack(track, from + u * (to - from))) > COLOUR_TOLERANCE) {
			flat = false;
		}
	}
	if (flat || depth >= COLOUR_DEPTH) { return; }
	const middle = (from + to) / 2;
	const value = sampleTrack(track, middle);
	bakeColour(track, offset, from, middle, left, value, depth + 1, out);
	out.push({ offset: offset(middle), value, easing: "linear", linear: true });
	bakeColour(track, offset, middle, to, value, right, depth + 1, out);
}

function segmentLinear(left: MotionKeyframe, right: MotionKeyframe): boolean {
	return left.connectedRight && left.handles.rightX === left.handles.rightY &&
		right.handles.leftX === right.handles.leftY;
}

function offsetKeys(
	writer: ComposedTrack,
	duration: float64,
	delayable: boolean,
): OffsetKey[] | null {
	if (writer.start !== 0 && !delayable) { return null; }
	const keys = writer.track.keyframes;
	for (const key of keys) {
		if (key.time < 0 || key.time > writer.duration) { return null; }
	}
	const span = duration - writer.start;
	const offset = (time: float64): float64 => Math.min(
		1,
		Math.round(time / writer.rate / span * 1e8) / 1e8,
	);
	const out: OffsetKey[] = [];
	const first = keys[0];
	if (offset(first.time) > 0) {
		out.push(
			{
				offset: 0,
				value: first.value,
				easing: "linear",
				linear: true,
			},
		);
	}
	for (let i: int32 = 0; i < keys.length; i += 1) {
		const inner = i + 1 < keys.length;
		const baked = inner && keys[i].value.kind === ValueKind.Color && keys[i].connectedRight;
		out.push(
			{
				offset: offset(keys[i].time),
				value: keys[i].value,
				easing: baked ? "linear" : inner ? segmentEasing(keys[i], keys[i + 1]) : "linear",
				linear: baked || (inner ? segmentLinear(keys[i], keys[i + 1]) : true),
			},
		);
		if (baked) {
			bakeColour(
				writer.track,
				offset,
				keys[i].time,
				keys[i + 1].time,
				keys[i].value,
				keys[i + 1].value,
				0,
				out,
			);
		}
	}
	const last = keys[keys.length - 1];
	if (offset(last.time) < 1) {
		out.push(
			{
				offset: 1,
				value: last.value,
				easing: "linear",
				linear: true,
			},
		);
	}
	return out;
}

export function waapiKeyframes(
	writer: ComposedTrack,
	property: StyleProperty,
	duration: float64,
	delayable: boolean = false,
): WaapiKeyframe[] | null {
	const keys = offsetKeys(writer, duration, delayable);
	if (keys === null) { return null; }
	return keys.map(
		(key: OffsetKey): WaapiKeyframe => ({
			offset: key.offset,
			value: styleValue(property, key.value),
			easing: key.easing,
		}),
	);
}

export function axisValue(
	property: StyleProperty,
	values: float64[],
): string {
	const parts = values.map(
		(value: float64): string => formatNumber(value) + property.unit,
	);
	return parts.join(" ");
}

function segmentAt(keys: OffsetKey[], from: float64, to: float64): int32 {
	for (let i: int32 = 0; i + 1 < keys.length; i += 1) {
		if (keys[i].offset <= from && to <= keys[i + 1].offset) { return i; }
	}
	fail("an offset lies outside the keyframes it merges");
}

function exactAt(keys: OffsetKey[], offset: float64): float64 | null {
	const i = segmentAt(keys, offset, offset);
	const left = keys[i];
	const right = keys[i + 1];
	if (offset === right.offset) { return right.value.number; }
	if (offset === left.offset || left.value.number === right.value.number) {
		return left.value.number;
	}
	if (left.easing === "steps(1, end)") { return left.value.number; }
	if (!left.linear) { return null; }
	const t = (offset - left.offset) / (right.offset - left.offset);
	return left.value.number + (right.value.number - left.value.number) * t;
}

function pieceEasing(
	keys: OffsetKey[],
	from: float64,
	to: float64,
): string | null {
	const left = keys[segmentAt(keys, from, to)];
	if (left.linear) { return "linear"; }
	if (left.easing === "steps(1, end)") { return left.easing; }
	const right = keys[segmentAt(keys, from, to) + 1];
	return left.offset === from && right.offset === to ? left.easing : null;
}

function mergeAxes(
	property: StyleProperty,
	members: OffsetKey[][],
): WaapiKeyframe[] | null {
	const offsets: float64[] = [];
	for (const keys of members) {
		for (const key of keys) {
			if (!offsets.includes(key.offset)) { offsets.push(key.offset); }
		}
	}
	offsets.sort((a: float64, b: float64): float64 => a - b);
	const values: float64[][] = [];
	for (const offset of offsets) {
		const row: float64[] = [];
		for (const keys of members) {
			const value = exactAt(keys, offset);
			if (value === null) { return null; }
			row.push(value);
		}
		values.push(row);
	}
	const out: WaapiKeyframe[] = [];
	for (let i: int32 = 0; i < offsets.length; i += 1) {
		let easing = "linear";
		let chosen = false;
		for (let m: int32 = 0; i + 1 < offsets.length && m < members.length;
			m += 1) {
			if (values[i][m] === values[i + 1][m]) { continue; }
			const piece = pieceEasing(members[m], offsets[i], offsets[i + 1]);
			if (piece === null || (chosen && piece !== easing)) { return null; }
			easing = piece;
			chosen = true;
		}
		out.push(
			{
				offset: offsets[i],
				value: axisValue(property, values[i]),
				easing,
			},
		);
	}
	return out;
}

function delayable(timing: WaapiTiming | null): boolean {
	return timing !== null && timing.iterations === 1;
}

function kindName(kind: ValueKind): string {
	return match (kind) {
		ValueKind.Number => "number",ValueKind.Color => "colour",
	};
}

function routeTrack(
	writers: ComposedTrack[],
	custom: string[],
	timing: WaapiTiming | null,
	duration: float64,
): RoutedTrack {
	const track = writers[0].track;
	const slot = writers[0].slot;
	const name = slot + "." + track.property;
	if (custom.includes(name)) {
		return {
			slot,
			property: track.property,
			route: TrackRoute.Custom,
			style: null,
			keyframes: [],
			delay: 0,
		};
	}
	const style = styleProperty(track.property);
	if (style === null) { fail("no browser binding for track " + name); }
	if (style.kind !== track.kind) {
		fail(
			"track " + name + " holds a " + kindName(track.kind) + " but CSS " +
				style.css +
				" takes a " +
				kindName(style.kind),
		);
	}
	const keyframes = timing !== null && writers.length === 1 && style.engine === EngineClass.Compositor
		? waapiKeyframes(writers[0], style, duration, delayable(timing))
		: null;
	if (keyframes === null) {
		return {
			slot,
			property: track.property,
			route: TrackRoute.Style,
			style,
			keyframes: [],
			delay: 0,
		};
	}
	return {
		slot,
		property: track.property,
		route: TrackRoute.Waapi,
		style,
		keyframes,
		delay: writers[0].start,
	};
}

function cssRuns(
	tracks: RoutedTrack[],
	groups: ComposedTrack[][],
	duration: float64,
	timing: WaapiTiming | null,
): CssRun[] {
	const runs: CssRun[] = [];
	const members: int32[][] = [];
	for (let i: int32 = 0; i < tracks.length; i += 1) {
		const style = tracks[i].style;
		if (style === null) { continue; }
		let index: int32 = -1;
		for (let r: int32 = 0; r < runs.length; r += 1) {
			if (runs[r].slot === tracks[i].slot && runs[r].css === style.css) {
				index = r;
			}
		}
		if (index < 0) {
			runs.push(
				{
					slot: tracks[i].slot,
					css: style.css,
					properties: [],
					route: tracks[i].route,
					keyframes: tracks[i].keyframes,
					delay: tracks[i].delay,
				},
			);
			members.push([]);
			index = runs.length - 1;
		}
		runs[index].properties.push(tracks[i].property);
		members[index].push(i);
	}
	const out: CssRun[] = [];
	for (let r: int32 = 0; r < runs.length; r += 1) {
		out.push(
			members[r].length > 1
				? mergeRun(runs[r], members[r], tracks, groups, duration, timing)
				: runs[r],
		);
	}
	return out;
}

function mergeRun(
	run: CssRun,
	unordered: int32[],
	tracks: RoutedTrack[],
	groups: ComposedTrack[][],
	duration: float64,
	timing: WaapiTiming | null,
): CssRun {
	const members = unordered.slice(0);
	const named = members.map(
		(i: int32): string => run.slot + "." + tracks[i].property,
	);
	for (const i of members) {
		if ((tracks[i].style as StyleProperty).axis === NO_AXIS) {
			fail(
				named.join(" and ") + " both write CSS " + run.css +
					": a uniform value and an axis have no exact merge",
			);
		}
	}
	members.sort(
		(a: int32, b: int32) => (tracks[a].style as StyleProperty).axis -
			(tracks[b].style as StyleProperty).axis,
	);
	const keys: OffsetKey[][] = [];
	const delay = tracks[members[0]].delay;
	for (const i of members) {
		const own = tracks[i].route === TrackRoute.Waapi &&
				tracks[i].delay === delay
			? offsetKeys(groups[i][0], duration, delayable(timing))
			: null;
		if (own !== null) { keys.push(own); }
	}
	const merged = keys.length === members.length
		? mergeAxes(tracks[members[0]].style as StyleProperty, keys)
		: null;
	return {
		slot: run.slot,
		css: run.css,
		properties: members.map((i: int32): string => tracks[i].property),
		route: merged === null ? TrackRoute.Style : TrackRoute.Waapi,
		keyframes: merged ?? [],
		delay: merged === null ? 0 : delay,
	};
}

function runOf(runs: CssRun[], track: RoutedTrack): CssRun | null {
	for (const run of runs) {
		if (run.slot === track.slot && run.properties.includes(track.property)) {
			return run;
		}
	}
	return null;
}

export function planWaapi(
	doc: MotionDocument,
	options: MotionOptions,
	custom: string[],
): WaapiPlan {
	validate(doc);
	const duration = findClip(doc, doc.root).duration;
	const timing = waapiTiming(options, duration);
	const keys: string[] = [];
	const groups: ComposedTrack[][] = [];
	for (const writer of flatten(doc)) {
		const key = writer.slot + "\n" + writer.track.property;
		const index = keys.indexOf(key);
		if (index >= 0) { groups[index].push(writer); } else {
			keys.push(key);
			groups.push([writer]);
		}
	}
	const tracks = groups.map(
		(writers: ComposedTrack[]): RoutedTrack => routeTrack(
			writers,
			custom,
			timing,
			duration,
		),
	);
	const runs = cssRuns(tracks, groups, duration, timing);
	return {
		timing,
		tracks: tracks.map(
			(track: RoutedTrack): RoutedTrack => {
				const run = runOf(runs, track);
				return run === null ? track : { ...track, route: run.route };
			},
		),
		runs,
	};
}

export function frameClock(): Clock {
	return {
		now: (): float64 => frameNow(),
		request: (callback: (time: float64) => void): int32 => requestFrame(
			callback,
		),
		cancel: (id: int32): void => cancelFrame(id),
		requestAt: (time: float64, callback: (time: float64) => void): int32 =>
			requestFrameAt(time, callback),
	};
}

export struct MotionElement {
	slot: string;
	node: HostNode;
}

struct YieldedField {
	slot: string;
	field: string;
}

const TRANSFORM_PARTS: string[] = [
	"translate",
	"translateX",
	"translateY",
	"rotate",
	"scale",
	"scaleX",
	"scaleY",
];

export function styleFieldOf(property: string): string {
	return TRANSFORM_PARTS.includes(property) ? "transform" : property;
}

export class MotionElements {
	declared: string[] = [];
	version: int32 = 0;
	private entries: MotionElement[] = [];
	private watchers: (() => void)[] = [];
	private yielded: YieldedField[] = [];

	watch(placed: () => void): () => void {
		this.watchers.push(placed);
		return (): void => {
			this.watchers = this.watchers.filter((watcher: () => void): boolean => watcher !== placed);
		};
	}

	private placed(): void {
		this.version += 1;
		for (const watcher of this.watchers.slice(0)) { watcher(); }
	}

	declare(slot: string): void {
		if (!this.declared.includes(slot)) { this.declared.push(slot); }
	}

	set(slot: string, node: HostNode): void {
		this.declare(slot);
		this.entries = this.entries.filter(
			(entry: MotionElement): boolean => entry.slot !== slot,
		);
		this.entries.push({ slot, node });
		this.placed();
	}

	clear(slot: string, node: HostNode): void {
		const before = this.entries.length;
		this.entries = this.entries.filter(
			(entry: MotionElement): boolean => entry.slot !== slot || entry.node !== node,
		);
		if (this.entries.length !== before) { this.placed(); }
	}

	node(slot: string): HostNode | null {
		for (const entry of this.entries) {
			if (entry.slot === slot) { return entry.node; }
		}
		return null;
	}

	yields(slot: string, property: string): boolean {
		const field = styleFieldOf(property);
		for (const entry of this.yielded) {
			if (entry.slot === slot && entry.field === field) { return true; }
		}
		return false;
	}

	nodeFor(slot: string, property: string): HostNode | null {
		return this.yields(slot, property) ? null : this.node(slot);
	}

	yieldField(slot: string, field: string, yielded: boolean): void {
		if (this.yields(slot, field) === yielded) { return; }
		if (yielded) {
			this.yielded.push({ slot, field });
		} else {
			this.yielded = this.yielded.filter(
				(entry: YieldedField): boolean => entry.slot !== slot || entry.field !== field,
			);
		}
		this.placed();
	}
}

export function motionElements(entries: MotionElement[]): MotionElements {
	const elements = new MotionElements();
	for (const entry of entries) { elements.set(entry.slot, entry.node); }
	return elements;
}

when (js) {
	import { numberValue } from "pulse/src/document";
	import { MotionBinding, MotionPlayer } from "pulse/src/player";
	import { WakeClock, untilMark } from "./wake";
	import { MirrorDemand, watchOf } from "./demand";
	import { MotionPolicy } from "pulse/src/policy";
	import { Easing, EasingFunction } from "pulse/src/easing";
	import { cssLinear, sampleEasing, sampleSpring } from "pulse/src/progress";
	import {
		ScrollAxis,
		ScrollSource,
		TimeSource,
		TimeSourceKind,
		ViewRange,
		ViewSubject,
		sourceProgress,
	} from "pulse/src/scroll";
	import { createSpring } from "pulse/src/spring";
	import { Composition, MotionTarget } from "pulse/src/target";
	import { AnimatedValue, AnimationKind, AnimationSpec } from "pulse/src/value";

	extern class Animation {
		currentTime: number | null;
		startTime: number | null;
		playbackRate: number;
		extern play(): void;
		extern pause(): void;
		extern cancel(): void;
		extern finish(): void;
	}

	extern class HTMLElement {}

	extern function onFinish(animation: Animation, callback: () => void): void from
		"((a, f) => { a.onfinish = f; })(#, #)";

	extern function animateStyle(
		element: HTMLElement,
		property: string,
		offsets: float64[],
		values: string[],
		easings: string[],
		duration: float64,
		delay: float64,
		iterations: float64,
		direction: string,
		fill: string,
		timeline: AnimationTimeline | null,
		range: string,
	): Animation from
		"((el, p, o, v, e, duration, delay, iterations, direction, fill, timeline, range) => el.animate(o.map((offset, i) => ({ offset, easing: e[i], [p]: v[i] })), { duration, delay, iterations, direction, fill, ...(timeline === null ? {} : { timeline }), ...(range === '' ? {} : { rangeStart: range + ' 0%', rangeEnd: range + ' 100%' }) }))(#, #, #, #, #, #, #, #, #, #, #, #)";

	extern class AnimationTimeline {}

	extern function timelineConstructor(name: string): boolean from
		"(n => typeof globalThis[n] === 'function')(#)";
	extern function scrollTimeline(source: HTMLElement, axis: string): AnimationTimeline from
		"((source, axis) => new ScrollTimeline({ source, axis }))(#, #)";
	extern function viewTimeline(
		subject: HTMLElement,
		axis: string,
		insetStart: float64,
		insetEnd: float64,
	): AnimationTimeline from
		"((subject, axis, s, e) => new ViewTimeline({ subject, axis, inset: s + 'px ' + e + 'px' }))(#, #, #, #)";
	extern function nearestScroller(element: HTMLElement): HTMLElement | null from
		"(el => { for (let p = el.parentElement; p !== null; p = p.parentElement) { const s = getComputedStyle(p); if (![s.overflowX, s.overflowY].every((o) => o === 'visible' || o === 'clip')) { return p; } } return document.scrollingElement; })(#)";
	extern function scrollStartEdge(element: HTMLElement, axis: string): string from
		"((el, a) => { const s = getComputedStyle(el); const w = s.writingMode; if (w === '') { return ''; } const text = w.startsWith('horizontal'); const rtl = s.direction === 'rtl'; if (a === 'x' || (a !== 'y' && text !== (a === 'block'))) { return (text ? rtl : w.endsWith('-rl')) ? 'right' : 'left'; } return !text && (w === 'sideways-lr') !== rtl ? 'bottom' : 'top'; })(#, #)";
	extern function scrollOffset(element: HTMLElement, edge: string): float64 from
		"((el, e) => Math.abs(e === 'left' || e === 'right' ? el.scrollLeft : el.scrollTop))(#, #)";
	extern function scrollRange(element: HTMLElement, edge: string): float64 from
		"((el, e) => e === 'left' || e === 'right' ? el.scrollWidth - el.clientWidth : el.scrollHeight - el.clientHeight)(#, #)";
	extern function scrollport(element: HTMLElement, edge: string): float64 from
		"((el, e) => e === 'left' || e === 'right' ? el.clientWidth : el.clientHeight)(#, #)";
	extern function subjectStart(subject: HTMLElement, scroller: HTMLElement, edge: string): float64 from
		"((el, s, e) => { const a = el.getBoundingClientRect(); const page = s === document.scrollingElement; const b = page ? null : s.getBoundingClientRect(); const left = page ? 0 : b.left + s.clientLeft; const top = page ? 0 : b.top + s.clientTop; const x = Math.abs(s.scrollLeft); const y = Math.abs(s.scrollTop); return e === 'left' ? a.left - left + x : e === 'right' ? left + s.clientWidth - a.right + x : e === 'bottom' ? top + s.clientHeight - a.bottom + y : a.top - top + y; })(#, #, #)";
	extern function subjectSize(subject: HTMLElement, edge: string): float64 from
		"((el, e) => e === 'left' || e === 'right' ? el.offsetWidth : el.offsetHeight)(#, #)";

	function axisName(axis: ScrollAxis): string {
		return match (axis) {
			ScrollAxis.Block => "block",
			ScrollAxis.Inline => "inline",
			ScrollAxis.X => "x",
			ScrollAxis.Y => "y",
		};
	}

	function rangeName(range: ViewRange): string {
		return match (range) {
			ViewRange.Cover => "cover",
			ViewRange.Contain => "contain",
			ViewRange.Entry => "entry",
			ViewRange.Exit => "exit",
		};
	}

	class ScrollEdges {
		private element: HTMLElement;
		private edges: string[] = ["", "", "", ""];

		constructor(element: HTMLElement) {
			this.element = element;
		}

		of(axis: ScrollAxis): string {
			const index: int32 = match (axis) {
				ScrollAxis.Block => 0,
				ScrollAxis.Inline => 1,
				ScrollAxis.X => 2,
				ScrollAxis.Y => 3,
			};
			if (this.edges[index] === "") {
				this.edges[index] = scrollStartEdge(this.element, axisName(axis));
			}
			return this.edges[index];
		}
	}

	class ElementScroller {
		offset: (axis: ScrollAxis) => float64;
		max: (axis: ScrollAxis) => float64;
		viewport: (axis: ScrollAxis) => float64;
		element: HTMLElement;

		constructor(element: HTMLElement) {
			this.element = element;
			const edges = new ScrollEdges(element);
			this.offset = (axis: ScrollAxis): float64 => scrollOffset(element, edges.of(axis));
			this.max = (axis: ScrollAxis): float64 => scrollRange(element, edges.of(axis));
			this.viewport = (axis: ScrollAxis): float64 => scrollport(element, edges.of(axis));
		}
	}

	class ElementSubject {
		start: (axis: ScrollAxis) => float64;
		size: (axis: ScrollAxis) => float64;
		element: HTMLElement;
		scroller: HTMLElement;

		constructor(element: HTMLElement, scroller: HTMLElement) {
			this.element = element;
			this.scroller = scroller;
			const edges = new ScrollEdges(scroller);
			this.start = (axis: ScrollAxis): float64 => subjectStart(element, scroller, edges.of(axis));
			this.size = (axis: ScrollAxis): float64 => subjectSize(element, edges.of(axis));
		}
	}

	function domNode(node: HostNode, what: string): HTMLElement {
		if (!isDomNode(node)) { fail(what + " is not a DOM element"); }
		return node as unknown as HTMLElement;
	}

	export function elementScrollSource(scroller: HostNode): ScrollSource {
		return new ElementScroller(domNode(scroller, "a scroll source"));
	}

	export function elementViewSubject(subject: HostNode, scroller: HostNode): ViewSubject {
		return new ElementSubject(domNode(subject, "a view subject"), domNode(scroller, "a view scroller"));
	}

	function browserTimeline(source: TimeSource): AnimationTimeline | null {
		if (source.kind === TimeSourceKind.Time) { return null; }
		const scroller = source.scroller;
		if (!(scroller instanceof ElementScroller)) { return null; }
		const element = (scroller as ElementScroller).element;
		if (source.kind === TimeSourceKind.Scroll) {
			return timelineConstructor("ScrollTimeline") ? scrollTimeline(element, axisName(source.axis)) : null;
		}
		const subject = source.subject;
		if (!(subject instanceof ElementSubject) || !timelineConstructor("ViewTimeline")) { return null; }
		const own = subject as ElementSubject;
		if (own.scroller !== element || nearestScroller(own.element) !== element) { return null; }
		return viewTimeline(own.element, axisName(source.axis), source.inset.start, source.inset.end);
	}

	function timelineRange(source: TimeSource): string {
		return source.kind === TimeSourceKind.View ? rangeName(source.range) : "";
	}
	extern function commitStyles(
		animation: Animation,
		element: HTMLElement,
		property: string,
	): void from
		"((a, el, p) => { if (!el.isConnected) { return; } try { a.commitStyles(); } catch (e) { const v = getComputedStyle(el).getPropertyValue(p); if (v === '') { throw new Error(`motion: the browser refused to commit ${p} and computed no value for it: ${e.message}`); } el.style.setProperty(p, v); } })(#, #, #)";
	extern function timelineTime(): float64 from
		"((typeof document === 'undefined' || document.timeline.currentTime === null) ? -1 : document.timeline.currentTime)";

	function timelineNow(): float64 {
		const time = timelineTime();
		return time < 0 ? frameNow() : time;
	}

	const timelineOnce = frameMemo(timelineNow);

	function motionNow(): float64 {
		return frameClockIsWall() ? timelineOnce() : frameNow();
	}

	extern function endTime(animation: Animation): float64 from
		"(a => a.effect?.getComputedTiming().endTime ?? Infinity)(#)";

	function holdAt(animation: Animation, time: float64, rate: float64): void {
		const end = endTime(animation);
		if ((rate > 0 && Number.isFinite(end) && time >= end) || (rate < 0 && time <= 0)) {
			animation.finish();
			return;
		}
		animation.pause();
		animation.currentTime = time;
	}

	interface ClockFollower {
		live: () => boolean;
		follow: () => void;
		retake: () => void;
	}

	const followers = new Set<ClockFollower>();
	let pruneAt: int32 = 256;
	let hearsDriver = false;
	let followId: int32 = 0;

	function pruneFollowers(): ClockFollower[] {
		const live: ClockFollower[] = [];
		const dead: ClockFollower[] = [];
		for (const follower of followers) {
			if (follower.live()) { live.push(follower); } else { dead.push(follower); }
		}
		for (const follower of dead) { followers.delete(follower); }
		pruneAt = Math.max(256, followers.size * 2) as int32;
		return live;
	}

	function followClock(): void {
		const live = pruneFollowers();
		if (live.length === 0 || frameClockIsWall()) { return; }
		for (const follower of live) { follower.follow(); }
		followId = requestFrame((_: float64): void => followClock());
	}

	function armFollow(): void {
		if (followers.size === 0 || frameClockIsWall() || (followId !== 0 && frameRequested(followId))) { return; }
		followId = requestFrame((_: float64): void => followClock());
	}

	function enroll(follower: ClockFollower): void {
		if (!hearsDriver) { hearsDriver = true; onFrameDriverChange(driverChanged); }
		followers.add(follower);
		if (followers.size > pruneAt) { pruneFollowers(); }
		armFollow();
	}

	function driverChanged(): void {
		for (const follower of pruneFollowers()) { follower.retake(); }
		armFollow();
	}

	extern function liveNow(): float64 from "performance.now()";
	extern function startTimer(callback: () => void, ms: float64): float64 from
		"setTimeout(#, #)";
	extern function stopTimer(id: float64): void from "clearTimeout(#)";
	extern function readStyle(element: HTMLElement, property: string): string from
		"((el, p) => el.style[p])(#, #)";
	extern function domElement<T>(node: T): boolean from
		"(n => typeof HTMLElement !== 'undefined' && n instanceof HTMLElement)(#)";
	extern function writeStyle(element: HTMLElement, property: string, value: string): void from
		"((el, p, v) => { el.style[p] = v; })(#, #, #)";

	class TargetEntry {
		target: MotionTarget;
		run: StyleRun | null = null;
		holder: ElementValue | null = null;

		constructor(target: MotionTarget) {
			this.target = target;
			target.onClaim = (): void => {
				const run = this.run;
				if (run !== null) { run.evict(); }
				const holder = this.holder;
				if (holder !== null) { holder.yieldTarget(); }
			};
		}
	}

	class ElementSlot {
		element: HTMLElement;
		property: string;
		target: MotionTarget = new MotionTarget();

		constructor(element: HTMLElement, property: string) {
			this.element = element;
			this.property = property;
		}
	}

	let targetEntries: TargetEntry[] = [];
	let elementSlots: ElementSlot[] = [];
	let liveRuns: StyleRun[] = [];

	function isDomNode(node: HostNode): boolean {
		return domElement(node);
	}

	function entryOf(target: MotionTarget): TargetEntry {
		for (const entry of targetEntries) {
			if (entry.target === target) { return entry; }
		}
		const entry = new TargetEntry(target);
		targetEntries.push(entry);
		return entry;
	}

	function elementTarget(element: HTMLElement, property: string): MotionTarget {
		for (const slot of elementSlots) {
			if (slot.element === element && slot.property === property) {
				return slot.target;
			}
		}
		const slot = new ElementSlot(element, property);
		elementSlots.push(slot);
		return slot.target;
	}

	export function browserOwns(node: HostNode): boolean {
		return isDomNode(node);
	}

	export function showStyle(node: HostNode, property: string, value: MotionValue): void {
		const style = styleProperty(property);
		if (style === null) { fail("no CSS property " + property); }
		const element = node as unknown as HTMLElement;
		if (style.axis === NO_AXIS) {
			writeStyle(element, style.css, styleValue(style, value));
			return;
		}
		const shown = readStyle(element, style.css).split(" ")
			.filter((part: string): boolean => part !== "")
			.map((part: string): float64 => parseFloat(part));
		const uniform = shown.length === 1 && style.css === "scale";
		const values: float64[] = [
			shown.length > 0 ? shown[0] : style.identity,
			shown.length > 1 ? shown[1] : uniform ? shown[0] : style.identity,
		];
		values[style.axis] = value.number;
		writeStyle(element, style.css, axisValue(style, values));
	}

	enum RunMode {
		Unresolved,
		Dom,
		Fallback,
		Unmounted,
	}

	class StyleRun {
		plan: CssRun;
		styles: StyleProperty[];
		fallbacks: (MotionBinding | null)[];
		entries: TargetEntry[] = [];
		values: MotionValue[] = [];
		element: HTMLElement | null = null;
		mode: RunMode = RunMode.Unresolved;
		animation: Animation | null = null;
		evicted: boolean = false;
		ended: boolean = false;
		baseline: string = "";

		constructor(
			plan: CssRun,
			fallbacks: (MotionBinding | null)[],
			eager: HTMLElement | null,
		) {
			this.plan = plan;
			this.fallbacks = fallbacks;
			this.styles = plan.properties.map(
				(name: string): StyleProperty => styleProperty(name) as StyleProperty,
			);
			for (let i: int32 = 0; i < this.styles.length; i += 1) {
				const fallback = fallbacks[i];
				const own = fallback === null ? null : fallback.target;
				const target = own ?? elementTarget(
					eager as HTMLElement,
					this.styles[i].name,
				);
				this.entries.push(entryOf(target));
				this.values.push(numberValue(this.styles[i].identity));
			}
		}

		get dom(): HTMLElement {
			return this.element as HTMLElement;
		}

		cssText(): string {
			if (this.styles.length === 1) {
				return styleValue(this.styles[0], this.values[0]);
			}
			return axisValue(
				this.styles[0],
				this.values.map((value: MotionValue): float64 => value.number),
			);
		}

		evict(): void {
			const animation = this.animation;
			if (animation === null) { return; }
			this.animation = null;
			this.evicted = true;
			this.release();
			animation.pause();
			try {
				commitStyles(animation, this.dom, this.plan.css);
			} finally {
				animation.cancel();
			}
		}

		release(): void {
			for (const entry of this.entries) {
				if (entry.run === this) { entry.run = null; }
			}
			liveRuns = liveRuns.filter((run: StyleRun): boolean => run !== this);
		}
	}

	function claimCss(run: StyleRun): void {
		const rivals = liveRuns.filter(
			(other: StyleRun): boolean => other.element === run.element &&
				other.plan.css === run.plan.css,
		);
		for (const rival of rivals) { rival.evict(); }
		liveRuns.push(run);
	}

	function everyBound(fallbacks: (MotionBinding | null)[]): boolean {
		return fallbacks.every(
			(fallback: MotionBinding | null): boolean => fallback !== null,
		);
	}

	function browserWake(): WakeClock {
		return new WakeClock(
			{
				now: (): float64 => motionNow(),
				request: (callback: (time: float64) => void): int32 =>
					requestFrame((_: float64): void => { callback(motionNow()); }),
				subscribe: (callback: (time: float64) => void): int32 =>
					subscribeFrame((_: float64): void => { callback(motionNow()); }),
				cancel: (id: int32): void => { cancelFrame(id); },
			},
			(ms: float64, fire: (time: float64) => void): (() => void) => {
				if (!frameClockIsWall()) {
					const id = requestFrameAt(frameNow() + ms, fire);
					return (): void => { cancelFrame(id); };
				}
				const timer = startTimer((): void => { fire(liveNow()); }, ms);
				return (): void => { stopTimer(timer); };
			},
		);
	}

	class BrowserRuns {
		doc: MotionDocument;
		options: MotionOptions;
		bindings: MotionBinding[] = [];
		runs: StyleRun[] = [];
		wake: WakeClock = browserWake();
		player: BrowserMotionPlayer | null = null;
		reverting: boolean = false;
		private elements: MotionElements;
		private unwatch: () => void = (): void => {};
		private mirrors: MirrorDemand;
		private timing: WaapiTiming | null;
		private evaluated: boolean;
		private source: TimeSource;
		private timeline: AnimationTimeline | null;
		private range: string;
		private resolvedVersion: int32 = -1;
		private anchorAt: float64 = 0;
		private anchorTime: float64 = 0;
		private anchorRate: float64 = 0;
		private plainRoutes: TrackReport[] = [];
		private follower: ClockFollower = {
			live: (): boolean => this.live(),
			follow: (): void => this.keepTime(),
			retake: (): void => this.retake(),
		};

		constructor(
			doc: MotionDocument,
			elements: MotionElements,
			bindings: MotionBinding[],
			options: MotionOptions,
		) {
			this.mirrors = new MirrorDemand((): void => { this.wake.reschedule(); }, (): void => { this.wake.flush(); });
			this.source = options.source;
			this.timeline = browserTimeline(options.source);
			this.range = timelineRange(options.source);
			this.doc = doc;
			this.elements = elements;
			const owned: MotionBinding[] = [];
			for (const binding of bindings) {
				if (elements.declared.includes(binding.slot) &&
					styleProperty(binding.property) !== null) {
					owned.push(binding);
				} else {
					this.bindings.push(binding);
					this.plainRoutes.push({
						slot: binding.slot,
						property: binding.property,
						route: MotionRoute.Evaluator,
						reason: "motion: the property is not a CSS property of a browser element",
					});
				}
			}
			this.evaluated = this.bindings.length > 0;
			const plan = planWaapi(
				doc,
				options,
				this.bindings.map(
					(binding: MotionBinding): string => binding.slot + "." + binding.property,
				),
			);
			this.timing = plan.timing;
			const evaluate = options.composition === Composition.Blend ||
				(this.scrolled() && this.timeline === null);
			for (const planned of plan.runs) {
				const css = evaluate && planned.route === TrackRoute.Waapi
					? { ...planned, route: TrackRoute.Style }
					: planned;
				const fallbacks = css.properties.map(
					(property: string): MotionBinding | null => {
						for (const binding of owned) {
							if (binding.slot === css.slot && binding.property === property) {
								return binding;
							}
						}
						return null;
					},
				);
				const run = new StyleRun(css, fallbacks, this.eager(css, fallbacks));
				this.mirrors.follow(fallbacks);
				this.runs.push(run);
				for (let i: int32 = 0; i < run.styles.length; i += 1) {
					this.bindings.push(this.bind(run, i));
				}
			}
			if (this.runs.some((run: StyleRun): boolean => run.plan.route === TrackRoute.Waapi)) {
				this.wake.wake = (): float64 | null => this.nextWake();
			}
			this.unwatch = elements.watch((): void => { this.wake.reschedule(); });
			this.options = {
				...options,
				clock: this.timeline !== null ? this.holdingClock() : this.wake.clock,
			};
		}

		private scrolled(): boolean {
			return this.source.kind !== TimeSourceKind.Time;
		}

		private holdingClock(): Clock {
			const clock = this.wake.clock;
			return {
				now: clock.now,
				request: (callback: (time: float64) => void): int32 => clock.request((time: float64): void => {
					this.holdWhileInactive();
					callback(time);
				}),
				cancel: clock.cancel,
			};
		}

		private holdWhileInactive(): void {
			if (sourceProgress(this.source) !== null) { return; }
			this.resolveAll();
			for (const run of this.runs) {
				if (run.animation !== null) { writeStyle(run.dom, run.plan.css, run.cssText()); }
			}
		}

		routes(): TrackReport[] {
			const out: TrackReport[] = [];
			for (const run of this.runs) {
				let route = MotionRoute.EngineFollowing;
				let reason = "";
				if (run.plan.route === TrackRoute.Waapi && this.timeline !== null) {
					route = MotionRoute.NotParticipating;
					reason = "motion: a scroll-driven animation follows its scroll, not the clock";
				} else if (run.plan.route !== TrackRoute.Waapi) {
					route = MotionRoute.Evaluator;
					reason = this.scrolled() && this.timeline === null
						? "motion: the browser has no timeline for this scroll source, so the whole player runs on the evaluator"
						: this.options.composition === Composition.Blend
						? "motion: a Blend composition runs on the evaluator"
						: "motion: the track cannot be handed to WAAPI";
				}
				for (const property of run.plan.properties) {
					const own = styleProperty(property) as StyleProperty;
					out.push({
						slot: run.plan.slot,
						property,
						route,
						reason: route === MotionRoute.Evaluator && own.engine !== EngineClass.Compositor
							? mainThreadReason(own)
							: reason,
					});
				}
			}
			return out.concat(this.plainRoutes);
		}

		alignAll(): void {
			this.resolveAll();
			for (const run of this.runs) { this.align(run); }
		}

		dispose(): void {
			this.unwatch();
			this.mirrors.release();
		}

		halt(commit: boolean): void {
			this.resolveAll();
			let refused = "";
			for (const run of this.runs) {
				run.evicted = false;
				const animation = run.animation;
				if (animation === null) { continue; }
				run.animation = null;
				run.release();
				animation.pause();
				if (commit) {
					for (let i: int32 = 0; i < run.styles.length; i += 1) {
						this.mirror(run, i, run.values[i]);
					}
				}
				try {
					if (commit && this.timeline !== null) {
						writeStyle(run.dom, run.plan.css, run.cssText());
					} else if (commit) {
						animation.currentTime = this.localTime();
						commitStyles(animation, run.dom, run.plan.css);
					}
				} catch (e) {
					if (refused === "") { refused = e.message; }
				}
				animation.cancel();
			}
			if (refused !== "") { throw new Error(refused); }
		}

		private eager(
			run: CssRun,
			fallbacks: (MotionBinding | null)[],
		): HTMLElement | null {
			if (everyBound(fallbacks)) { return null; }
			const node = this.elements.node(run.slot);
			if (node === null || !isDomNode(node)) {
				fail(
					"no element for slot " + run.slot + " of track " + run.slot + "." +
						run.properties[0],
				);
			}
			return node as unknown as HTMLElement;
		}

		private placed(run: StyleRun): HTMLElement | null {
			const node = this.elements.nodeFor(run.plan.slot, run.plan.css);
			return node !== null && isDomNode(node) ? node as unknown as HTMLElement : null;
		}

		private moved(run: StyleRun): boolean {
			if (run.mode !== RunMode.Dom && run.mode !== RunMode.Unmounted) { return false; }
			return this.placed(run) !== run.element;
		}

		private resolveAll(): void {
			const version = this.elements.version;
			if (version === this.resolvedVersion) { return; }
			this.resolvedVersion = version;
			for (const run of this.runs) {
				if (run.mode === RunMode.Unresolved) {
					const element = this.placed(run);
					if (element !== null) {
						run.element = element;
						run.mode = RunMode.Dom;
						this.adopt(run);
					} else if (this.elements.node(run.plan.slot) !== null) {
						run.mode = RunMode.Unmounted;
					} else {
						run.mode = RunMode.Fallback;
					}
				} else if (this.moved(run)) {
					this.replace(run, this.placed(run));
				}
			}
		}

		private replace(run: StyleRun, element: HTMLElement | null): void {
			const animation = run.animation;
			if (animation !== null) {
				run.animation = null;
				run.release();
				animation.cancel();
			}
			run.ended = false;
			run.evicted = false;
			run.element = element;
			if (element === null) {
				run.mode = RunMode.Unmounted;
				return;
			}
			run.mode = RunMode.Dom;
			this.adopt(run);
		}

		private adopt(run: StyleRun): void {
			let known = false;
			for (let i: int32 = 0; i < run.styles.length; i += 1) {
				const fallback = run.fallbacks[i];
				const read = fallback === null ? null : fallback.read;
				if (read !== null) {
					run.values[i] = read();
					known = true;
				}
			}
			if (known) { writeStyle(run.dom, run.plan.css, run.cssText()); }
		}

		private bind(run: StyleRun, index: int32): MotionBinding {
			return {
				slot: run.plan.slot,
				property: run.plan.properties[index],
				write: (value: MotionValue): void => this.write(run, index, value),
				read: (): MotionValue => this.read(run, index),
				target: run.entries[index].target,
			};
		}

		private read(run: StyleRun, index: int32): MotionValue {
			this.resolveAll();
			const fallback = run.fallbacks[index];
			const own = fallback === null ? null : fallback.read;
			if (run.mode === RunMode.Dom) {
				run.baseline = readStyle(run.dom, run.plan.css);
			}
			return own === null ? numberValue(0) : own();
		}

		private write(run: StyleRun, index: int32, value: MotionValue): void {
			this.resolveAll();
			if (run.mode === RunMode.Fallback) {
				(run.fallbacks[index] as MotionBinding).write(value);
				return;
			}
			if (run.mode === RunMode.Unmounted) {
				const fallback = run.fallbacks[index];
				if (fallback !== null) { fallback.write(value); }
				return;
			}
			if (this.reverting) {
				writeStyle(run.dom, run.plan.css, run.baseline);
				this.mirror(run, index, value);
				return;
			}
			run.values[index] = value;
			run.entries[index].run = run;
			if (this.player === null || !this.running() || watchOf(run.fallbacks[index])?.watched === true) {
				this.mirror(run, index, value);
			}
			if (run.plan.route === TrackRoute.Style) {
				writeStyle(run.dom, run.plan.css, run.cssText());
				return;
			}
			if (run.animation !== null) {
				if (this.atEnd()) { this.finished(run, run.animation as Animation); }
				return;
			}
			if (run.ended) {
				writeStyle(run.dom, run.plan.css, run.cssText());
				return;
			}
			run.evicted = false;
			run.animation = this.start(run);
			claimCss(run);
			this.align(run);
		}

		private mirror(run: StyleRun, index: int32, value: MotionValue): void {
			const fallback = run.fallbacks[index];
			if (fallback !== null) { fallback.write(value); }
		}

		private start(run: StyleRun): Animation {
			const timing = this.timing as WaapiTiming;
			const keyframes = run.plan.keyframes;
			const animation = animateStyle(
				run.dom,
				run.plan.css,
				keyframes.map((keyframe: WaapiKeyframe): float64 => keyframe.offset),
				keyframes.map((keyframe: WaapiKeyframe): string => keyframe.value),
				keyframes.map((keyframe: WaapiKeyframe): string => keyframe.easing),
				timing.duration - run.plan.delay,
				timing.delay + run.plan.delay,
				timing.iterations,
				timing.direction,
				timing.fill,
				this.timeline,
				this.range,
			);
			if (this.timeline === null) {
				onFinish(animation, (): void => this.finished(run, animation));
			}
			return animation;
		}

		private atEnd(): boolean {
			const player = this.player;
			if (player === null || this.timeline !== null) { return false; }
			return player.timeScale > 0 ? player.rawTime >= player.totalDuration : player.rawTime <= 0;
		}

		private finished(run: StyleRun, animation: Animation): void {
			if (run.animation !== animation) { return; }
			run.animation = null;
			run.ended = true;
			run.release();
			writeStyle(run.dom, run.plan.css, this.finalKeyframe(run).value);
			animation.cancel();
		}

		private finalKeyframe(run: StyleRun): WaapiKeyframe {
			const timing = this.timing as WaapiTiming;
			const keyframes = run.plan.keyframes;
			const first = (this.player as BrowserMotionPlayer).timeScale < 0 ||
				(timing.direction === "alternate" && timing.iterations % 2 === 0);
			return keyframes[first ? 0 : keyframes.length - 1];
		}

		control(): void {
			this.wake.flush();
			for (const run of this.runs) { run.ended = false; }
		}

		private nextWake(): float64 | null {
			const player = this.player;
			if (player === null || this.evaluated || this.scrolled() || player.onUpdate !== null ||
				this.mirrors.watched) {
				return null;
			}
			for (const run of this.runs) {
				if (this.moved(run)) { return 1; }
			}
			const at = player.rawTime;
			const marks: float64[] = [];
			for (const run of this.runs) {
				if (run.mode === RunMode.Unmounted) { continue; }
				if (run.mode !== RunMode.Dom || run.plan.route !== TrackRoute.Waapi) {
					return null;
				}
				if (run.animation !== null || run.evicted) { continue; }
				if (run.plan.delay <= at) { return 1; }
				marks.push(run.plan.delay);
			}
			return untilMark(player, marks);
		}

		private running(): boolean {
			const player = this.player as BrowserMotionPlayer;
			if (player.paused) { return false; }
			const at = player.rawTime;
			return player.timeScale > 0 ? at < player.totalDuration : at > 0;
		}

		private localTime(): float64 {
			const player = this.player as BrowserMotionPlayer;
			return player.rawTime + (this.timing as WaapiTiming).delay;
		}

		private align(run: StyleRun): void {
			const animation = run.animation;
			if (animation === null || this.player === null) { return; }
			if (this.timeline !== null) {
				if ((this.player as BrowserMotionPlayer).paused) { animation.pause(); } else { animation.play(); }
				return;
			}
			animation.playbackRate = (this.player as BrowserMotionPlayer).timeScale;
			this.anchorAt = this.wake.now();
			this.anchorTime = this.localTime();
			this.anchorRate = this.running() ? animation.playbackRate : 0;
			if (this.anchorRate !== 0) { enroll(this.follower); }
			if (!frameClockIsWall()) {
				this.hold(animation);
				return;
			}
			if (this.running()) { animation.play(); } else { animation.pause(); }
			animation.currentTime = this.localTime();
		}

		private hold(animation: Animation): void {
			const time = this.anchorTime + (this.wake.now() - this.anchorAt) * this.anchorRate;
			holdAt(animation, time, this.anchorRate);
		}

		private live(): boolean {
			const player = this.player;
			return this.timeline === null && this.anchorRate !== 0 && player !== null && !player.disposed &&
				this.runs.some((run: StyleRun): boolean => run.animation !== null);
		}

		private keepTime(): void {
			for (const run of this.runs) {
				const animation = run.animation;
				if (animation !== null) { this.hold(animation); }
			}
		}

		private retake(): void {
			this.wake.flush();
			this.alignAll();
		}
	}

	export class BrowserMotionPlayer extends MotionPlayer {
		private setup: BrowserRuns;

		constructor(setup: BrowserRuns) {
			super(setup.doc, setup.bindings, setup.options);
			this.setup = setup;
			setup.player = this;
		}

		protected catchUp(): void {
			this.setup.wake.flush();
		}

		routes(): TrackReport[] {
			return this.setup.routes();
		}

		play(from: float64 | null = null, suppressEvents: boolean = true): void {
			this.setup.control();
			super.play(from, suppressEvents);
			this.setup.alignAll();
		}

		reverse(from: float64 | null = null, suppressEvents: boolean = true): void {
			this.setup.control();
			super.reverse(from, suppressEvents);
			this.setup.alignAll();
		}

		pause(atTime: float64 | null = null, suppressEvents: boolean = true): void {
			this.setup.control();
			super.pause(atTime, suppressEvents);
			this.setup.alignAll();
		}

		resume(): void {
			this.setup.control();
			super.resume();
			this.setup.alignAll();
		}

		restart(includeDelay: boolean = false, suppressEvents: boolean = true): void {
			this.setup.control();
			super.restart(includeDelay, suppressEvents);
			this.setup.alignAll();
		}

		seek(position: float64, suppressEvents: boolean = true): void {
			this.setup.control();
			super.seek(position, suppressEvents);
			this.setup.alignAll();
		}

		setTotalTime(value: float64, suppressEvents: boolean = false): void {
			this.setup.control();
			super.setTotalTime(value, suppressEvents);
			this.setup.alignAll();
		}

		setTime(value: float64, suppressEvents: boolean = false): void {
			this.setup.control();
			super.setTime(value, suppressEvents);
			this.setup.alignAll();
		}

		setTotalProgress(value: float64, suppressEvents: boolean = false): void {
			this.setup.control();
			super.setTotalProgress(value, suppressEvents);
			this.setup.alignAll();
		}

		setTimeScale(value: float64): void {
			this.setup.control();
			super.setTimeScale(value);
			this.setup.alignAll();
		}

		finish(): void {
			this.setup.control();
			super.finish();
			this.setup.alignAll();
		}

		cancel(): void {
			this.setup.control();
			super.cancel();
			this.setup.halt(true);
		}

		revert(): void {
			this.setup.reverting = true;
			try {
				super.revert();
			} finally {
				this.setup.reverting = false;
			}
			this.setup.halt(false);
		}

		dispose(): void {
			this.setup.control();
			this.setup.dispose();
			this.setup.halt(true);
			super.dispose();
		}
	}

	export function browserMotionPlayer(
		doc: MotionDocument,
		elements: MotionElements,
		bindings: MotionBinding[],
		options: MotionOptions,
	): MotionPlayer {
		return new BrowserMotionPlayer(
			new BrowserRuns(doc, elements, bindings, options),
		);
	}

	class ValueParts {
		initial: float64;
		policy: MotionPolicy;
		elements: MotionElements;
		slot: string;
		style: StyleProperty;
		target: MotionTarget | null;
		wake: WakeClock = browserWake();
		element: HTMLElement | null = null;

		constructor(
			initial: float64,
			policy: MotionPolicy,
			elements: MotionElements,
			slot: string,
			style: StyleProperty,
			target: MotionTarget | null,
		) {
			this.initial = initial;
			this.policy = policy;
			this.elements = elements;
			this.slot = slot;
			this.style = style;
			const node = elements.node(slot);
			this.target = target ?? (node !== null && isDomNode(node)
				? elementTarget(node as unknown as HTMLElement, style.name)
				: null);
		}
	}

	struct HandedTiming {
		from: float64;
		to: float64;
		startTime: float64;
	}

	extern function linearEasingProbe(): boolean from
		"(() => { try { document.createElement('div').animate({ opacity: 0 }, { easing: 'linear(0, 1)' }); } catch (e) { return false; } return true; })()";

	let linearEasingSupport: boolean | null = null;

	export function supportsLinearEasing(): boolean {
		if (linearEasingSupport === null) { linearEasingSupport = linearEasingProbe(); }
		return linearEasingSupport as boolean;
	}

	function timingEasing(easing: EasingFunction, durationMs: float64): string | null {
		if (easing === Easing.linear) { return "linear"; }
		return supportsLinearEasing() ? cssLinear(sampleEasing(easing, durationMs)) : null;
	}

	export class ElementValue extends AnimatedValue {
		private parts: ValueParts;
		private animation: Animation | null = null;
		private handedTiming: HandedTiming | null = null;
		private handedStart: float64 = 0;
		private handedEnd: float64 = 0;
		private follower: ClockFollower = {
			live: (): boolean => this.live(),
			follow: (): void => this.keepTime(),
			retake: (): void => this.retake(),
		};
		private lastSpec: AnimationSpec | null = null;
		private observers: int32 = 0;
		private entry: TargetEntry | null;

		constructor(parts: ValueParts) {
			super(parts.initial, parts.wake.clock, parts.policy, parts.target);
			this.parts = parts;
			const target = parts.target;
			this.entry = target === null ? null : entryOf(target);
			super.subscribe((next: float64): void => {
				const element = this.element();
				if (element !== null && this.animation === null) { this.paint(element, next); }
			});
		}

		get handedOver(): boolean {
			return this.animation !== null;
		}

		route(): TrackReport {
			this.parts.wake.flush();
			const reason = this.animation !== null ? "" : this.element() === null
				? "motion: the slot has no browser element"
				: this.parts.style.engine !== EngineClass.Compositor
				? mainThreadReason(this.parts.style)
				: "motion: nothing is handed to WAAPI";
			return {
				slot: this.parts.slot,
				property: this.parts.style.name,
				route: reason === "" ? MotionRoute.EngineFollowing : MotionRoute.Evaluator,
				reason,
			};
		}

		subscribe(callback: (value: float64) => void): () => void {
			const unsubscribe = super.subscribe(callback);
			this.observers += 1;
			this.parts.wake.undefer();
			this.parts.wake.reschedule();
			let subscribed = true;
			return (): void => {
				if (!subscribed) { return; }
				subscribed = false;
				this.observers -= 1;
				unsubscribe();
				this.sleepToEnd();
			};
		}

		get(): float64 {
			this.parts.wake.flush();
			return super.get();
		}

		velocity(): float64 {
			this.parts.wake.flush();
			return super.velocity();
		}

		isAnimating(): boolean {
			this.parts.wake.flush();
			return super.isAnimating();
		}

		animate(
			spec: AnimationSpec,
			onEnd: ((finished: boolean) => void) | null = null,
		): void {
			this.parts.wake.flush();
			const from = super.get();
			const carried = super.velocity();
			const previous = super.isAnimating() ? this.lastSpec : null;
			const handed = this.handedTiming;
			this.lastSpec = spec;
			this.settle(false);
			super.animate(spec, (finished: boolean): void => {
				this.settle(false);
				if (onEnd !== null) { onEnd(finished); }
			});
			const element = this.element();
			if (!super.isAnimating() || element === null) { return; }
			if (this.parts.style.engine !== EngineClass.Compositor) { return; }
			if (spec.kind === AnimationKind.Spring && supportsLinearEasing()) {
				const curve = sampleSpring(
					createSpring(spec.spring, from, spec.to, carried + spec.velocityPerSecond),
				);
				this.handOver(element, {
					from,
					to: spec.to,
					startTime: this.parts.wake.now(),
				}, cssLinear(curve), curve.durationMs);
			} else if (spec.kind === AnimationKind.Timing) {
				const continues = previous !== null && previous.kind === AnimationKind.Timing &&
					previous.to === spec.to;
				const origin = continues ? handed : this.timingOrigin(spec);
				const easing = timingEasing(spec.easing, spec.durationMs);
				if (origin !== null && easing !== null) {
					this.handOver(element, origin, easing, spec.durationMs);
					this.handedTiming = origin;
				}
			}
		}

		private timingOrigin(spec: AnimationSpec): HandedTiming | null {
			const eased = spec.easing(0);
			if (eased === 1) { return null; }
			return {
				from: (super.get() - spec.to * eased) / (1 - eased),
				to: spec.to,
				startTime: this.parts.wake.now(),
			};
		}

		set(value: float64): void {
			this.settle(false);
			super.set(value);
		}

		cancel(): void {
			this.parts.wake.flush();
			this.settle(false);
			super.cancel();
		}

		dispose(): void {
			if (!this.disposed) {
				this.parts.wake.flush();
				this.settle(false);
			}
			super.dispose();
		}

		yieldTarget(): void {
			this.parts.wake.flush();
			this.settle(true);
		}

		settle(commit: boolean): void {
			this.element();
			const animation = this.animation;
			if (animation === null) { return; }
			this.dropHandover();
			animation.pause();
			try {
				if (commit) {
					commitStyles(
						animation,
						this.parts.element as HTMLElement,
						this.parts.style.css,
					);
				}
			} finally {
				animation.cancel();
			}
			if (!commit) { this.paint(this.parts.element as HTMLElement, super.get()); }
		}

		private dropHandover(): Animation | null {
			const animation = this.animation;
			if (animation === null) { return null; }
			this.animation = null;
			this.handedTiming = null;
			this.parts.wake.undefer();
			const entry = this.entry;
			if (entry !== null && entry.holder === this) { entry.holder = null; }
			return animation;
		}

		private element(): HTMLElement | null {
			const parts = this.parts;
			if (this.disposed) { return parts.element; }
			const node = parts.elements.nodeFor(parts.slot, parts.style.name);
			const element = node !== null && isDomNode(node) ? node as unknown as HTMLElement : null;
			if (element === parts.element) { return element; }
			const left = this.dropHandover();
			if (left !== null) { left.cancel(); }
			parts.element = element;
			if (element !== null) { this.paint(element, super.get()); }
			return element;
		}

		private paint(element: HTMLElement, value: float64): void {
			const style = this.parts.style;
			writeStyle(element, style.css, styleValue(style, numberValue(value)));
		}

		private handOver(
			element: HTMLElement,
			origin: HandedTiming,
			easing: string,
			durationMs: float64,
		): void {
			const style = this.parts.style;
			const animation = animateStyle(
				element,
				style.css,
				[0, 1],
				[
					styleValue(style, numberValue(origin.from)),
					styleValue(style, numberValue(origin.to)),
				],
				[easing, "linear"],
				durationMs,
				0,
				1,
				"normal",
				"both",
				null,
				"",
			);
			animation.startTime = origin.startTime;
			this.animation = animation;
			this.handedStart = origin.startTime;
			this.handedEnd = origin.startTime + durationMs;
			const entry = this.entry;
			if (entry !== null) { entry.holder = this; }
			this.sleepToEnd();
			enroll(this.follower);
			if (!frameClockIsWall()) { this.keepTime(); }
		}

		private live(): boolean {
			return this.animation !== null && !this.disposed;
		}

		private keepTime(): void {
			const animation = this.animation;
			if (animation !== null) { holdAt(animation, this.parts.wake.now() - this.handedStart, 1); }
		}

		private retake(): void {
			const animation = this.animation;
			if (animation === null) { return; }
			this.parts.wake.reschedule();
			if (!frameClockIsWall()) {
				this.keepTime();
				return;
			}
			const time = this.parts.wake.now() - this.handedStart;
			if (time < this.handedEnd - this.handedStart) {
				animation.currentTime = time;
				animation.play();
			}
		}

		private sleepToEnd(): void {
			if (this.animation !== null && this.observers === 0) {
				this.parts.wake.defer(this.handedEnd - this.parts.wake.now());
			}
		}
	}

	export function elementValue(
		initial: float64,
		policy: MotionPolicy,
		elements: MotionElements,
		slot: string,
		property: string,
		target: MotionTarget | null = null,
	): AnimatedValue {
		const style = styleProperty(property);
		if (style === null || style.kind !== ValueKind.Number) {
			fail("an animated value has no numeric CSS property " + property);
		}
		return new ElementValue(
			new ValueParts(initial, policy, elements, slot, style, target),
		);
	}
}
