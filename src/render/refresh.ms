import { setTextContent } from "./paragraph";
import { Host, HostNode, NeonNode } from "./hostTypes";
import { Row, place } from "./reconcile";
import { RowHome, regionNode, builtRow } from "./node";
import { Computation, NotReadyError } from "../core/types";
import { disposeChildren, flush, getOwner, isDisposed, resetErrorHalt } from "../core/runtime";
import { runWithOwner } from "../core/owner";
import { createMemo } from "../core/memo";
import { Accessor, Setter, Signal, untrack } from "../core/signal";
import { refreshTypeKey } from "../macros/refresh";
import { onCleanup } from "../core/cleanup";
import { Listeners, Unsubscribe, listeners } from "./voidAreaHandle";
import { hasJsonForm } from "std/typetraits";
import { JsonValue, jsonValueOf } from "std/serialize/json";
import { stringify } from "std/serialize/json/stringify";

export type SigFn = () => string;

type RowList = () => Row[];

export interface RefreshSummary {
	kept: int32;
	rebuilt: int32;
	remounted: int32;
}

export interface RefreshDone {
	scope: string;
	name: string;
	summary: RefreshSummary;
	ms: number;
}

export interface RefreshFailure {
	component: string;
	message: string;
}

// A value a mounted component keeps. Nothing of it is written until it is read: a reader of one value among many, a list of
// thousands beside it, pays for that one.
export class KeptValue {
	key: string;
	// Its JSON as it is when asked, or null when it has none: a function, or a value that holds itself. A reader of one place
	// in a large value walks this tree, because writing the text costs many times what building the tree does.
	tree: () => JsonValue | null;
	private show: () => string;

	constructor(key: string, show: () => string, tree: () => JsonValue | null) {
		this.key = key;
		this.show = show;
		this.tree = tree;
	}

	get value(): string { return this.show(); }

	json(): string | null {
		const tree = this.tree();
		return tree === null ? null : stringify(tree, false);
	}
}

export interface MountedComponent {
	name: string;
	module: string;
	broken: boolean;
	state: KeptValue[];
}

class ComponentSlot<P> {
	body: (props: P) => NeonNode;
	sigFn: SigFn;

	constructor(body: (props: P) => NeonNode, sigFn: SigFn) {
		this.body = body;
		this.sigFn = sigFn;
	}
}

class TemplateSlot<E> {
	fn: (env: E) => NeonNode;
	sigFn: SigFn;

	constructor(fn: (env: E) => NeonNode, sigFn: SigFn) {
		this.fn = fn;
		this.sigFn = sigFn;
	}
}

class StateCell<T> {
	read: () => T;
	value: T;

	constructor(read: () => T, value: T) {
		this.read = read;
		this.value = value;
	}
}

interface SavedState {
	key: string;
	type: string;
	cell: unknown;
	show: () => string;
	tree: () => JsonValue | null;
}

interface Instance {
	render: () => NeonNode;
	sigFn: SigFn;
	type: string;
	saved: SavedState[];
	live: SavedState[];
	captures: (() => void)[];
	broken: boolean;
	key: string;
	keyFile: string;
	host: Host;
	parent: HostNode;
	anchor: HostNode;
	owner: Computation;
	sig: string;
	nextSig: string | null;
	revision: Signal<number>;
}

const compSlots = new Map<string, unknown>();
const tmplSlots = new Map<string, unknown>();
const compInstances = new Map<string, Instance[]>();
const tmplInstances = new Map<string, Instance[]>();
const slotTypes = new Map<string, string>();
const pending = new Map<string, SavedState[][]>();
const moduleSigs = new Map<string, string>();
const exportSigs = new Map<string, string>();
let mounting: Instance | null = null;
const importers = new Map<string, string[]>();
const through = new Map<string, string[]>();

function keyOf(moduleFile: string, id: string): string {
	return moduleFile + "#" + id;
}

