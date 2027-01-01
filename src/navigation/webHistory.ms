import { Signal, untrack } from "../core/signal";
import { flush } from "../core/runtime";
import { createRenderEffect } from "../core/effect";
import { createRoot } from "../core/owner";
import { Cleanup, Dispose } from "../core/types";
import {
	RoutePlan,
	RoutingError,
	QueryParams,
	RoutingParticipant,
} from "./routing";
import { RoutingSession } from "./routingHistory";
import { stateOf, stateText } from "./stateText";
import { WebHistoryItem, WebNavigationError, WebNavigationNode, WebNavigationOwner } from "./webNavigation";

export interface WebHistory {
	participant: RoutingParticipant;
	enable: (session: RoutingSession) => Dispose;
	suppressed: (commit: () => void) => RoutePlan;
	grouped: (change: () => void, visit: boolean) => void;
}

interface HistoryNode {
	key: string;
	path: string;
	parameters: QueryParams;
	children: HistoryNode[];
}

struct KeyNode {
	key: string;
	children: KeyNode[];
}

struct StoredHistory {
	nodes: KeyNode[];
}

interface HistoryMirror {
	change: (removed: int32, added: HistoryNode[][], nodes: HistoryNode[]) => void;
}

interface MirrorEntries {
	counts: int32[];
	signatures: string[];
}

interface MirrorRecord {
	items: WebHistoryItem<string>[];
	counts: int32[];
	signatures: string[];
	child: MirrorRecord | null;
}

function childNavigation(item: WebHistoryItem<string>): WebNavigationNode | null {
	const owner = item.child;
	return owner === null ? null : (owner as WebNavigationOwner).webNavigation;
}

function published(navigation: WebNavigationNode): WebHistoryItem<string>[] {
	const items = navigation.history();
	if (items.length === 0) {
		throw new Error("web history: a navigation published an empty history");
	}
	return items;
}

function nodeOf(item: WebHistoryItem<string>, children: HistoryNode[]): HistoryNode {
	return { key: item.key, path: item.path, parameters: item.parameters, children };
}

function nodeTreeOf(item: WebHistoryItem<string>): HistoryNode {
	const child = childNavigation(item);
	return nodeOf(item, child === null ? [] : nodeHistory(child as WebNavigationNode));
}

function treesOf(items: WebHistoryItem<string>[]): HistoryNode[] {
	const nodes: HistoryNode[] = [];
	for (const item of items) { nodes.push(nodeTreeOf(item)); }
	return nodes;
}

function nodeHistory(navigation: WebNavigationNode): HistoryNode[] {
	return treesOf(published(navigation));
}

function entriesUnder(item: WebHistoryItem<string>): HistoryNode[] {
	const child = childNavigation(item);
	if (child === null) { return [nodeOf(item, [])]; }
	const nodes: HistoryNode[] = [];
	for (const entry of entriesOf(published(child as WebNavigationNode), [])) {
		nodes.push(nodeOf(item, entry));
	}
	return nodes;
}

function entriesOf(items: WebHistoryItem<string>[], previous: HistoryNode[]): HistoryNode[][] {
	const entries: HistoryNode[][] = [];
	const prefix = previous.slice(0);
	for (const item of items) {
		const itemHistory = entriesUnder(item);
		for (const node of itemHistory) {
			const entry = prefix.slice(0);
			entry.push(node);
			entries.push(entry);
		}
		prefix.push(itemHistory[itemHistory.length - 1]);
	}
	return entries;
}

function trimSlashes(path: string): string {
	let trimmed = path;
	while (trimmed.startsWith("/")) { trimmed = trimmed.substring(1, trimmed.length); }
	while (trimmed.endsWith("/")) { trimmed = trimmed.substring(0, trimmed.length - 1); }
	return trimmed;
}

function collectAddress(
	node: HistoryNode,
	segments: string[],
	parameters: QueryParams,
): void {
	if (node.path !== "") { segments.push(trimSlashes(node.path)); }
	for (const name of node.parameters.names) { parameters.delete(name); }
	for (let i = 0; i < node.parameters.names.length; i += 1) {
		parameters.append(node.parameters.names[i], node.parameters.values[i]);
	}
	if (node.children.length > 0) {
		collectAddress(node.children[node.children.length - 1], segments, parameters);
	}
}

