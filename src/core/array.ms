import { Computation } from "./types";
import { getOwner, createOwner, disposeNode, disposeChildren } from "./runtime";
import { runWithOwner } from "./owner";
import { createMemo } from "./memo";
import { accessor, Accessor, Signal } from "./signal";

enum MapMode { Identity, Keyed, Position }

class IndexCell {
	pos: number;
	sig: Signal<number> | null;

	constructor(pos: number) {
		this.pos = pos;
		this.sig = null;
	}

	read(): number {
		if (this.sig === null) { this.sig = new Signal<number>(this.pos, null, true); }
		return (this.sig as Signal<number>).get();
	}

	write(next: number): void {
		this.pos = next;
		if (this.sig !== null) { (this.sig as Signal<number>).set(next); }
	}
}

const noIndex: Accessor<number> = accessor((): number => {
	throw new Error("mapArray: this row has no index accessor: a position-keyed row receives its index as a number, and a row emitted as not reading its index never gets one");
});

function disposeAll(nodes: Computation[]): void {
	for (const n of nodes) { disposeNode(n); }
}

export function mapArray<T, U>(
	list: () => T[],
	mapFn: (item: T, index: Accessor<number>) => U,
	fallback: (() => U) | null = null,
	usesIndex: boolean = true,
): Accessor<U[]> {
	return mapRows<U>(rowSide<T, T, U>(
		list,
		false,
		(items: T[]): T[] => items.slice(0, items.length),
		(item: T, pos: number, cell: Signal<T> | null, index: Accessor<number>): U => mapFn(item, index),
	), MapMode.Identity, usesIndex, fallback);
}

export function mapArrayKeyedBy<T, K, U>(
	list: () => T[],
	keyOf: (item: T) => K,
	mapFn: (item: Accessor<T>, index: Accessor<number>) => U,
	fallback: (() => U) | null = null,
	usesIndex: boolean = true,
): Accessor<U[]> {
	return mapRows<U>(rowSide<T, K, U>(
		list,
		true,
		(items: T[]): K[] => {
			const ks: K[] = new Array(items.length);
			for (let j = 0; j < items.length; j += 1) { ks[j] = keyOf(items[j]); }
			return ks;
		},
		(item: T, pos: number, cell: Signal<T> | null, index: Accessor<number>): U => {
			const c = cell as Signal<T>;
			return mapFn(accessor((): T => c.get()), index);
		},
	), MapMode.Keyed, usesIndex, fallback);
}

export function mapArrayByPosition<T, U>(
	list: () => T[],
	mapFn: (item: Accessor<T>, index: number) => U,
	fallback: (() => U) | null = null,
): Accessor<U[]> {
	return mapRows<U>(rowSide<T, number, U>(
		list,
		true,
		(items: T[]): number[] => [],
		(item: T, pos: number, cell: Signal<T> | null, index: Accessor<number>): U => {
			const c = cell as Signal<T>;
			return mapFn(accessor((): T => c.get()), pos);
		},
	), MapMode.Position, false, fallback);
}

const smallMoveMinWindow = 64;
const smallMoveMaxDisplaced: int32 = 32;
const smallMoveCompareBudget: int32 = 256;

let smallMoveCount = 0;

export function smallMoveHits(): number {
	return smallMoveCount;
}

class SmallMove<U> {
	mapped: U[];
	nodes: Computation[];
	leavers: Computation[];

	constructor(mapped: U[], nodes: Computation[], leavers: Computation[]) {
		this.mapped = mapped;
		this.nodes = nodes;
		this.leavers = leavers;
	}
}

interface RowSide<U> {
	load: () => int32;
	readKeys: () => void;
	same: (old: int32, next: int32) => boolean;
	prefix: (limit: int32, hasKeys: boolean) => int32;
	suffix: (start: int32, end: int32, newEnd: int32) => int32;
	twins: (a: int32, b: int32) => boolean;
	pair: (start: int32, end: int32, newEnd: int32) => int32[];
	build: (pos: int32, index: Accessor<number>) => U;
	carry: (from: int32, to: int32) => void;
	write: (pos: int32) => void;
	stage: () => void;
	commit: (cellsToo: boolean) => void;
}