function track(instances: Map<string, Instance[]>, inst: Instance): void {
	const list = instances.get(inst.key);
	if (list === undefined) { instances.set(inst.key, [inst]); } else { list.push(inst); }
	runWithOwner(inst.owner, (): number => {
		onCleanup((): void => { untrackInstance(instances, inst); });
		return 0;
	});
}

function untrackInstance(instances: Map<string, Instance[]>, inst: Instance): void {
	const list = instances.get(inst.key);
	if (list === undefined) { return; }
	const at = list.indexOf(inst);
	if (at < 0) { return; }
	list.splice(at, 1);
	if (list.length === 0) { instances.delete(inst.key); }
}

function capture(inst: Instance): void {
	if (inst.broken) { return; }
	for (const read of inst.captures) { read(); }
	inst.saved = inst.live;
	inst.live = [];
	inst.captures = [];
}

function within(owner: Computation, ancestor: Computation): boolean {
	let up = owner.parent;
	while (up !== null) {
		if (up === ancestor) { return true; }
		up = up.parent;
	}
	return false;
}

function documentOrder(inst: Instance, below: Instance[]): Instance[] {
	if (below.length < 2) { return below; }
	const byAnchor = new Map<HostNode, Instance[]>();
	for (const other of below) {
		const at = byAnchor.get(other.anchor);
		if (at === undefined) { byAnchor.set(other.anchor, [other]); } else { at.push(other); }
	}
	const ordered: Instance[] = [];
	const open: HostNode[] = [];
	let node = inst.host.firstChild(inst.parent);
	while (node !== null && ordered.length < below.length) {
		const here = byAnchor.get(node);
		if (here !== undefined) {
			for (const other of here) { ordered.push(other); }
			byAnchor.delete(node);
		}
		const child = inst.host.firstChild(node);
		if (child !== null) {
			open.push(node);
			node = child;
			continue;
		}
		let next = inst.host.nextSibling(node);
		while (next === null && open.length > 0) { next = inst.host.nextSibling(open.pop() as HostNode); }
		node = next;
	}
	for (const other of below) {
		if (byAnchor.has(other.anchor)) { ordered.push(other); }
	}
	return ordered;
}

function stash(inst: Instance): void {
	capture(inst);
	const below: Instance[] = [];
	for (const instances of [compInstances, tmplInstances]) {
		for (const list of instances.values()) {
			for (const other of list) {
				if (other !== inst && within(other.owner, inst.owner)) { below.push(other); }
			}
		}
	}
	for (const other of documentOrder(inst, below)) {
		capture(other);
		let queue = pending.get(other.key);
		if (queue === undefined) {
			queue = [];
			pending.set(other.key, queue);
		}
		queue.push(other.saved);
	}
}

function stashed(key: string): SavedState[] {
	const queue = pending.get(key);
	if (queue === undefined || queue.length === 0) { return []; }
	return queue.shift() as SavedState[];
}

function failure(message: string): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const box = host.createElement("holder");
		host.setStyle(box, { backgroundColor: "#900000", padding: 8 });
		const label = host.createElement("text");
		host.setStyle(label, { color: "#ffff00" });
		setTextContent(host, label, message);
		host.append(box, label);
		place(host, parent, box, before);
	};
}

function rebuild(inst: Instance, sig: string): void {
	stash(inst);
	inst.nextSig = sig;
	flush((): number => { inst.revision.set(inst.revision.peek() + 1); return 0; });
	pending.clear();
}

function instanceView(inst: Instance): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const outer = mounting;
		mounting = inst;
		untrack((): NeonNode => inst.render(), "a component body")(host, parent, before);
		mounting = outer;
		inst.saved = [];
	};
}