function addressOf(nodes: HistoryNode[]): string {
	const segments: string[] = [];
	const parameters = new QueryParams();
	collectAddress(nodes[nodes.length - 1], segments, parameters);
	const path = "/" + segments.join("/");
	return parameters.names.length === 0 ? path : path + "?" + parameters.toString();
}

function encodeHistory(nodes: HistoryNode[]): string {
	const history: StoredHistory = { nodes: keyTreeOf(nodes) };
	return stateText(history);
}

function decodeHistory(state: string): Result<KeyNode[], RoutingError> {
	const stored = stateOf<StoredHistory>(state, { nodes: [{ key: "", children: [] }] });
	if (stored === null || stored.nodes.length === 0) { return Result.err(RoutingError.IncompleteSnapshot); }
	return Result.ok(stored.nodes);
}

function applyKeys(navigation: WebNavigationNode, nodes: KeyNode[]): boolean {
	const keys: string[] = [];
	for (const node of nodes) { keys.push(node.key); }
	const applied = flush((): Result<void, WebNavigationError> => navigation.navigate(keys));
	if (!applied.ok) { return false; }
	const items = published(navigation);
	for (let i = 0; i < items.length; i += 1) {
		const child = childNavigation(items[i]);
		if (child === null) { continue; }
		if (i >= nodes.length) { return false; }
		if (!applyKeys(child as WebNavigationNode, nodes[i].children)) { return false; }
	}
	return true;
}

function keyTreeOf(nodes: HistoryNode[]): KeyNode[] {
	const keys: KeyNode[] = [];
	for (const node of nodes) { keys.push({ key: node.key, children: keyTreeOf(node.children) }); }
	return keys;
}

function allowsTraversal(navigation: WebNavigationNode): boolean {
	const items = published(navigation);
	const child = childNavigation(items[items.length - 1]);
	if (child !== null && !allowsTraversal(child as WebNavigationNode)) { return false; }
	return navigation.onBeforeNavigate();
}

function startsWith(keys: string[], prefix: string[]): boolean {
	if (prefix.length > keys.length) { return false; }
	for (let i = 0; i < prefix.length; i += 1) {
		if (keys[i] !== prefix[i]) { return false; }
	}
	return true;
}

function sameParameters(a: QueryParams, b: QueryParams): boolean {
	return a.toString() === b.toString();
}

function sameItems(a: WebHistoryItem<string>[], b: WebHistoryItem<string>[]): boolean {
	if (a.length !== b.length) { return false; }
	for (let i = 0; i < a.length; i += 1) {
		if (a[i].key !== b[i].key || a[i].path !== b[i].path || a[i].child !== b[i].child ||
			!sameParameters(a[i].parameters, b[i].parameters)) {
			return false;
		}
	}
	return true;
}

function entrySignatures(items: WebHistoryItem<string>[]): MirrorEntries {
	return untrack((): MirrorEntries => {
		const counts: int32[] = [];
		const signatures: string[] = [];
		for (const item of items) {
			const nodes = entriesUnder(item);
			counts.push(nodes.length as int32);
			for (const node of nodes) { signatures.push(encodeHistory([node])); }
		}
		return { counts, signatures };
	});
}

function recordLevel(navigation: WebNavigationNode): MirrorRecord {
	const items = published(navigation);
	const entries = entrySignatures(items);
	const child = childNavigation(items[items.length - 1]);
	return {
		items,
		counts: entries.counts,
		signatures: entries.signatures,
		child: child === null ? null : recordLevel(child as WebNavigationNode),
	};
}

function mirrorChange(
	items: WebHistoryItem<string>[],
	previous: MirrorRecord,
	mirror: HistoryMirror,
): void {
	const entries = entrySignatures(items);
	const oldSignatures = previous.signatures;
	let kept: int32 = 0;
	while (
		kept < entries.signatures.length && kept < oldSignatures.length &&
		entries.signatures[kept] === oldSignatures[kept]
	) {
		kept += 1;
	}
	let first: int32 = 0;
	let skipped = kept;
	while (first < items.length && skipped >= entries.counts[first]) {
		skipped -= entries.counts[first];
		first += 1;
	}
	const added = entriesOf(items.slice(first), treesOf(items.slice(0, first))).slice(skipped);
	mirror.change(oldSignatures.length - kept, added, treesOf(items));
}