function rowSide<T, K, U>(
	list: () => T[],
	hasCells: boolean,
	keysOf: (items: T[]) => K[],
	make: (item: T, pos: number, cell: Signal<T> | null, index: Accessor<number>) => U,
): RowSide<U> {
	let items: T[] = [];
	let keys: K[] = [];
	let newKeys: K[] = [];
	let cells: Signal<T>[] = [];
	let staged: Signal<T>[] = [];
	return {
		load: (): int32 => { items = list(); return items.length; },
		readKeys: (): void => { newKeys = keysOf(items); },
		same: (old: int32, next: int32): boolean => keys[old] === newKeys[next],
		prefix: (limit: int32, hasKeys: boolean): int32 => {
			let start: int32 = 0;
			while (start < limit && (!hasKeys || keys[start] === newKeys[start])) {
				if (hasCells) { cells[start].set(items[start]); }
				start += 1;
			}
			return start;
		},
		suffix: (start: int32, end: int32, newEnd: int32): int32 => {
			let same: int32 = 0;
			while (end - same >= start && newEnd - same >= start && keys[end - same] === newKeys[newEnd - same]) { same += 1; }
			return same;
		},
		twins: (a: int32, b: int32): boolean => keys[a] === keys[b],
		pair: (start: int32, end: int32, newEnd: int32): int32[] => {
			const to: int32[] = [];
			const at = new Map<K, int32>();
			const after: int32[] = new Array(newEnd + 1);
			for (let j = newEnd; j >= start; j -= 1) {
				const k = newKeys[j];
				after[j] = at.has(k) ? (at.get(k) as int32) : -1;
				at.set(k, j);
			}
			for (let i = start; i <= end; i += 1) {
				const k = keys[i];
				const j = at.has(k) ? (at.get(k) as int32) : -1;
				to.push(j);
				if (j !== -1) { at.set(k, after[j]); }
			}
			return to;
		},
		build: (pos: int32, index: Accessor<number>): U => {
			let cell: Signal<T> | null = null;
			if (hasCells) {
				const c = new Signal<T>(items[pos], null, true);
				staged[pos] = c;
				cell = c;
			}
			return make(items[pos], pos, cell, index);
		},
		carry: (from: int32, to: int32): void => { staged[to] = cells[from]; },
		write: (pos: int32): void => {
			staged[pos].set(items[pos]);
		},
		stage: (): void => { staged = new Array(hasCells ? items.length : 0); },
		commit: (cellsToo: boolean): void => {
			keys = newKeys;
			if (cellsToo) { cells = staged; }
		},
	};
}