// The row is built here, in the compute, so a pending read in the new view is this memo's pending status
// and the Loading keeps what it showed (Solid refresh createProxy, packages/solid/src/refresh/index.ts).
function instanceRows(instances: Map<string, Instance[]>, h: Host, home: RowHome, inst: Instance): Row[] {
	inst.revision.get();
	inst.owner = getOwner() as Computation;
	track(instances, inst);
	const rebuilding = inst.nextSig !== null;
	const kept = inst.saved;
	const outer = mounting;
	inst.live = [];
	inst.captures = [];
	try {
		const row = builtRow(h, home, instanceView(inst));
		if (rebuilding) {
			inst.broken = false;
			inst.sig = inst.nextSig as string;
			inst.nextSig = null;
		}
		return [row];
	} catch (e) {
		mounting = outer;
		if (!rebuilding || e instanceof NotReadyError) { throw e; }
		console.log("refresh: " + inst.key + " did not mount: " + e.message);
		const failureList = failures;
		if (failureList !== null) { failureList.emit({ component: inst.key, message: e.message }); }
		disposeChildren(inst.owner, false);
		track(instances, inst);
		const name = inst.key.substring(inst.key.lastIndexOf("/") + 1).split("|")[0];
		const failed = builtRow(h, home, failure(name + " did not mount: " + e.message));
		inst.saved = kept;
		inst.live = [];
		inst.captures = [];
		inst.broken = true;
		inst.sig = "";
		inst.nextSig = null;
		return [failed];
	}
}

function instanceNode(
	instances: Map<string, Instance[]>,
	moduleFile: string,
	key: string,
	type: string,
	render: () => NeonNode,
	sigFn: SigFn,
): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		regionNode((h: Host, home: RowHome): RowList => {
			const inst: Instance = {
				render: render,
				sigFn: sigFn,
				type: type,
				saved: stashed(key),
				live: [],
				captures: [],
				broken: false,
				key: key,
				keyFile: moduleFile,
				host: host,
				parent: parent,
				anchor: home.before as HostNode,
				owner: getOwner() as Computation,
				sig: sigFn(),
				nextSig: null,
				revision: new Signal<number>(0),
			};
			return createMemo<Row[]>((): Row[] => instanceRows(instances, h, home, inst));
		})(host, parent, before);
	};
}

function collect(instances: Map<string, Instance[]>, moduleFile: string): Instance[] {
	const found: Instance[] = [];
	for (const list of instances.values()) {
		for (const inst of list) {
			if (inst.keyFile === moduleFile) { found.push(inst); }
		}
	}
	return found;
}

interface Found {
	comps: Instance[];
	regions: Instance[];
	forced: string[];
}

interface Due {
	inst: Instance;
	region: boolean;
	depth: int32;
}

function depthOf(owner: Computation): int32 {
	let depth = 0 as int32;
	let up = owner.parent;
	while (up !== null) {
		depth += 1;
		up = up.parent;
	}
	return depth;
}

// Outermost first: what a rebuilt component holds is disposed and made anew with it, so nothing runs twice.
function patch(found: Found): RefreshSummary {
	resetErrorHalt();
	const due: Due[] = [];
	for (const inst of found.comps) { due.push({ inst, region: false, depth: depthOf(inst.owner) }); }
	for (const inst of found.regions) { due.push({ inst, region: true, depth: depthOf(inst.owner) }); }
	due.sort((a: Due, b: Due): number => a.depth - b.depth);
	const summary: RefreshSummary = { kept: 0, rebuilt: 0, remounted: 0 };
	for (const { inst, region } of due) {
		if (isDisposed(inst.owner)) { continue; }
		const sig = inst.sigFn();
		if (sig === inst.sig && found.forced.indexOf(inst.key) < 0) { summary.kept += 1; continue; }
		rebuild(inst, sig);
		if (region) { summary.rebuilt += 1; } else { summary.remounted += 1; }
	}
	return summary;
}