function nestedMirror(
	mirror: HistoryMirror,
	inactive: HistoryNode[],
	active: WebHistoryItem<string>,
): HistoryMirror {
	const wrap = (children: HistoryNode[]): HistoryNode[] => {
		const nodes = inactive.slice(0);
		nodes.push(nodeOf(active, children));
		return nodes;
	};
	return {
		change: (removed: int32, added: HistoryNode[][], children: HistoryNode[]): void => {
			const wrapped: HistoryNode[][] = [];
			for (const entry of added) { wrapped.push(wrap(entry)); }
			mirror.change(removed, wrapped, wrap(children));
		},
	};
}

function mirrorLevel(
	navigation: WebNavigationNode,
	previous: MirrorRecord,
	mirror: HistoryMirror,
): MirrorRecord {
	const items = published(navigation);
	if (!sameItems(items, previous.items)) {
		untrack((): void => mirrorChange(items, previous, mirror));
		return recordLevel(navigation);
	}
	const active = items[items.length - 1];
	const child = childNavigation(active);
	const previousChild = previous.child;
	if (child === null || previousChild === null) { return previous; }
	const inactive = untrack((): HistoryNode[] => treesOf(items.slice(0, items.length - 1)));
	const next = mirrorLevel(
		child as WebNavigationNode,
		previousChild as MirrorRecord,
		nestedMirror(mirror, inactive, active),
	);
	return next === previousChild ? previous : recordLevel(navigation);
}

function goBack(session: RoutingSession, count: int32, landed: () => void): void {
	if (!session.go(-count, landed)) {
		throw new Error("web history: the history cannot go back " + count.toString() + " entries");
	}
}

function sessionMirror(
	session: RoutingSession,
	write: (nodes: HistoryNode[], replace: boolean) => void,
	visiting: () => boolean,
): HistoryMirror {
	const writeAll = (added: HistoryNode[][]): void => {
		write(added[0], true);
		for (let i = 1; i < added.length; i += 1) { write(added[i], false); }
	};
	return {
		change: (removed: int32, added: HistoryNode[][], nodes: HistoryNode[]): void => {
			if (removed === 0) {
				if (added.length === 0) { write(nodes, !visiting()); return; }
				for (const entry of added) { write(entry, false); }
				return;
			}
			const current = session.index();
			if (added.length === 0) {
				const popCount = removed < current ? removed : current;
				if (popCount <= 0) { write(nodes, true); return; }
				goBack(session, popCount, (): void => {
					if (popCount < removed) { write(nodes, true); }
				});
				return;
			}
			const rewind = removed - 1 < current ? removed - 1 : current;
			if (rewind <= 0) { writeAll(added); return; }
			goBack(session, rewind, (): void => writeAll(added));
		},
	};
}

// What a browser entry keeps beside its address, and how the entries follow it.
export interface HistorySource {
	track: () => void;
	address: () => string;
	capture: () => string;
	allowsTraversal: () => boolean;
	// Puts back what `state` holds, or is null when it holds nothing to put back.
	restore: (state: string) => (() => boolean) | null;
	// Brings the entries to what changed since the last call, or only takes note of where things stand.
	follow: (session: RoutingSession, sync: (replace: boolean) => void, visiting: () => boolean) => (onlyNote: boolean) => void;
}

// The keys of every level, so an entry brings back the screens a Stack or Tabs keeps under the one shown.
export function keyedSource(navigation: WebNavigationNode): HistorySource {
	let pending: HistoryNode[] | null = null;
	const current = (): HistoryNode[] => {
		return pending === null ? nodeHistory(navigation) : pending as HistoryNode[];
	};
	return {
		track: (): void => { recordLevel(navigation); },
		address: (): string => addressOf(current()),
		capture: (): string => encodeHistory(current()),
		allowsTraversal: (): boolean => allowsTraversal(navigation),
		restore: (state: string): (() => boolean) | null => {
			const stored = decodeHistory(state);
			if (!stored.ok) { return null; }
			const nodes = stored.value;
			return (): boolean => {
				const live = keyTreeOf(nodeHistory(navigation));
				if (applyKeys(navigation, nodes)) { return true; }
				if (!applyKeys(navigation, live)) {
					throw new Error("web history: the live keys do not apply again");
				}
				return false;
			};
		},
		follow: (session: RoutingSession, sync: (replace: boolean) => void, visiting: () => boolean): (onlyNote: boolean) => void => {
			const mirror = sessionMirror(session, (nodes: HistoryNode[], replace: boolean): void => {
				pending = nodes;
				try { sync(replace); } finally { pending = null; }
			}, visiting);
			let record: MirrorRecord | null = null;
			return (onlyNote: boolean): void => {
				record = onlyNote || record === null
					? recordLevel(navigation)
					: mirrorLevel(navigation, record as MirrorRecord, mirror);
			};
		},
	};
}

