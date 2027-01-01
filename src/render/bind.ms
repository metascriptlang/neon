import { createRenderEffect, bindEffect } from "../core/effect";
import { Cleanup } from "../core/types";
import { untrack } from "../core/signal";
import { getOwner, asServer } from "../core/runtime";
when (server) { import { isServer } from "../core/runtime"; }
import { runWithOwner } from "../core/owner";
import { NotReadyError } from "../core/types";
import { Hole, ServerContext, ServerMarks, serverContext, withServerContext } from "../core/serverContext";
import { ClaimMark, Style, StyleValue, setStyleField, emptyStyle, settleClaims, collectFollows, followedMarks } from "./style";
import { Host, HostNode } from "./hostTypes";
import { removeAttr, setAttr } from "./hostAttrs";
import { setStyle, setStyleClassOf, setStylePropOf } from "./hostStyle";

// A dynamic spot re-runs whenever a source signal changes, but a derived expression
// often maps several source values onto the SAME output ("big"/"small", a formatted
// count). Writing it again is a host touch that changes nothing, so the last written
// value is kept and an identical one is dropped.
export function bindText(host: Host, node: HostNode, get: () => string): void {
	when (server) { if (isServer()) { serverText(host, node, get); return; } }
	followText(host, node, get);
}

// A pending read in a text spot leaves a hole when a window is open (a Loading's content or the root pass):
// the writer keeps a marker and the thunk runs again once its source settles. With no window open the read
// throws to the boundary above, which mounts its content again.
function serverText(host: Host, node: HostNode, get: () => string): void {
	let value = "";
	try {
		value = untrack(get);
	} catch (e) {
		const ctx = serverContext();
		if (ctx === null || ctx.holes === null || ctx.marks === null || !(e instanceof NotReadyError)) { throw e; }
		const hole = new Hole(ctx.holeCount.toString(), get, getOwner(), (e as NotReadyError).source);
		ctx.holeCount += 1;
		(ctx.marks as ServerMarks).pend(node, hole);
		(ctx.holes as Hole[]).push(hole);
		return;
	}
	host.setText(node, value);
}

export const HOLES_DONE = 0;
export const HOLES_WAIT = 1;
export const HOLES_FAILED = 2;

// Runs the holes that have no text yet under the owner each spot was made in. A hole that throws anything
// but a pending read gives up the hole channel, so the content is mounted again and the boundary above it catches the error.
export function runHoles(ctx: ServerContext, holes: Hole[]): int32 {
	return asServer((): int32 => withServerContext(ctx, (): int32 => {
		let state = HOLES_DONE;
		for (const h of holes) {
			if (h.value !== null) { continue; }
			try {
				h.value = runWithOwner(h.owner, (): string => untrack(h.get));
			} catch (e) {
				if (!(e instanceof NotReadyError)) { return HOLES_FAILED; }
				h.source = (e as NotReadyError).source;
				state = HOLES_WAIT;
			}
		}
		return state;
	}));
}

function followText(host: Host, node: HostNode, get: () => string): void {
	let prev = "";
	let next = "";
	let bound = false;
	bindEffect((): void => { next = get(); }, (): void => {
		if (bound && next === prev) { return; }
		bound = true;
		prev = next;
		host.setText(node, next);
	});
}

export function writeAttr(host: Host, node: HostNode, name: string, value: string | null): void {
	if (value === null) {
		removeAttr(host, node, name);
	} else {
		setAttr(host, node, name, value);
	}
}

export function bindAttr(host: Host, node: HostNode, name: string, get: () => string | null): void {
	when (server) { if (isServer()) { writeAttr(host, node, name, untrack(get)); return; } }
	followAttr(host, node, name, get);
}

function followAttr(host: Host, node: HostNode, name: string, get: () => string | null): void {
	let prev: string | null = null;
	let next: string | null = null;
	let bound = false;
	bindEffect((): void => { next = get(); }, (): void => {
		if (bound && next === prev) { return; }
		bound = true;
		prev = next;
		writeAttr(host, node, name, next);
	});
}