function enclosing(owner: Computation): Instance | null {
	let up = owner.parent;
	while (up !== null) {
		for (const list of compInstances.values()) {
			for (const inst of list) {
				if (inst.owner === up) { return inst; }
			}
		}
		up = up.parent;
	}
	return null;
}

function ownInstances(moduleFile: string, changed: string[]): Found {
	const comps = collect(compInstances, moduleFile);
	const regions = collect(tmplInstances, moduleFile);
	const forced: string[] = [];
	for (const key of changed) { forced.push(key); }
	for (const region of regions) {
		const type = slotTypes.get(region.key);
		if (type === undefined || type === region.type) { continue; }
		const component = enclosing(region.owner);
		if (component !== null && forced.indexOf(component.key) < 0) { forced.push(component.key); }
	}
	return { comps, regions, forced };
}

function componentSlot<P>(
	key: string,
	type: string,
	body: (props: P) => NeonNode,
	sigFn: SigFn,
): ComponentSlot<P> {
	const typed = key + "@" + type;
	const found = compSlots.get(typed);
	if (found !== null) { return found as ComponentSlot<P>; }
	const slot = new ComponentSlot<P>(body, sigFn);
	compSlots.set(typed, slot);
	return slot;
}

function templateSlot<E>(
	key: string,
	type: string,
	fn: (env: E) => NeonNode,
	sigFn: SigFn,
): TemplateSlot<E> {
	const typed = key + "@" + type;
	const found = tmplSlots.get(typed);
	if (found !== null) { return found as TemplateSlot<E>; }
	const slot = new TemplateSlot<E>(fn, sigFn);
	tmplSlots.set(typed, slot);
	return slot;
}

export function refreshComponent<P>(
	moduleFile: string,
	id: string,
	body: (props: P) => NeonNode,
	sigFn: SigFn,
): void {
	const key = keyOf(moduleFile, id);
	const type = refreshTypeKey(body);
	slotTypes.set(key, type);
	const slot = componentSlot<P>(key, type, body, sigFn);
	slot.body = body;
	slot.sigFn = sigFn;
}

export function refreshComponent0(
	moduleFile: string,
	id: string,
	body: () => NeonNode,
	sigFn: SigFn,
): void {
	refreshComponent<boolean>(moduleFile, id, (unused: boolean): NeonNode => body(), sigFn);
}

export function refreshBoundary<P>(
	moduleFile: string,
	id: string,
	body: (props: P) => NeonNode,
	sigFn: SigFn,
	props: P,
): NeonNode {
	const key = keyOf(moduleFile, id);
	const type = refreshTypeKey(body);
	const slot = componentSlot<P>(key, type, body, sigFn);
	const render = (): NeonNode => slot.body(props);
	return instanceNode(compInstances, moduleFile, key, type, render, (): string => slot.sigFn());
}

export function refreshBoundary0(
	moduleFile: string,
	id: string,
	body: () => NeonNode,
	sigFn: SigFn,
): NeonNode {
	return refreshBoundary<boolean>(
		moduleFile,
		id,
		(unused: boolean): NeonNode => body(),
		sigFn,
		false,
	);
}

export function refreshTemplate<P, E>(
	moduleFile: string,
	id: string,
	fn: (env: E) => NeonNode,
	sigFn: SigFn,
	setup: (props: P) => E,
): void {
	const key = keyOf(moduleFile, id);
	const type = refreshTypeKey(fn);
	slotTypes.set(key, type);
	const slot = templateSlot<E>(key, type, fn, sigFn);
	slot.fn = fn;
	slot.sigFn = sigFn;
}

export function refreshTemplate0<E>(
	moduleFile: string,
	id: string,
	fn: (env: E) => NeonNode,
	sigFn: SigFn,
	setup: () => E,
): void {
	const key = keyOf(moduleFile, id);
	const type = refreshTypeKey(fn);
	slotTypes.set(key, type);
	const slot = templateSlot<E>(key, type, fn, sigFn);
	slot.fn = fn;
	slot.sigFn = sigFn;
}