function smallMove<U>(
	rows: RowSide<U>,
	oldLen: int32,
	newLen: int32,
	start: int32,
	end: int32,
	newEnd: int32,
	oldMapped: U[],
	oldNodes: Computation[],
): SmallMove<U> | null {
	const mid = start + (((newEnd - start) / 2) as int32);
	const probeHi = Math.min(end, mid + smallMoveMaxDisplaced);
	let at = Math.max(start, mid - smallMoveMaxDisplaced);
	while (at <= probeHi && !rows.same(at, mid)) { at += 1; }
	if (at > probeHi) { return null; }

	const oldEnd = oldLen - 1;
	const lastNew = newLen - 1;
	const srcPos: int32[] = [];
	const dstPos: int32[] = [];
	const runs: int32[] = [];
	let budget: int32 = smallMoveCompareBudget;
	let i: int32 = start;
	let j = start;
	let inRun = false;
	while (i <= oldEnd && j <= lastNew) {
		if (rows.same(i, j)) {
			if (!inRun) {
				runs.push(i);
				runs.push(j);
				runs.push(0);
				inRun = true;
			}
			runs[runs.length - 1] += 1;
			i += 1;
			j += 1;
			continue;
		}
		inRun = false;
		let del: int32 = -1;
		let lim = Math.min(Math.min(smallMoveMaxDisplaced - srcPos.length, oldEnd - i), budget);
		for (let a: int32 = 1; a <= lim; a += 1) {
			if (rows.same(i + a, j)) { del = a; break; }
		}
		budget -= del === -1 ? lim : del;
		let ins: int32 = -1;
		lim = Math.min(Math.min(smallMoveMaxDisplaced - dstPos.length, lastNew - j), budget);
		for (let a: int32 = 1; a <= lim; a += 1) {
			if (rows.same(i, j + a)) { ins = a; break; }
		}
		budget -= ins === -1 ? lim : ins;
		if (del !== -1 && (ins === -1 || del <= ins)) {
			for (let a: int32 = 0; a < del; a += 1) { srcPos.push(i); i += 1; }
			continue;
		}
		if (ins !== -1) {
			for (let a: int32 = 0; a < ins; a += 1) { dstPos.push(j); j += 1; }
			continue;
		}
		if (budget <= 0 || srcPos.length === smallMoveMaxDisplaced || dstPos.length === smallMoveMaxDisplaced) { return null; }
		srcPos.push(i);
		dstPos.push(j);
		i += 1;
		j += 1;
	}
	while (i <= oldEnd) {
		if (srcPos.length === smallMoveMaxDisplaced) { return null; }
		srcPos.push(i);
		i += 1;
	}
	while (j <= lastNew) {
		if (dstPos.length === smallMoveMaxDisplaced) { return null; }
		dstPos.push(j);
		j += 1;
	}

	const consumed: boolean[] = [];
	for (let a: int32 = 0; a < srcPos.length; a += 1) { consumed.push(false); }
	const pairedSrc: int32[] = [];
	for (let b: int32 = 0; b < dstPos.length; b += 1) {
		let found: int32 = -1;
		for (let a: int32 = 0; a < srcPos.length; a += 1) {
			if (!consumed[a] && rows.same(srcPos[a], dstPos[b])) { found = a; break; }
		}
		if (found === -1) { return null; }
		consumed[found] = true;
		pairedSrc.push(found);
	}
	for (let a: int32 = 0; a < srcPos.length; a += 1) {
		for (let r: int32 = 0; r < runs.length; r += 3) {
			const runEnd = runs[r] + runs[r + 2];
			for (let p = runs[r]; p < runEnd; p += 1) {
				if (rows.twins(p, srcPos[a])) { return null; }
			}
		}
	}

	smallMoveCount += 1;
	const mapped = oldMapped.slice(0, newLen);
	const nodes = oldNodes.slice(0, newLen);
	for (let r: int32 = 0; r < runs.length; r += 3) {
		if (runs[r] === runs[r + 1]) { continue; }
		for (let a: int32 = 0; a < runs[r + 2]; a += 1) {
			mapped[runs[r + 1] + a] = oldMapped[runs[r] + a];
			nodes[runs[r + 1] + a] = oldNodes[runs[r] + a];
		}
	}
	for (let b: int32 = 0; b < dstPos.length; b += 1) {
		mapped[dstPos[b]] = oldMapped[srcPos[pairedSrc[b]]];
		nodes[dstPos[b]] = oldNodes[srcPos[pairedSrc[b]]];
	}
	const leavers: Computation[] = [];
	for (let a: int32 = 0; a < srcPos.length; a += 1) {
		if (!consumed[a]) { leavers.push(oldNodes[srcPos[a]]); }
	}
	return new SmallMove<U>(mapped, nodes, leavers);
}