function writeStyleProp(host: Host, node: HostNode, own: Style, name: string, v: StyleValue): void {
	const setProp = setStylePropOf(host);
	if (setProp !== null) { setProp(node, name, v); return; }
	setStyleField(own, name, v);
	setStyle(host, node, own);
}

export function bindStyleProp(host: Host, node: HostNode, own: Style, name: string, get: () => StyleValue): void {
	when (server) { if (isServer()) { writeStyleProp(host, node, own, name, untrack(get)); return; } }
	followStyleProp(host, node, own, name, get);
}

function followStyleProp(host: Host, node: HostNode, own: Style, name: string, get: () => StyleValue): void {
	let prev: StyleValue = null;
	let bound = false;
	createRenderEffect<StyleValue>(
		(last: StyleValue): StyleValue => get(),
		(v: StyleValue, before: StyleValue): Cleanup | null => {
			if (bound && v === prev) { return null; }
			bound = true;
			prev = v;
			writeStyleProp(host, node, own, name, v);
			return null;
		},
		{ transparent: true },
	);
}

// The live fields of a style, and the plain values that may move with them: one effect reads them all again when any of them
// moves and writes those that changed (Solid's one effect per element, each value held against its last). A field that loads
// again keeps what it last wrote, and one that never landed is left out, so the ones beside it move at once.
export function bindStyleFields(host: Host, node: HostNode, own: Style, names: string[], reads: (() => StyleValue)[]): void {
	when (server) { if (isServer()) { serverStyleFields(host, node, own, names, reads); return; } }
	followStyleFields(host, node, own, names, reads);
}

function serverStyleFields(host: Host, node: HostNode, own: Style, names: string[], reads: (() => StyleValue)[]): void {
	const setProp = setStylePropOf(host);
	for (let i = 0; i < names.length; i += 1) {
		const v = untrack(reads[i]);
		if (setProp !== null) { setProp(node, names[i], v); } else { setStyleField(own, names[i], v); }
	}
	if (setProp === null) { setStyle(host, node, own); }
}

function followStyleFields(host: Host, node: HostNode, own: Style, names: string[], reads: (() => StyleValue)[]): void {
	const setProp = setStylePropOf(host);
	const values: StyleValue[] = [];
	const moved: boolean[] = [];
	for (const name of names) { values.push(null); moved.push(true); }
	const late: int32[] = [];
	let bound = false;
	bindEffect((): void => {
		for (let i = 0; i < reads.length; i += 1) {
			try {
				const v = reads[i]();
				if (bound && v === values[i]) { continue; }
				values[i] = v;
				moved[i] = true;
			} catch (e) {
				if (!(e instanceof NotReadyError)) { throw e; }
				if (!bound) { moved[i] = false; late.push(i); }
			}
		}
		bound = true;
	}, (): void => {
		let whole = false;
		for (let i = 0; i < names.length; i += 1) {
			if (!moved[i]) { continue; }
			moved[i] = false;
			if (setProp !== null) { setProp(node, names[i], values[i]); continue; }
			setStyleField(own, names[i], values[i]);
			whole = true;
		}
		if (whole) { setStyle(host, node, own); }
	});
	for (const i of late) { holdUntilReady(reads[i]); }
}

// The boundary around waits for a first value that is still loading.
function holdUntilReady(read: () => StyleValue): void {
	let ready = false;
	bindEffect((): void => { if (!ready) { read(); ready = true; } }, (): void => {});
}

function noBreakpointTable(s: Style): Style {
	throw new Error("a style carries media blocks but no breakpoint table was loaded: build the table with createBreakpoints from src/render/breakpoints");
}

let mediaResolve: (s: Style) => Style = noBreakpointTable;
let mediaFollow: (host: Host, node: HostNode, s: Style) => void = (host: Host, node: HostNode, s: Style): void => {
	setStyle(host, node, mediaResolve(s));
};

export function installMediaBinding(follow: (host: Host, node: HostNode, s: Style) => void, resolve: (s: Style) => Style): void {
	mediaFollow = follow;
	mediaResolve = resolve;
}