// The address alone, as solid-router's entries: nothing is kept under the page shown, so the address says everything.
export function addressSource(address: () => string, page: () => string): HistorySource {
	return {
		track: (): void => { page(); },
		address,
		capture: (): string => "",
		allowsTraversal: (): boolean => true,
		restore: (state: string): (() => boolean) | null => null,
		follow: (session: RoutingSession, sync: (replace: boolean) => void, visiting: () => boolean): (onlyNote: boolean) => void => {
			let last = "";
			return (onlyNote: boolean): void => {
				const now = untrack(page);
				if (!onlyNote && now !== last) { sync(!visiting()); }
				last = now;
			};
		},
	};
}

export function createWebHistory(
	scope: string,
	navigation: WebNavigationNode,
	resolve: (address: string | null) => Result<RoutePlan, RoutingError>,
): WebHistory {
	return historyOf(scope, keyedSource(navigation), resolve);
}

export function historyOf(
	scope: string,
	source: HistorySource,
	resolve: (address: string | null) => Result<RoutePlan, RoutingError>,
): WebHistory {
	const applied = new Signal<int32>(0, null, true);
	let reported = false;
	let applying = false;
	let holding = false;
	let visit: boolean | null = null;
	const released = new Signal<int32>(0, null, true);
	const grouped = (change: () => void, visiting: boolean): void => {
		if (visit === null) { visit = visiting; }
		const outer = holding;
		holding = true;
		try {
			flush(change);
		} finally {
			holding = outer;
		}
		if (!outer) { released.set(released.peek() + 1); }
	};
	const suppressed = (commit: () => void): RoutePlan => ({
		commit: (): void => flush((): void => {
			const outer = applying;
			applying = true;
			try {
				commit();
			} finally {
				applying = outer;
			}
			applied.set(applied.peek() + 1);
		}),
	});
	return {
		participant: {
			scope,
			prepare: (address: string | null): Result<RoutePlan, RoutingError> => {
				const plan = try resolve(address);
				return Result.ok(suppressed(plan.commit));
			},
			address: (): Result<string | null, RoutingError> => {
				reported = true;
				const address: string | null = source.address();
				return Result.ok(address);
			},
			capture: source.capture,
			restore: (state: string, address: string | null): Result<RoutePlan, RoutingError> => {
				const putBack = source.restore(state);
				if (putBack === null && address === null) { return Result.err(RoutingError.IncompleteSnapshot); }
				if (!source.allowsTraversal()) { return Result.err(RoutingError.Refused); }
				if (putBack === null) {
					const plan = try resolve(address);
					return Result.ok(suppressed(plan.commit));
				}
				return Result.ok(suppressed((): void => {
					if ((putBack as () => boolean)()) { return; }
					if (address === null) {
						throw new Error("web history: unusable stored keys have no address");
					}
					const plan = resolve(address);
					if (!plan.ok) {
						throw new Error(
							"web history: stored keys that do not apply fall back to an address " +
							"that does not resolve: " + plan.error.toString(),
						);
					}
					plan.value.commit();
				}));
			},
		},
		enable: (session: RoutingSession): Dispose => {
			const sync = (replace: boolean): void => {
				reported = false;
				const written = session.sync(replace);
				if (!written.ok) {
					throw new Error("web history: the address does not encode: " +
						written.error.toString());
				}
				if (!reported) {
					throw new Error("web history: the session's registry does not hold scope " + scope);
				}
			};
			const follow = source.follow(session, sync, (): boolean => visit === true);
			sync(true);
			let noted = false;
			let seen: int32 = 0;
			return createRoot((dispose: Dispose): Dispose => {
				createRenderEffect<int32>(
					(prev: int32 | null): int32 => {
						source.track();
						released.get();
						return applied.get();
					},
					(epoch: int32, prev: int32 | null): Cleanup | null => {
						if (holding) { return null; }
						follow(!noted || applying || epoch !== seen);
						noted = true;
						seen = epoch;
						visit = null;
						return null;
					},
				);
				return dispose;
			});
		},
		suppressed,
		grouped,
	};
}