function mapRows<U>(
	rows: RowSide<U>,
	mode: MapMode,
	usesIndex: boolean,
	fallback: (() => U) | null,
): Accessor<U[]> {
	const owner = createOwner();
	const hasKeys = mode !== MapMode.Position;
	const hasCells = mode !== MapMode.Identity;
	const hasIdx = mode !== MapMode.Position && usesIndex;
	let mapped: U[] = [];
	let nodes: Computation[] = [];
	let idxs: IndexCell[] = [];
	let len: int32 = 0;
	let fbNode: Computation | null = null;

	function makeRowInto(
		pos: int32,
		mapStore: U[],
		nodeStore: Computation[],
		idxStore: IndexCell[],
		fresh: Computation[],
	): void {
		const node = createOwner();
		nodeStore[pos] = node;
		fresh.push(node);
		mapStore[pos] = runWithOwner<U>(node, (): U => {
			let index: Accessor<number> = noIndex;
			if (hasIdx) {
				const ic = new IndexCell(pos);
				idxStore[pos] = ic;
				index = accessor((): number => ic.read());
			}
			return rows.build(pos, index);
		});
	}

	function dropFallback(): void {
		if (fbNode !== null) { disposeNode(fbNode as Computation); }
		fbNode = null;
	}

	return createMemo<U[]>((): U[] => {
		owner.parentComputed = getOwner();
		const newLen = rows.load();
		return runWithOwner<U[]>(owner, (): U[] => {
			if (newLen === 0) {
				if (len !== 0) {
					rows.readKeys();
					rows.stage();
					rows.commit(true);
					mapped = [];
					nodes = [];
					idxs = [];
					len = 0;
					disposeChildren(owner, false);
				}
				if (fallback !== null && fbNode === null) {
					const fb = fallback as () => U;
					const node = createOwner();
					let row: U;
					try {
						row = runWithOwner<U>(node, fb);
					} catch (e) {
						disposeNode(node);
						throw e;
					}
					fbNode = node;
					const shown: U[] = [];
					shown.push(row);
					mapped = shown;
				}
				return mapped;
			}

			rows.readKeys();

			if (len === 0) {
				const firstMapped: U[] = new Array(newLen);
				const firstNodes: Computation[] = new Array(newLen);
				rows.stage();
				const firstIdxs: IndexCell[] = new Array(hasIdx ? newLen : 0);
				const fresh: Computation[] = [];
				try {
					for (let j = 0; j < newLen; j += 1) {
						makeRowInto(j, firstMapped, firstNodes, firstIdxs, fresh);
					}
				} catch (e) {
					disposeAll(fresh);
					throw e;
				}
				dropFallback();
				mapped = firstMapped;
				nodes = firstNodes;
				idxs = firstIdxs;
				rows.commit(true);
				len = newLen;
				return mapped;
			}

			const start = rows.prefix(len < newLen ? len : newLen, hasKeys);
			const tail: int32 = hasKeys ? rows.suffix(start, len - 1, newLen - 1) : 0;
			const end = len - 1 - tail;
			const newEnd = newLen - 1 - tail;

			if (start === newLen && len === newLen) {
				rows.commit(false);
				return mapped;
			}

			if (!hasCells && !hasIdx && newLen <= len && end - start > smallMoveMinWindow) {
				const moved = smallMove<U>(rows, len, newLen, start, end, newEnd, mapped, nodes);
				if (moved !== null) {
					const done = moved as SmallMove<U>;
					mapped = done.mapped;
					nodes = done.nodes;
					rows.commit(false);
					len = newLen;
					disposeAll(done.leavers);
					return mapped;
				}
			}

			const dif = newLen - len;
			const temp: U[] = new Array(newLen);
			const tempFilled: boolean[] = new Array(newLen);
			const tempNodes: Computation[] = new Array(newLen);
			rows.stage();
			const tempIdxs: IndexCell[] = new Array(hasIdx ? newLen : 0);
			for (let k = 0; k < newLen; k += 1) { tempFilled[k] = false; }

			const to: int32[] = hasKeys ? rows.pair(start, end, newEnd) : [];

			const removed: Computation[] = [];
			for (let i = start; i <= end; i += 1) {
				const j = hasKeys ? to[i - start] : (-1 as int32);
				if (j !== -1) {
					temp[j] = mapped[i];
					tempFilled[j] = true;
					tempNodes[j] = nodes[i];
					if (hasCells) { rows.carry(i, j); }
					if (hasIdx) { tempIdxs[j] = idxs[i]; }
					continue;
				}
				removed.push(nodes[i]);
			}

			const fresh: Computation[] = [];
			try {
				for (let j = start; j <= newEnd; j += 1) {
					if (tempFilled[j]) { continue; }
					makeRowInto(j, temp, tempNodes, tempIdxs, fresh);
				}
			} catch (e) {
				disposeAll(fresh);
				throw e;
			}

			for (let i = 0; i < start; i += 1) {
				temp[i] = mapped[i];
				tempNodes[i] = nodes[i];
				if (hasCells) { rows.carry(i, i); }
				if (hasIdx) { tempIdxs[i] = idxs[i]; }
			}
			for (let j = start; j <= newEnd; j += 1) {
				if (hasCells) { rows.write(j); }
				if (hasIdx) { tempIdxs[j].write(j); }
			}
			for (let j = newEnd + 1; j < newLen; j += 1) {
				temp[j] = mapped[j - dif];
				tempNodes[j] = nodes[j - dif];
				if (hasCells) {
					rows.carry(j - dif, j);
					rows.write(j);
				}
				if (hasIdx) {
					tempIdxs[j] = idxs[j - dif];
					if (dif !== 0) { tempIdxs[j].write(j); }
				}
			}

			mapped = temp;
			nodes = tempNodes;
			idxs = tempIdxs;
			rows.commit(true);
			len = newLen;
			disposeAll(removed);
			return mapped;
		});
	});
}