function applyMediaStyle(host: Host, node: HostNode, s: Style): void {
	when (server) { if (isServer()) { setStyle(host, node, mediaResolve(s)); return; } }
	mediaFollow(host, node, s);
}

export function applyStaticStyle(host: Host, node: HostNode, s: Style): void {
	const setCls = setStyleClassOf(host);
	const id = s.cssId;
	if (id !== null && setCls !== null) {
		setCls(node, id as string, s.css === null ? "" : s.css as string);
	} else if (s.media === null) {
		setStyle(host, node, s);
	} else { applyMediaStyle(host, node, s); }
	settleClaims(s);
}

// One effect re-applying the whole style (reactive variant selection, layered
// calls: any style EXPRESSION that reads a signal). Which fields the result
// carries is only known per run, and a field can fall back to an earlier layer
// when deselected, so the effect hands the fresh merge to setStyle each time. A
// field whose live value is a claim with an accessor (motion) is not read
// tracked by the expression: after the merge, one child effect per claim that
// still wins writes just that key through setStyleProp, and dies with the next
// run of this effect. A host without setStyleProp reads everything tracked and
// rewrites the whole style. A sheet entry on a host with a stylesheet goes
// through its class instead, so a rule the inline style would outrank (a
// breakpoint's) still applies; switching between the two channels clears the
// one left behind.
export function bindStyleAll(host: Host, node: HostNode, get: () => Style): void {
	when (server) { if (isServer()) { applyStaticStyle(host, node, untrack(get)); return; } }
	followStyleAll(host, node, get);
}

function followClaim(setProp: (node: HostNode, name: string, value: StyleValue) => void, node: HostNode, mark: ClaimMark): void {
	const field = mark.claim.field;
	const follow = mark.claim.follow as () => StyleValue;
	let written: StyleValue = mark.value;
	createRenderEffect<StyleValue>(
		(last: StyleValue): StyleValue => follow(),
		(v: StyleValue, before: StyleValue): Cleanup | null => {
			if (v === written) { return null; }
			written = v;
			setProp(node, field, v);
			return null;
		},
		{ transparent: true },
	);
}

function followStyleAll(host: Host, node: HostNode, get: () => Style): void {
	const setCls = setStyleClassOf(host);
	const setProp = setStylePropOf(host);
	let classed = false;
	let inlined = false;
	createRenderEffect<Style>(
		(last: Style | null): Style => {
			const s = setProp === null ? get() : collectFollows(get);
			const viaClass = s.cssId !== null && setCls !== null;
			const out = s.media === null || viaClass ? s : mediaResolve(s);
			out.claims = s.claims;
			if (setProp === null) { return out; }
			const marks = followedMarks(out);
			if (viaClass && marks.length > 0) {
				throw new Error("a style that carries a sheet class also carries followed claims, which a class cannot apply per key");
			}
			for (const mark of marks) { followClaim(setProp, node, mark); }
			return out;
		},
		(s: Style, before: Style | null): Cleanup | null => {
			const id = s.cssId;
			if (id !== null && setCls !== null) {
				if (inlined) { setStyle(host, node, emptyStyle()); inlined = false; }
				setCls(node, id as string, s.css === null ? "" : s.css as string);
				classed = true;
				return null;
			}
			if (classed && setCls !== null) { setCls(node, "", ""); classed = false; }
			settleClaims(s);
			setStyle(host, node, s);
			inlined = true;
			return null;
		},
		{ transparent: true },
	);
}

export function setupRef<T>(setup: () => T): T {
	if (getOwner() === null) {
		throw new Error("a ref directive factory ran with no owner, so its onCleanup and effects would never be disposed: mount the element inside render() or a component");
	}
	return untrack(setup);
}

export function applyRef<T>(target: T, fn: (target: T) => void): void {
	when (server) { if (isServer()) { return; } }
	untrack((): void => { fn(target); });
}

export function composeRefs<T>(fns: (((target: T) => void) | null)[]): (target: T) => void {
	return (target: T): void => {
		for (const fn of fns) {
			if (fn !== null) { (fn as (target: T) => void)(target); }
		}
	};
}