export function refreshRegion<E>(
	moduleFile: string,
	id: string,
	fn: (env: E) => NeonNode,
	sigFn: SigFn,
	env: E,
): NeonNode {
	const key = keyOf(moduleFile, id);
	const type = refreshTypeKey(fn);
	const slot = templateSlot<E>(key, type, fn, sigFn);
	const render = (): NeonNode => slot.fn(env);
	return instanceNode(tmplInstances, moduleFile, key, type, render, (): string => slot.sigFn());
}

function treeOf<T>(value: T): JsonValue | null {
	when (hasJsonForm<T>()) {
		try { return jsonValueOf<T>(value); } catch (e) { return null; }
	} else {
		return null;
	}
}

export function refreshKeep<T>(key: string, read: () => T, write: (value: T) => void): void {
	const inst = mounting;
	if (inst === null) { return; }
	const type = refreshTypeKey(read);
	let nth = 0;
	for (const earlier of inst.live) {
		if (earlier.key === key) { nth += 1; }
	}
	let seen = 0;
	for (const kept of inst.saved) {
		if (kept.key !== key) { continue; }
		if (seen === nth && kept.type === type) {
			runWithOwner(null, (): number => { write((kept.cell as StateCell<T>).value); return 0; });
		}
		seen += 1;
	}
	const cell = new StateCell<T>(read, untrack(read));
	inst.live.push({
		key: key, type: type, cell: cell,
		show: (): string => `${untrack(cell.read)}`,
		tree: (): JsonValue | null => treeOf<T>(untrack(cell.read)),
	});
	inst.captures.push((): void => { cell.value = untrack(cell.read); });
}

export function refreshState<T>(key: string, get: Accessor<T>, set: Setter<T>): void {
	refreshKeep<T>(key, (): T => get(), (value: T): void => { set(value); });
}

let done: Listeners<RefreshDone> | null = null;
let failures: Listeners<RefreshFailure> | null = null;

export function onRefreshDone(fn: (r: RefreshDone) => void): Unsubscribe {
	const list = done ?? listeners<RefreshDone>();
	done = list;
	return list.add(fn);
}

export function onRefreshFailed(fn: (f: RefreshFailure) => void): Unsubscribe {
	const list = failures ?? listeners<RefreshFailure>();
	failures = list;
	return list.add(fn);
}

function reported(scope: string, name: string, started: number, summary: RefreshSummary): RefreshSummary {
	const list = done;
	if (list !== null && summary.rebuilt + summary.remounted > 0) { list.emit({ scope, name, summary, ms: performance.now() - started }); }
	return summary;
}

export function refreshModule(moduleFile: string): RefreshSummary {
	return reported("module", moduleFile, performance.now(), patch(ownInstances(moduleFile, [])));
}

export function refreshModuleEval(
	moduleFile: string,
	moduleSig: string,
	dependents: string[],
): RefreshSummary {
	const started = performance.now();
	const previous = moduleSigs.get(moduleFile);
	moduleSigs.set(moduleFile, moduleSig);
	if (previous === undefined || previous !== moduleSig) { return reported("module", moduleFile, started, patch(ownInstances(moduleFile, []))); }
	const forced: string[] = [];
	for (const id of dependents) { forced.push(keyOf(moduleFile, id)); }
	return reported("module", moduleFile, started, patch(ownInstances(moduleFile, forced)));
}