export function repeat<U>(
	count: () => number,
	mapFn: (index: number) => U,
	from: (() => number) | null = null,
	fallback: (() => U) | null = null,
): Accessor<U[]> {
	const owner = createOwner();
	let mapped: U[] = [];
	let nodes: Computation[] = [];
	let offset: int32 = 0;
	let len: int32 = 0;
	let fbNode: Computation | null = null;

	function dropFallback(): void {
		if (fbNode !== null) { disposeNode(fbNode as Computation); }
		fbNode = null;
	}

	return createMemo<U[]>((): U[] => {
		owner.parentComputed = getOwner();
		const wanted = count();
		const origin = from === null ? 0 : (from as () => number)();
		if (wanted < 0 || Math.floor(wanted) !== wanted || wanted > 2147483647) {
			throw new Error("Repeat: count must be a non-negative integer below 2^31, got " + wanted.toString());
		}
		if (Math.floor(origin) !== origin || origin < -2147483648 || origin > 2147483647) {
			throw new Error("Repeat: from must be an integer within int32, got " + origin.toString());
		}
		const newLen = wanted as int32;
		const start = origin as int32;
		return runWithOwner<U[]>(owner, (): U[] => {
			if (newLen === 0) {
				if (len !== 0) {
					mapped = [];
					nodes = [];
					len = 0;
					offset = 0;
					disposeChildren(owner, false);
				}
				if (fallback !== null && fbNode === null) {
					const fb = fallback as () => U;
					const node = createOwner();
					let row: U;
					try {
						row = runWithOwner<U>(node, fb);
					} catch (e) {
						disposeNode(node);
						throw e;
					}
					fbNode = node;
					const shown: U[] = [];
					shown.push(row);
					mapped = shown;
				}
				return mapped;
			}

			const to = start + newLen;
			const prevTo = offset + len;
			const keepStart = start > offset ? start : offset;
			const keepEnd = to < prevTo ? to : prevTo;

			const next: U[] = new Array(newLen);
			const nextNodes: Computation[] = new Array(newLen);
			for (let i = keepStart; i < keepEnd; i += 1) {
				next[i - start] = mapped[i - offset];
				nextNodes[i - start] = nodes[i - offset];
			}
			const fresh: Computation[] = [];
			try {
				for (let i = start; i < to; i += 1) {
					if (i >= keepStart && i < keepEnd) { continue; }
					const node = createOwner();
					nextNodes[i - start] = node;
					fresh.push(node);
					next[i - start] = runWithOwner<U>(node, (): U => mapFn(i));
				}
			} catch (e) {
				disposeAll(fresh);
				throw e;
			}

			if (len === 0) {
				dropFallback();
			} else {
				for (let i = offset; i < prevTo; i += 1) {
					if (i < start || i >= to) { disposeNode(nodes[i - offset]); }
				}
			}
			mapped = next;
			nodes = nextNodes;
			offset = start;
			len = newLen;
			return mapped;
		});
	});
}