// A reload runs the after-reload handler of every module, changed or not, as nimhcr does (lib/nimhcr.nim
// recursiveExecuteHandlers); a handler asks whether its own module changed, as nimhcr's hasModuleChanged lets it.
// Only a module whose code changed refreshes its components and remounts the readers of its exports.
// A change confined to component bodies leaves the module's importers mounted, as Solid's patchComponents
// accepts the update at the module (packages/solid/src/refresh/index.ts).
export function refreshAfterReload(
	moduleFile: string,
	moduleSig: string,
	moduleKey: string,
	components: boolean,
	exportsSig: string,
): void {
	if (moduleSigs.get(moduleFile) === moduleSig) { return; }
	moduleSigs.set(moduleFile, moduleSig);
	const seen = exportSigs.get(moduleFile) === exportsSig;
	exportSigs.set(moduleFile, exportsSig);
	if (!components) {
		if (!seen) { refreshDependency(moduleKey); }
		return;
	}
	const started = performance.now();
	const found = ownInstances(moduleFile, []);
	if (!seen) { addReaders(found, moduleKey); }
	reported("module", moduleFile, started, patch(found));
}

export function refreshExportsSeen(moduleFile: string, exportsSig: string): void {
	if (!exportSigs.has(moduleFile)) { exportSigs.set(moduleFile, exportsSig); }
}

export function refreshModuleSeen(moduleFile: string, moduleSig: string): void {
	moduleSigs.set(moduleFile, moduleSig);
}

export function refreshImports(moduleFile: string, imported: string, ids: string[]): void {
	let keys = importers.get(imported);
	if (keys === undefined) {
		keys = [];
		importers.set(imported, keys);
	}
	for (const id of ids) {
		const key = keyOf(moduleFile, id);
		if (keys.indexOf(key) < 0) { keys.push(key); }
	}
}

// A module whose exports read `imported`: a change there reaches this module's readers too, as Vite walks up the
// importers to the ones that accept the update (packages/vite/src/node/server/hmr.ts propagateUpdate).
export function refreshThrough(imported: string, moduleKey: string): void {
	const passes = through.get(imported) ?? [];
	if (passes.indexOf(moduleKey) < 0) { passes.push(moduleKey); }
	through.set(imported, passes);
}

function addReaders(found: Found, changed: string): void {
	const reached: string[] = [changed];
	for (let i = 0; i < reached.length; i += 1) {
		for (const next of through.get(reached[i]) ?? []) { if (reached.indexOf(next) < 0) { reached.push(next); } }
		for (const key of importers.get(reached[i]) ?? []) {
			if (found.forced.indexOf(key) >= 0) { continue; }
			found.forced.push(key);
			for (const inst of compInstances.get(key) ?? []) { if (found.comps.indexOf(inst) < 0) { found.comps.push(inst); } }
			for (const inst of tmplInstances.get(key) ?? []) { if (found.regions.indexOf(inst) < 0) { found.regions.push(inst); } }
		}
	}
}

export function refreshDependency(moduleKey: string): RefreshSummary {
	const started = performance.now();
	const found: Found = { comps: [], regions: [], forced: [] };
	addReaders(found, moduleKey);
	return reported("dependency", moduleKey, started, patch(found));
}

function sourceName(id: string): string {
	const bar = id.indexOf("|");
	return bar < 0 ? id : id.substring(0, bar);
}

export function refreshMounted(): MountedComponent[] {
	const out: MountedComponent[] = [];
	for (const list of compInstances.values()) {
		for (const inst of list) {
			if (isDisposed(inst.owner)) { continue; }
			const state: KeptValue[] = [];
			for (const kept of inst.live) {
				const name = sourceName(kept.key);
				let key = name;
				for (let n = 2; state.some((k: KeptValue): boolean => k.key === key); n += 1) { key = `${name}#${n}`; }
				state.push(new KeptValue(key, kept.show, kept.tree));
			}
			out.push({ name: sourceName(inst.key.substring(inst.keyFile.length + 1)), module: inst.keyFile, broken: inst.broken, state });
		}
	}
	return out;
}

export function refreshReset(): void {
	compSlots.clear();
	tmplSlots.clear();
	compInstances.clear();
	tmplInstances.clear();
	slotTypes.clear();
	pending.clear();
	moduleSigs.clear();
	exportSigs.clear();
	importers.clear();
	through.clear();
}
