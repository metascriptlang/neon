import { Accessor, Signal, accessor, createSignal, untrack } from "../core/signal";
import { flush } from "../core/runtime";
import { createRenderEffect } from "../core/effect";
import { Cleanup, Computation } from "../core/types";
import { onCleanup } from "../core/cleanup";
import { createRoot, runWithOwner } from "../core/owner";
import { getOwner } from "../core/runtime";
import { mapArray } from "../core/array";
import { element } from "../macros/ui/element";
import { Show } from "../macros/ui/flow";
import { NeonNode, RowHome, regionNode, regionHome, builtRow, stageRow, settleStaged } from "../render/node";
import { Row, makeRow, moveRow, reconcileArrays, topRegion, firstMounted } from "../render/reconcile";
import { regionAnchor, sealRegion } from "../render/claim";
import { NeonEvent } from "../render/event";
import { Host, HostNode } from "../render/hostTypes";
import { Style, mergeStyle } from "../render/style";
import {
	KeyboardDismissMode,
	KeyboardShouldPersistTaps,
	MaintainVisibleContentPosition,
	ScrollView,
	ScrollViewHandle,
	ScrollViewProps,
	View,
} from "./primitives";
import { CellMetrics, CellRange, WindowScroll, computeWindowedRenderLimits, shouldRenderWithPriority } from "./list/virtualizeUtils";
import { CellRenderMask } from "./list/cellRenderMask";
import { CellSource, LayoutBox, ListMetricsAggregator, ListOrientation } from "./list/listMetrics";
import { stickyTranslation } from "./list/sticky";
import { TimerHandle } from "./timerHandle";
import {
	ViewabilityConfig,
	ViewabilityConfigCallbackPair,
	ViewabilityHelper,
	ViewabilityInfo,
	ViewToken,
} from "./list/viewability";

export { ViewabilityConfig, ViewabilityConfigCallbackPair, ViewabilityInfo, ViewToken } from "./list/viewability";

export interface ListRenderItemInfo<T> {
	item: T;
	index: Accessor<number>;
}

export interface ItemLayout {
	length: number;
	offset: number;
	index: number;
}

export interface EndReachedInfo {
	distanceFromEnd: number;
}

export interface StartReachedInfo {
	distanceFromStart: number;
}

export interface ScrollToIndexFailedInfo {
	index: number;
	highestMeasuredFrameIndex: number;
	averageItemLength: number;
}

export interface ScrollToIndexOptions {
	index: number;
	animated?: boolean | null;
	viewPosition?: number | null;
	viewOffset?: number | null;
}

export interface ScrollToOffsetOptions {
	offset: number;
	animated?: boolean | null;
}

export interface ScrollToItemOptions<T> {
	item: T;
	animated?: boolean | null;
	viewPosition?: number | null;
	viewOffset?: number | null;
}

export interface ScrollToEndOptions {
	animated?: boolean | null;
}

type KeptPosition = Accessor<MaintainVisibleContentPosition>;

// RN VirtualizedList._maybeCallOnEdgeReached: 2 px without onEndReachedThreshold, distances under 0.001 read 0.
const DEFAULT_THRESHOLD_PX = 2;
const ON_EDGE_REACHED_EPSILON = 0.001;


class ListCell {
	index: number = -1;
	setIndex: (index: number) => void;
	setSize: (size: number) => void;
	make: (scheduleUpdate: () => void) => NeonNode;

	constructor(setIndex: (index: number) => void, setSize: (size: number) => void, make: (scheduleUpdate: () => void) => NeonNode) {
		this.setIndex = setIndex;
		this.setSize = setSize;
		this.make = make;
	}
}

class GridItem {
	row: Row;
	dispose: () => void;
	setIndex: (index: number) => void;
	rowIndex: int32;
	container: HostNode | null = null;

	constructor(row: Row, dispose: () => void, setIndex: (index: number) => void, rowIndex: int32) {
		this.row = row;
		this.dispose = dispose;
		this.setIndex = setIndex;
		this.rowIndex = rowIndex;
	}

	movable(): boolean {
		return this.row.start === null || this.row.start === this.row.end;
	}
}

interface ViewabilityTuple<T> {
	helper: ViewabilityHelper<T>;
	onViewableItemsChanged: (info: ViewabilityInfo<T>) => void;
}

class StickyState {
	offset: Signal<number> = new Signal<number>(0);
	viewport: Signal<number> = new Signal<number>(0);
	layoutVersion: Signal<int32> = new Signal<int32>(0);
	indicesVersion: Signal<int32> = new Signal<int32>(0, null, true);
	header: CellMetrics | null = null;
}


export class FlatListHandle<T> {
	private scroll: ScrollViewHandle;
	private frameOf: (index: number) => CellMetrics;
	private offsetOf: (index: number) => number;
	private count: () => number;
	private viewport: () => number;
	private horizontal: () => boolean;
	private unmeasured: (index: number) => boolean;
	private footerLength: () => number;
	private interaction: () => void;
	private indexOfItem: (item: T) => number;

	constructor(scroll: ScrollViewHandle, frameOf: (index: number) => CellMetrics, offsetOf: (index: number) => number, count: () => number, viewport: () => number, horizontal: () => boolean, unmeasured: (index: number) => boolean, footerLength: () => number, interaction: () => void, indexOfItem: (item: T) => number) {
		this.scroll = scroll;
		this.frameOf = frameOf;
		this.offsetOf = offsetOf;
		this.count = count;
		this.viewport = viewport;
		this.horizontal = horizontal;
		this.unmeasured = unmeasured;
		this.footerLength = footerLength;
		this.interaction = interaction;
		this.indexOfItem = indexOfItem;
	}

	private moveTo(offset: number, animated: boolean): void {
		const horizontal = this.horizontal();
		this.scroll.scrollTo({ x: horizontal ? offset : 0, y: horizontal ? 0 : offset, animated });
	}

	scrollToOffset(options: ScrollToOffsetOptions): void {
		const { offset, animated = true } = options;
		this.moveTo(offset, animated);
	}

	scrollToIndex(options: ScrollToIndexOptions): void {
		const { index, animated = true, viewPosition = 0, viewOffset = 0 } = options;
		const n = this.count();
		if (index < 0) { throw new Error(`scrollToIndex out of range: requested index ${index} but minimum is 0`); }
		if (n < 1) { throw new Error(`scrollToIndex out of range: item length ${n} but minimum is 1`); }
		if (index >= n) { throw new Error(`scrollToIndex out of range: requested index ${index} is out of 0 to ${n - 1}`); }
		if (this.unmeasured(index)) { return; }
		const frame = this.frameOf(Math.floor(index));
		const offset = Math.max(0, this.offsetOf(index) - viewPosition * (this.viewport() - frame.length)) - viewOffset;
		this.moveTo(offset, animated);
	}

	scrollToItem(params: ScrollToItemOptions<T>): void {
		const { animated = true, viewPosition = 0, viewOffset = 0 } = params;
		const index = this.indexOfItem(params.item);
		if (index < 0) { return; }
		this.scrollToIndex({ index, animated, viewPosition, viewOffset });
	}

	recordInteraction(): void {
		this.interaction();
	}

	cellLength(index: number): number {
		return this.frameOf(Math.floor(index)).length;
	}

	scrollToEnd(options: ScrollToEndOptions): void {
		const { animated = true } = options;
		const n = this.count();
		if (n === 0) { return; }
		const frame = this.frameOf(n - 1);
		this.moveTo(Math.max(0, frame.offset + frame.length + this.footerLength() - this.viewport()), animated);
	}
}

export function VirtualizedList<T, D>(props: {
	data: Accessor<D>;
	getItem: (data: D, index: number) => T;
	getItemCount: (data: D) => number;
	renderItem?: ((info: ListRenderItemInfo<T>) => NeonNode) | null;
	ListItemComponent?: ((info: ListRenderItemInfo<T>) => NeonNode) | null;
	disableVirtualization?: Accessor<boolean> | null;
	getItemLayout?: ((data: D, index: number) => ItemLayout) | null;
	ListHeaderComponent?: NeonNode | null;
	ListFooterComponent?: NeonNode | null;
	ListEmptyComponent?: NeonNode | null;
	ItemSeparatorComponent?: NeonNode | null;
	ListHeaderComponentStyle?: Accessor<Style> | null;
	ListFooterComponentStyle?: Accessor<Style> | null;
	initialNumToRender?: Accessor<number> | null;
	initialScrollIndex?: Accessor<number> | null;
	onScrollToIndexFailed?: ((info: ScrollToIndexFailedInfo) => void) | null;
	maxToRenderPerBatch?: Accessor<number> | null;
	updateCellsBatchingPeriod?: Accessor<number> | null;
	windowSize?: Accessor<number> | null;
	onEndReached?: ((info: EndReachedInfo) => void) | null;
	onEndReachedThreshold?: Accessor<number> | null;
	onStartReached?: ((info: StartReachedInfo) => void) | null;
	onStartReachedThreshold?: Accessor<number> | null;
	onScroll?: ((e: NeonEvent) => void) | null;
	onLayout?: ((e: NeonEvent) => void) | null;
	scrollEventThrottle?: Accessor<number> | null;
	horizontal?: Accessor<boolean> | null;
	inverted?: Accessor<boolean> | null;
	stickyHeaderIndices?: Accessor<int32[]> | null;
	invertStickyHeaders?: Accessor<boolean> | null;
	scrollEnabled?: Accessor<boolean> | null;
	showsHorizontalScrollIndicator?: Accessor<boolean> | null;
	showsVerticalScrollIndicator?: Accessor<boolean> | null;
	pagingEnabled?: Accessor<boolean> | null;
	keyboardDismissMode?: Accessor<KeyboardDismissMode> | null;
	keyboardShouldPersistTaps?: Accessor<KeyboardShouldPersistTaps> | null;
	onViewableItemsChanged?: ((info: ViewabilityInfo<T>) => void) | null;
	viewabilityConfig?: Accessor<ViewabilityConfig> | null;
	viewabilityConfigCallbackPairs?: Accessor<ViewabilityConfigCallbackPair<T>[]> | null;
	onScrollBeginDrag?: ((e: NeonEvent) => void) | null;
	onScrollEndDrag?: ((e: NeonEvent) => void) | null;
	onMomentumScrollBegin?: ((e: NeonEvent) => void) | null;
	onMomentumScrollEnd?: ((e: NeonEvent) => void) | null;
	onRefresh?: (() => void) | null;
	refreshing?: Accessor<boolean> | null;
	maintainVisibleContentPosition?: Accessor<MaintainVisibleContentPosition> | null;
	refreshControl?: NeonNode | null;
	onContentSizeChange?: ((width: number, height: number) => void) | null;
	style?: Accessor<Style> | null;
	contentContainerStyle?: Accessor<Style> | null;
	ref?: ((handle: FlatListHandle<T>) => void) | null;
}): NeonNode {
	return listEngine<T, D>(props, "VirtualizedList", null, null);
}

// The engine is compiled once per item type, so the ScrollView written out with every prop a list passes on stands here once.
function listScroller(props: ScrollViewProps): NeonNode {
	const {
		horizontal, style, contentContainerStyle, scrollEventThrottle, onScroll, onLayout, onContentSizeChange, ref, scrollEnabled,
		showsHorizontalScrollIndicator, showsVerticalScrollIndicator, pagingEnabled, keyboardDismissMode, keyboardShouldPersistTaps, onScrollBeginDrag,
		onScrollEndDrag, onMomentumScrollBegin, onMomentumScrollEnd, onRefresh, refreshing, refreshControl, maintainVisibleContentPosition, children,
	} = props;
	return element(<ScrollView horizontal={horizontal} style={style} contentContainerStyle={contentContainerStyle} scrollEventThrottle={scrollEventThrottle} onScroll={onScroll}
		onLayout={onLayout} onContentSizeChange={onContentSizeChange} ref={ref} scrollEnabled={scrollEnabled}
		showsHorizontalScrollIndicator={showsHorizontalScrollIndicator} showsVerticalScrollIndicator={showsVerticalScrollIndicator}
		pagingEnabled={pagingEnabled} keyboardDismissMode={keyboardDismissMode} keyboardShouldPersistTaps={keyboardShouldPersistTaps}
		onScrollBeginDrag={onScrollBeginDrag} onScrollEndDrag={onScrollEndDrag} onMomentumScrollBegin={onMomentumScrollBegin}
		onMomentumScrollEnd={onMomentumScrollEnd} onRefresh={onRefresh} refreshing={refreshing} refreshControl={refreshControl}
		maintainVisibleContentPosition={maintainVisibleContentPosition}>{children}</ScrollView>);
}

export function listEngine<T, D>(props: {
	data: Accessor<D>;
	getItem: (data: D, index: number) => T;
	getItemCount: (data: D) => number;
	renderItem?: ((info: ListRenderItemInfo<T>) => NeonNode) | null;
	ListItemComponent?: ((info: ListRenderItemInfo<T>) => NeonNode) | null;
	disableVirtualization?: Accessor<boolean> | null;
	getItemLayout?: ((data: D, index: number) => ItemLayout) | null;
	ListHeaderComponent?: NeonNode | null;
	ListFooterComponent?: NeonNode | null;
	ListEmptyComponent?: NeonNode | null;
	ItemSeparatorComponent?: NeonNode | null;
	ListHeaderComponentStyle?: Accessor<Style> | null;
	ListFooterComponentStyle?: Accessor<Style> | null;
	initialNumToRender?: Accessor<number> | null;
	initialScrollIndex?: Accessor<number> | null;
	onScrollToIndexFailed?: ((info: ScrollToIndexFailedInfo) => void) | null;
	maxToRenderPerBatch?: Accessor<number> | null;
	updateCellsBatchingPeriod?: Accessor<number> | null;
	windowSize?: Accessor<number> | null;
	onEndReached?: ((info: EndReachedInfo) => void) | null;
	onEndReachedThreshold?: Accessor<number> | null;
	onStartReached?: ((info: StartReachedInfo) => void) | null;
	onStartReachedThreshold?: Accessor<number> | null;
	onScroll?: ((e: NeonEvent) => void) | null;
	onLayout?: ((e: NeonEvent) => void) | null;
	scrollEventThrottle?: Accessor<number> | null;
	horizontal?: Accessor<boolean> | null;
	inverted?: Accessor<boolean> | null;
	stickyHeaderIndices?: Accessor<int32[]> | null;
	invertStickyHeaders?: Accessor<boolean> | null;
	scrollEnabled?: Accessor<boolean> | null;
	showsHorizontalScrollIndicator?: Accessor<boolean> | null;
	showsVerticalScrollIndicator?: Accessor<boolean> | null;
	pagingEnabled?: Accessor<boolean> | null;
	keyboardDismissMode?: Accessor<KeyboardDismissMode> | null;
	keyboardShouldPersistTaps?: Accessor<KeyboardShouldPersistTaps> | null;
	onViewableItemsChanged?: ((info: ViewabilityInfo<T>) => void) | null;
	viewabilityConfig?: Accessor<ViewabilityConfig> | null;
	viewabilityConfigCallbackPairs?: Accessor<ViewabilityConfigCallbackPair<T>[]> | null;
	onScrollBeginDrag?: ((e: NeonEvent) => void) | null;
	onScrollEndDrag?: ((e: NeonEvent) => void) | null;
	onMomentumScrollBegin?: ((e: NeonEvent) => void) | null;
	onMomentumScrollEnd?: ((e: NeonEvent) => void) | null;
	onRefresh?: (() => void) | null;
	refreshing?: Accessor<boolean> | null;
	maintainVisibleContentPosition?: Accessor<MaintainVisibleContentPosition> | null;
	refreshControl?: NeonNode | null;
	onContentSizeChange?: ((width: number, height: number) => void) | null;
	style?: Accessor<Style> | null;
	contentContainerStyle?: Accessor<Style> | null;
	ref?: ((handle: FlatListHandle<T>) => void) | null;
}, who: string, columnsProp: Accessor<number> | null, columnWrapperStyle: Accessor<Style> | null): NeonNode {
	const getItemLayout = props.getItemLayout;
	const data = props.data;
	const itemComponent = props.ListItemComponent;
	const renderProp = props.renderItem;
	if (itemComponent === null && renderProp === null) {
		throw new Error(`${who}: Either ListItemComponent or renderItem props are required but none were found.`);
	}
	if (itemComponent !== null && renderProp !== null) {
		console.warn(`${who}: Both ListItemComponent and renderItem props are present. ListItemComponent will take precedence over renderItem.`);
	}
	const renderItem = (itemComponent !== null ? itemComponent : renderProp) as (info: ListRenderItemInfo<T>) => NeonNode;
	const virtualizationDisabled = (): boolean => props.disableVirtualization !== null && (props.disableVirtualization as Accessor<boolean>)();
	const initialProp = props.initialNumToRender;
	const initialIndexProp = props.initialScrollIndex;
	const batchProp = props.maxToRenderPerBatch;
	const periodProp = props.updateCellsBatchingPeriod;
	const windowProp = props.windowSize;
	const thresholdProp = props.onEndReachedThreshold;
	const endReached = props.onEndReached;
	const userScroll = props.onScroll;
	const userLayout = props.onLayout;
	const userRef = props.ref;
	const horizontal = props.horizontal;
	const isHorizontal = (): boolean => horizontal !== null && horizontal();
	const orientation = (): ListOrientation => ({ horizontal: isHorizontal(), rtl: false });
	const isInverted = (): boolean => props.inverted !== null && (props.inverted as Accessor<boolean>)();
	const inversionStyle = (): Style => ({ transform: isInverted() ? (isHorizontal() ? "scaleX(-1)" : "scaleY(-1)") : null });
	const slotStyle = (user: Accessor<Style> | null): Accessor<Style> => accessor((): Style => mergeStyle(inversionStyle(), user === null ? {} : user()));

	let current: D | null = null;
	const getItem = props.getItem;
	const itemTotal = (): int32 => props.getItemCount(current as D) as int32;
	const itemAt = (index: int32): T => getItem(current as D, index as number);
	const columnsNow = (): int32 => columnsProp === null ? 1 : columnsProp() as int32;
	const columns: int32 = untrack(columnsNow);
	const cellCount = (): int32 => current === null ? 0 : (columns > 1 ? (itemTotal() + columns - 1) / columns : itemTotal());
	const rowItems = (row: int32): T[] => {
		const out: T[] = [];
		const end = Math.min(itemTotal(), (row + 1) * columns);
		for (let i = row * columns; i < end; i += 1) { out.push(itemAt(i)); }
		return out;
	};
	if (columnsProp !== null || columnWrapperStyle !== null) {
		createRenderEffect<[int32, boolean]>(
			(prev: [int32, boolean] | null): [int32, boolean] => [columnsNow(), isHorizontal()],
			(now: [int32, boolean], prev: [int32, boolean] | null): Cleanup | null => {
				if (now[0] !== columns) {
					throw new Error(`${who}: Changing numColumns on the fly is not supported. Mount a new ${who} when changing the number of columns.`);
				}
				if (columns > 1 && now[1]) { throw new Error(`${who}: numColumns does not support horizontal.`); }
				if (columns <= 1 && columnWrapperStyle !== null) {
					throw new Error(`${who}: columnWrapperStyle not supported for single column lists`);
				}
				return null;
			},
		);
	}
	const metrics = new ListMetricsAggregator<T>();
	const source: CellSource<T> = {
		count: (): int32 => cellCount(),
		keyAt: (index: int32): T => itemAt(index * columns),
		layoutAt: getItemLayout === null ? null : (index: int32): CellMetrics => {
			const layout = getItemLayout(current as D, index as number);
			return { index, length: layout.length, offset: layout.offset, isMounted: true };
		},
	};
	const metricsAt = (index: int32): CellMetrics => metrics.getCellMetricsApprox(index, source);
	const sticky = props.stickyHeaderIndices === null ? null : new StickyState();
	let stickyIndices: int32[] = [];
	const headerOffset: int32 = props.ListHeaderComponent === null ? 0 : 1;
	const stickyFrame = (childIndex: int32): CellMetrics | null => {
		if (childIndex === 0 && headerOffset === 1) { return (sticky as StickyState).header; }
		const index = childIndex - headerOffset;
		return index < 0 || index >= cellCount() ? null : metrics.getCellMetrics(index, source);
	};
	const stickyStyle = (index: () => int32): Accessor<Style> => accessor((): Style => {
		const state = sticky as StickyState;
		state.indicesVersion.get();
		const childIndex = index();
		let found = false;
		let nextIndex: int32 = -1;
		for (const at of stickyIndices) {
			if (at === childIndex) { found = true; }
			if (at > childIndex && (nextIndex < 0 || at < nextIndex)) { nextIndex = at; }
		}
		if (!found) { return { flexShrink: 0 }; }
		if (isHorizontal()) { throw new Error(`${who}: stickyHeaderIndices does not support horizontal lists`); }
		state.layoutVersion.get();
		const frame = stickyFrame(childIndex);
		if (frame === null) { return { flexShrink: 0, zIndex: 10 }; }
		const next = nextIndex < 0 ? null : stickyFrame(nextIndex);
		const invert = props.invertStickyHeaders;
		const translation = stickyTranslation(frame.offset, frame.length, next === null ? null : next.offset, state.offset.get(), state.viewport.get(), invert === null ? isInverted() : invert());
		return { flexShrink: 0, zIndex: 10, transform: "translateY(" + translation.toString() + "px)" };
	});

	const initialNumToRender = (): int32 => initialProp === null ? 10 : initialProp() as int32;
	const maxToRenderPerBatch = (): int32 => batchProp === null ? 10 : batchProp() as int32;
	const windowSize = (): int32 => windowProp === null ? 21 : windowProp() as int32;
	const batchingPeriod = (): number => periodProp === null ? 50 : periodProp();
	const initialScrollIndex = (): number => initialIndexProp === null ? 0 : initialIndexProp();
	const initialRegion = (n: int32): CellRange => {
		const first = Math.max(0, Math.min(n - 1, Math.floor(initialScrollIndex()) as int32));
		return { first, last: Math.min(n, first + initialNumToRender()) - 1 };
	};

	let offset = 0.0;
	let velocity = 0.0;
	let timeStamp = 0.0;
	let sentStartForContentLength = 0.0;
	let visibleLength = 0.0;
	let sentEndForContentLength = 0.0;
	let pendingScrollUpdateCount = initialScrollIndex() > 0 ? 1 : 0;
	let triggeredInitialScrollToIndex = false;
	let handle: FlatListHandle<T> | null = null;
	let cellsAroundViewport: CellRange = { first: 0, last: -1 };
	let renderedMask: CellRenderMask | null = null;
	let itemCells = new Map<T, ListCell>();
	let spacerCells = new Map<int32, ListCell>();
	let gridRows = new Map<int32, ListCell>();
	let gridItems = new Map<T, GridItem>();
	let parking: HostNode | null = null;
	const listOwner = getOwner();
	const updateTimeout = new TimerHandle();
	let hiPriInProgress = false;
	const [cells, setCells] = createSignal<ListCell[]>([], { ownedWrite: true });
	const [cellTotal, setCellTotal] = createSignal<number>(0, { ownedWrite: true });
	let footerLength = 0.0;
	let footerMeasured = props.ListFooterComponent === null;
	let initialContentReady = false;
	const maybeScrollToInitialIndex = (): void => {
		const index = initialScrollIndex();
		if (!initialContentReady || !footerMeasured || index <= 0 || triggeredInitialScrollToIndex || handle === null) { return; }
		triggeredInitialScrollToIndex = true;
		if (index < cellCount()) {
			(handle as FlatListHandle<T>).scrollToIndex({ animated: false, index });
		} else {
			(handle as FlatListHandle<T>).scrollToEnd({ animated: false });
		}
	};
	let warnedInitialScrollIndex = false;
	const checkInitialScrollIndex = (n: int32): void => {
		if (initialIndexProp === null || warnedInitialScrollIndex || triggeredInitialScrollToIndex) { return; }
		const index = initialScrollIndex();
		if (index >= 0 && (n === 0 || index < n)) { return; }
		warnedInitialScrollIndex = true;
		console.warn(`initialScrollIndex "${index}" is not valid (list has ${n} items)`);
	};
	const viewables: ViewabilityTuple<T>[] = [];
	const itemTokens = (rowTokens: ViewToken<T>[]): ViewToken<T>[] => {
		const out: ViewToken<T>[] = [];
		for (const token of rowTokens) {
			const row = token.index as int32;
			const members = row < cellCount() && itemAt(row * columns) === token.item ? rowItems(row) : [token.item];
			for (let i = 0; i < members.length; i += 1) {
				out.push({ item: members[i], index: (row * columns + (i as int32)) as number, isViewable: token.isViewable });
			}
		}
		return out;
	};
	const addViewability = (config: ViewabilityConfig | null, callback: (info: ViewabilityInfo<T>) => void): void => {
		const notify = columns <= 1 ? callback : (info: ViewabilityInfo<T>): void => {
			callback({ viewableItems: itemTokens(info.viewableItems), changed: itemTokens(info.changed), viewabilityConfig: info.viewabilityConfig });
		};
		const helper = config === null ? new ViewabilityHelper<T>() : new ViewabilityHelper<T>(config as ViewabilityConfig);
		viewables.push({ helper, onViewableItemsChanged: notify });
	};
	const pairsProp = props.viewabilityConfigCallbackPairs;
	const changedProp = props.onViewableItemsChanged;
	if (pairsProp !== null && changedProp !== null) {
		throw new Error(`${who} does not support setting both onViewableItemsChanged and viewabilityConfigCallbackPairs.`);
	}
	if (pairsProp !== null) {
		const pairs = untrack((): ViewabilityConfigCallbackPair<T>[] => pairsProp());
		for (const pair of pairs) { addViewability(pair.viewabilityConfig, pair.onViewableItemsChanged); }
	} else if (changedProp !== null) {
		const configProp = props.viewabilityConfig;
		const config = configProp === null ? null : untrack((): ViewabilityConfig => configProp());
		addViewability(config, changedProp as (info: ViewabilityInfo<T>) => void);
	}
	const updateViewableItems = (): void => {
		if (pendingScrollUpdateCount > 0 || current === null) { return; }
		for (const tuple of viewables) {
			tuple.helper.update(source, metrics, offset, visibleLength, cellsAroundViewport, tuple.onViewableItemsChanged);
		}
	};
	const recordInteraction = (): void => {
		for (const tuple of viewables) { tuple.helper.recordInteraction(); }
	};
	const fixedCell = (node: NeonNode): ListCell => new ListCell((index: number): void => {}, (size: number): void => {}, (scheduleUpdate: () => void): NeonNode => node);
	const header = props.ListHeaderComponent;
	const footer = props.ListFooterComponent;
	const empty = props.ListEmptyComponent;
	const separator = props.ItemSeparatorComponent;
	const headerNode = header === null ? null : element(<View style={slotStyle(props.ListHeaderComponentStyle)}>{header}</View>);
	const headerCell = headerNode === null ? null : fixedCell(sticky === null ? headerNode : element(<View
		style={stickyStyle((): int32 => 0)}
		onLayout={(e: NeonEvent): void => {
			const state = sticky as StickyState;
			state.header = { index: -1, offset: e.y, length: e.height, isMounted: true };
			state.layoutVersion.set(state.layoutVersion.peek() + 1);
		}}
	>{headerNode}</View>));
	const footerCell = footer === null ? null : fixedCell(element(<View
		style={slotStyle(props.ListFooterComponentStyle)}
		onLayout={(e: NeonEvent): void => {
			footerLength = isHorizontal() ? e.width : e.height;
			footerMeasured = true;
			maybeScrollToInitialIndex();
		}}
	>{footer}</View>));
	const emptyCell = empty === null ? null : fixedCell(element(<View style={slotStyle(null)}>{empty}</View>));
	onCleanup((): void => {
		updateTimeout.cancel();
		for (const tuple of viewables) { tuple.helper.dispose(); }
		for (const entry of gridItems.values()) { entry.dispose(); }
		gridItems = new Map<T, GridItem>();
	});

	// RN VirtualizedList._constrainToItemCount.
	const constrainToItemCount = (range: CellRange, n: int32): CellRange => {
		const maxFirst = Math.max(0, n - 1 - maxToRenderPerBatch());
		return { first: Math.min(Math.max(0, range.first), maxFirst), last: Math.min(n - 1, range.last) };
	};

	// RN VirtualizedList._adjustCellsAroundViewport.
	const adjustCellsAroundViewport = (n: int32): CellRange => {
		if (visibleLength <= 0.0 || metrics.getContentLength() <= 0.0) {
			return cellsAroundViewport.last >= n ? constrainToItemCount(cellsAroundViewport, n) : cellsAroundViewport;
		}
		if (virtualizationDisabled()) {
			const threshold = thresholdProp === null ? 2.0 : thresholdProp();
			const distanceFromEnd = metrics.getContentLength() - visibleLength - offset;
			const renderAhead = distanceFromEnd < threshold * visibleLength ? maxToRenderPerBatch() : 0;
			return { first: 0, last: Math.min(cellsAroundViewport.last + renderAhead, n - 1) };
		}
		if (pendingScrollUpdateCount > 0) {
			return cellsAroundViewport.last >= n ? constrainToItemCount(cellsAroundViewport, n) : cellsAroundViewport;
		}
		const scroll: WindowScroll = { offset, velocity, visibleLength, zoomScale: 1.0 };
		return computeWindowedRenderLimits(n, maxToRenderPerBatch(), windowSize(), cellsAroundViewport, metricsAt, scroll);
	};

	const spacerCell = (): ListCell => {
		const [size, setSize] = createSignal<number>(0, { ownedWrite: true });
		return new ListCell((index: number): void => {}, (next: number): void => { setSize(next); }, (scheduleUpdate: () => void): NeonNode => element(<View style={{ width: isHorizontal() ? size() : null, height: isHorizontal() ? null : size(), flexShrink: 0 }} />));
	};

	const cellNode = (at: Accessor<number>, keyOf: () => T, row: NeonNode, scheduleUpdate: () => void, measured: (box: LayoutBox) => void): NeonNode => {
		if (separator === null && getItemLayout !== null && props.inverted === null && sticky === null) { return row; }
		const tail = separator === null ? null : Show({
			when: accessor((): boolean => at() < cellTotal() - 1),
			children: separator, fallback: null,
		});
		onCleanup((): void => { metrics.notifyCellUnmounted(keyOf()); });
		const onCellLayout = getItemLayout !== null && sticky === null ? null : (e: NeonEvent): void => {
			const box: LayoutBox = { x: e.x, y: e.y, width: e.width, height: e.height };
			measured(box);
			if (getItemLayout === null && metrics.notifyCellLayout(at() as int32, keyOf(), orientation(), box)) { scheduleUpdate(); }
			if (sticky !== null) {
				const state = sticky as StickyState;
				state.layoutVersion.set(state.layoutVersion.peek() + 1);
			}
			updateViewableItems();
		};
		const style = accessor((): Style => ({
			...inversionStyle(),
			display: "flex", flexShrink: 0,
			flexDirection: isHorizontal() ? (isInverted() ? "row-reverse" : "row") : (isInverted() ? "column-reverse" : "column"),
		}));
		const inner = element(<View style={style} onLayout={sticky === null ? onCellLayout : null}>{row}{tail}</View>);
		return sticky === null ? inner : element(<View style={stickyStyle((): int32 => (at() as int32) + headerOffset)} onLayout={onCellLayout}>{inner}</View>);
	};

	const itemCell = (item: T, index: number): ListCell => {
		const [at, setAt] = createSignal<number>(index, { ownedWrite: true });
		return new ListCell((next: number): void => { setAt(next); }, (size: number): void => {}, (scheduleUpdate: () => void): NeonNode =>
			cellNode(at, (): T => item, renderItem({ item, index: at }), scheduleUpdate, (box: LayoutBox): void => {}));
	};

	const gridItem = (item: T, index: int32): GridItem => runWithOwner(listOwner, (): GridItem => createRoot((dispose: () => void): GridItem => {
		const [at, setAt] = createSignal<number>(index as number, { ownedWrite: true });
		return new GridItem(makeRow(renderItem({ item, index: at })), dispose, (next: number): void => { setAt(next); }, index / columns);
	}));

	const gridRowItems = (members: Accessor<T[]>): NeonNode => (host: Host, parent: HostNode, before: HostNode | null): void => {
		const anchor = regionAnchor(host, parent, before);
		let shown: T[] = [];
		let current: Row[] = [];
		topRegion(parent, anchor, (): HostNode | null => firstMounted(current));
		const home = regionHome(host, parent, anchor);
		const alive = (item: T, row: Row): boolean => gridItems.has(item) && (gridItems.get(item) as GridItem).row === row;
		createRenderEffect<T[]>(
			(prev: T[] | null): T[] => {
				const wanted = members();
				for (const item of wanted) {
					const row = (gridItems.get(item) as GridItem).row;
					if (row.start !== null) { continue; }
					(row.owner as Computation).parentComputed = getOwner();
					stageRow(host, home, row);
				}
				return wanted;
			},
			(next: T[], prev: T[] | null): Cleanup | null => {
				const rows: Row[] = [];
				const here = new Map<T, boolean>();
				for (const item of next) {
					const entry = gridItems.get(item) as GridItem;
					entry.container = parent;
					rows.push(entry.row);
					here.set(item, true);
				}
				const staying: Row[] = [];
				for (let i = 0; i < shown.length; i += 1) {
					if (here.has(shown[i]) || !alive(shown[i], current[i])) { staying.push(current[i]); }
				}
				reconcileArrays(host, parent, staying, rows, anchor, "VirtualizedList grid row");
				settleStaged(host, home);
				shown = next;
				current = rows;
				return null;
			},
		);
		onCleanup((): void => {
			for (let i = 0; i < shown.length; i += 1) {
				if (!alive(shown[i], current[i]) || parking === null) { continue; }
				const entry = gridItems.get(shown[i]) as GridItem;
				if (entry.container !== parent) { continue; }
				moveRow(host, parking as HostNode, current[i], null);
				entry.container = parking;
			}
		});
		home.first = false;
		sealRegion(host, parent, anchor);
	};

	const gridRowCell = (row: int32): ListCell => {
		const [at, setAt] = createSignal<number>(row as number, { ownedWrite: true });
		const [members, setMembers] = createSignal<T[]>(rowItems(row), { ownedWrite: true });
		let key: T = itemAt(row * columns);
		let measuredBox: LayoutBox | null = null;
		const moveTo = (next: number): void => {
			setAt(next);
			const nextMembers = rowItems(next as int32);
			const current: T[] = untrack<T[]>(members);
			let same = current.length === nextMembers.length;
			for (let i = 0; same && i < current.length; i += 1) { same = current[i] === nextMembers[i]; }
			if (!same) { setMembers(nextMembers); }
			if (nextMembers[0] === key) { return; }
			key = nextMembers[0];
			if (measuredBox !== null && getItemLayout === null) {
				metrics.notifyCellLayout(next as int32, key, orientation(), measuredBox as LayoutBox);
			}
		};
		return new ListCell(moveTo, (size: number): void => {}, (scheduleUpdate: () => void): NeonNode => {
			const wrapper = columnWrapperStyle;
			const rowStyle = accessor((): Style => mergeStyle({ display: "flex", flexDirection: "row" }, wrapper === null ? {} : wrapper()));
			const cells = gridRowItems(members);
			return cellNode(at, (): T => key, element(<View style={rowStyle}>{cells}</View>), scheduleUpdate, (box: LayoutBox): void => { measuredBox = box; });
		});
	};

	const placeGridItems = (row: int32, next: Map<T, GridItem>): void => {
		const end = Math.min(itemTotal(), (row + 1) * columns);
		for (let i = row * columns; i < end; i += 1) {
			const item = itemAt(i);
			let entry: GridItem | null = gridItems.has(item) ? gridItems.get(item) as GridItem : null;
			if (entry !== null && (entry as GridItem).rowIndex !== row && !(entry as GridItem).movable()) { entry = null; }
			if (entry === null) {
				next.set(item, gridItem(item, i));
				continue;
			}
			const kept = entry as GridItem;
			kept.rowIndex = row;
			kept.setIndex(i as number);
			next.set(item, kept);
		}
	};

	const checkGridItems = (row: int32, seen: Map<T, int32>): void => {
		const end = Math.min(itemTotal(), (row + 1) * columns);
		for (let i = row * columns; i < end; i += 1) {
			const item = itemAt(i);
			if (seen.has(item)) {
				throw new Error(`${who}: the same item is at indices ${seen.get(item) as int32} and ${i}; items are told apart by their identity`);
			}
			seen.set(item, i);
		}
	};

	const buildCells = (mask: CellRenderMask): ListCell[] => {
		const out: ListCell[] = [];
		const nextItems = new Map<T, ListCell>();
		const nextRows = new Map<int32, ListCell>();
		const nextSpacers = new Map<int32, ListCell>();
		const gridSeen = new Map<T, int32>();
		const nextGridItems = new Map<T, GridItem>();
		if (headerCell !== null) { out.push(headerCell as ListCell); }
		if (cellCount() === 0 && emptyCell !== null) { out.push(emptyCell as ListCell); }
		const regions = mask.enumerateRegions();
		for (let r = 0; r < regions.length; r += 1) {
			const region = regions[r];
			if (region.isSpacer) {
				if (virtualizationDisabled()) { continue; }
				const highest = metrics.getHighestMeasuredCellIndex();
				const lastIndex = r === regions.length - 1 && getItemLayout === null ? (region.last > highest ? highest : region.last) : region.last;
				const first = metricsAt(region.first);
				const cell = spacerCells.has(region.first) ? spacerCells.get(region.first) as ListCell : spacerCell();
				if (lastIndex < region.first) {
					cell.setSize(0);
				} else {
					const last = metricsAt(lastIndex);
					cell.setSize(last.offset + last.length - first.offset);
				}
				nextSpacers.set(region.first, cell);
				out.push(cell);
				continue;
			}
			for (let i = region.first; i <= region.last; i += 1) {
				if (columns > 1) {
					checkGridItems(i, gridSeen);
					placeGridItems(i, nextGridItems);
					const rowCell = gridRows.has(i) ? gridRows.get(i) as ListCell : gridRowCell(i);
					rowCell.index = i as number;
					rowCell.setIndex(i as number);
					nextRows.set(i, rowCell);
					out.push(rowCell);
					continue;
				}
				const item = itemAt(i);
				if (nextItems.has(item)) {
					throw new Error(`${who}: the same item is at rows ${(nextItems.get(item) as ListCell).index} and ${i}; rows are told apart by their item`);
				}
				const cell = itemCells.has(item) ? itemCells.get(item) as ListCell : itemCell(item, i as number);
				cell.index = i as number;
				cell.setIndex(i as number);
				nextItems.set(item, cell);
				out.push(cell);
			}
		}
		itemCells = nextItems;
		for (const item of gridItems.keys()) {
			const entry = gridItems.get(item) as GridItem;
			if (!nextGridItems.has(item) || nextGridItems.get(item) !== entry) { entry.dispose(); }
		}
		gridItems = nextGridItems;
		gridRows = nextRows;
		spacerCells = nextSpacers;
		if (footerCell !== null) { out.push(footerCell as ListCell); }
		return out;
	};

	const maybeCallOnEdgeReached = (n: int32): void => {
		const startReached = props.onStartReached;
		if ((endReached === null && startReached === null) || !metrics.hasContentLength() || visibleLength === 0.0 || pendingScrollUpdateCount > 0) { return; }
		const contentLength = metrics.getContentLength();
		let distanceFromEnd = contentLength - visibleLength - offset;
		if (distanceFromEnd < ON_EDGE_REACHED_EPSILON) { distanceFromEnd = 0; }
		const endThreshold = thresholdProp === null ? DEFAULT_THRESHOLD_PX : thresholdProp() * visibleLength;
		const withinEnd = distanceFromEnd <= endThreshold;
		if (endReached !== null && withinEnd && cellsAroundViewport.last === n - 1 && contentLength !== sentEndForContentLength) {
			sentEndForContentLength = contentLength;
			endReached({ distanceFromEnd });
		}
		if (!withinEnd) { sentEndForContentLength = 0.0; }
		let distanceFromStart = offset;
		if (distanceFromStart < ON_EDGE_REACHED_EPSILON) { distanceFromStart = 0; }
		const startThresholdProp = props.onStartReachedThreshold;
		const startThreshold = startThresholdProp === null ? DEFAULT_THRESHOLD_PX : startThresholdProp() * visibleLength;
		const withinStart = distanceFromStart <= startThreshold;
		if (startReached !== null && withinStart && cellsAroundViewport.first === 0 && contentLength !== sentStartForContentLength) {
			sentStartForContentLength = contentLength;
			startReached({ distanceFromStart });
		}
		if (!withinStart) { sentStartForContentLength = 0.0; }
	};

	const renderMask = (n: int32): CellRenderMask => {
		const mask = new CellRenderMask(n);
		if (n > 0) {
			mask.addCells(cellsAroundViewport);
			if (initialScrollIndex() <= 0) { mask.addCells(initialRegion(n)); }
			let closest: int32 = -1;
			for (const childIndex of stickyIndices) {
				const index = childIndex - headerOffset;
				if (index >= 0 && index < cellsAroundViewport.first && index > closest) { closest = index; }
			}
			if (closest >= 0) { mask.addCells({ first: closest, last: closest }); }
		}
		return mask;
	};

	const hasRenderPriority = (n: int32): boolean => {
		const start = props.onStartReachedThreshold;
		const scroll: WindowScroll = { offset, velocity, visibleLength, zoomScale: 1.0 };
		return shouldRenderWithPriority(n, cellsAroundViewport, metricsAt, scroll, start === null ? 2 : start(), thresholdProp === null ? 2 : thresholdProp());
	};

	const updateCellsToRender = (): boolean => {
		updateViewableItems();
		const n = cellCount();
		const previous = cellsAroundViewport;
		cellsAroundViewport = adjustCellsAroundViewport(n);
		const mask = renderMask(n);
		if (cellsAroundViewport.first === previous.first && cellsAroundViewport.last === previous.last && renderedMask !== null && mask.equals(renderedMask as CellRenderMask)) { return false; }
		renderedMask = mask;
		flush((): void => { setCells(buildCells(mask)); });
		return true;
	};

	const scheduleCellsToRenderUpdate = (rendered: boolean): void => {
		const hiPri = hiPriInProgress;
		const update = (): void => {
			if (updateCellsToRender()) { scheduleCellsToRenderUpdate(true); }
		};
		if ((metrics.getAverageCellLength() > 0.0 || props.getItemLayout !== null) && hasRenderPriority(cellCount()) && !hiPriInProgress) {
			hiPriInProgress = true;
			updateTimeout.cancel();
			update();
		} else if (!updateTimeout.pending()) {
			updateTimeout.start(update, batchingPeriod());
		}
		if (!rendered) { return; }
		if (hiPri) { hiPriInProgress = false; }
		if (props.getItemLayout !== null) { maybeCallOnEdgeReached(cellCount()); }
	};

	// RN VirtualizedList.getDerivedStateFromProps, its maintainVisibleContentPosition branch.
	const keepProp = props.maintainVisibleContentPosition;
	const minIndexForVisible = (): int32 => {
		if (keepProp === null) { return 0; }
		return (keepProp as KeptPosition)().minIndexForVisible as int32;
	};
	let firstVisibleKey: T | null = null;
	const indexOfKey = (key: T, hint: int32, n: int32): int32 | null => {
		if (hint >= 0 && hint < n && source.keyAt(hint) === key) { return hint; }
		for (let i: int32 = 0; i < n; i += 1) {
			if (source.keyAt(i) === key) { return i; }
		}
		return null;
	};
	const keptWindow = (n: int32, previousCount: int32): CellRange => {
		const minIndex = minIndexForVisible();
		const previousKey = firstVisibleKey;
		const unchanged = cellsAroundViewport;
		if (keepProp === null || previousKey === null || n <= minIndex) { return unchanged; }
		if (source.keyAt(minIndex) === previousKey) { return unchanged; }
		const found = indexOfKey(previousKey as T, n - previousCount + minIndex, n);
		if (found === null) { return unchanged; }
		const adjustment = (found as int32) - minIndex;
		pendingScrollUpdateCount += 1;
		return {
			first: cellsAroundViewport.first + adjustment,
			last: cellsAroundViewport.last + adjustment,
		};
	};
	const rememberFirstVisibleKey = (n: int32): void => {
		const minIndex = minIndexForVisible();
		firstVisibleKey = n > minIndex ? source.keyAt(minIndex) : null;
	};

	// RN VirtualizedList.render: the ScrollView counts ListHeaderComponent as a child.
	const keptPosition = (keep: KeptPosition): KeptPosition =>
		accessor((): MaintainVisibleContentPosition => {
			const position = keep();
			return {
				minIndexForVisible: position.minIndexForVisible + (headerOffset as number),
				autoscrollToTopThreshold: position.autoscrollToTopThreshold,
			};
		});

	let seenCount: int32 = -1;
	if (sticky !== null) {
		createRenderEffect<int32[]>(
			(prev: int32[] | null): int32[] => (props.stickyHeaderIndices as Accessor<int32[]>)(),
			(next: int32[], prev: int32[] | null): Cleanup | null => {
				for (const index of next) { if (index < 0) { throw new Error(`${who}: stickyHeaderIndices must be non-negative`); } }
				if (next.length > 0 && isHorizontal()) { throw new Error(`${who}: stickyHeaderIndices does not support horizontal lists`); }
				stickyIndices = next;
				const state = sticky as StickyState;
				state.indicesVersion.set(state.indicesVersion.peek() + 1);
				if (seenCount >= 0) { updateCellsToRender(); }
				return null;
			},
		);
	}
	createRenderEffect<D>(
		(prev: D | null): D => data(),
		(next: D, prev: D | null): Cleanup | null => {
			current = next;
			const n = cellCount();
			checkInitialScrollIndex(n);
			setCellTotal(n as number);
			if (seenCount < 0) {
				cellsAroundViewport = initialRegion(n);
				rememberFirstVisibleKey(n);
			} else if (n !== seenCount) {
				cellsAroundViewport = constrainToItemCount(keptWindow(n, seenCount), n);
				rememberFirstVisibleKey(n);
			}
			const first = seenCount < 0;
			seenCount = n;
			renderedMask = renderMask(n);
			flush((): void => { setCells(buildCells(renderedMask as CellRenderMask)); });
			if (!first) {
				for (const tuple of viewables) { tuple.helper.resetViewableIndices(); }
				scheduleCellsToRenderUpdate(true);
			}
			return null;
		},
	);

	const scheduleUpdate = (): void => { scheduleCellsToRenderUpdate(false); };
	const cellRows = regionNode((host: Host, home: RowHome) => mapArray<ListCell, Row>(cells, (cell: ListCell, i: Accessor<number>): Row => builtRow(host, home, cell.make(scheduleUpdate))));
	const rows: NeonNode = columns <= 1 ? cellRows : (host: Host, parent: HostNode, before: HostNode | null): void => {
		parking = parent;
		cellRows(host, parent, before);
	};

	const onScroll = (e: NeonEvent): void => {
		if (userScroll !== null) { userScroll(e); }
		const nextOffset = isHorizontal() ? e.x : e.y;
		velocity = e.timeStamp > 0 ? (nextOffset - offset) / (timeStamp > 0 ? Math.max(1, e.timeStamp - timeStamp) : 1) : 0;
		timeStamp = e.timeStamp;
		offset = nextOffset;
		visibleLength = isHorizontal() ? e.width : e.height;
		if (sticky !== null) {
			const state = sticky as StickyState;
			flush((): void => { state.offset.set(offset); state.viewport.set(visibleLength); });
		}
		metrics.notifyListContentLayout(orientation(), e.contentWidth, e.contentHeight);
		maybeCallOnEdgeReached(cellCount());
		if (pendingScrollUpdateCount > 0) { pendingScrollUpdateCount -= 1; }
		updateViewableItems();
		scheduleCellsToRenderUpdate(false);
	};
	const onLayout = (e: NeonEvent): void => {
		visibleLength = isHorizontal() ? e.width : e.height;
		if (sticky !== null) { (sticky as StickyState).viewport.set(visibleLength); }
		if (userLayout !== null) { userLayout(e); }
		scheduleCellsToRenderUpdate(false);
		maybeCallOnEdgeReached(cellCount());
	};
	const onContentSizeChange = (width: number, height: number): void => {
		metrics.notifyListContentLayout(orientation(), width, height);
		initialContentReady = width > 0 && height > 0;
		maybeScrollToInitialIndex();
		const changed = props.onContentSizeChange;
		if (changed !== null) { changed(width, height); }
		scheduleCellsToRenderUpdate(false);
		maybeCallOnEdgeReached(cellCount());
	};
	const userDragBegin = props.onScrollBeginDrag;
	const onScrollBeginDrag = viewables.length === 0 ? userDragBegin : (e: NeonEvent): void => {
		recordInteraction();
		if (userDragBegin !== null) { userDragBegin(e); }
	};
	const scrollRef = (h: ScrollViewHandle): void => {
		handle = new FlatListHandle(
			h,
			(index: number): CellMetrics => metricsAt(index as int32),
			(index: number): number => metrics.getCellOffsetApprox(index, source),
			(): number => cellCount() as number,
			(): number => visibleLength,
			isHorizontal,
			(index: number): boolean => {
				if (getItemLayout !== null || index <= metrics.getHighestMeasuredCellIndex()) { return false; }
				const failed = props.onScrollToIndexFailed;
				if (failed === null) {
					throw new Error("scrollToIndex should be used in conjunction with getItemLayout or onScrollToIndexFailed, otherwise there is no way to know the location of offscreen indices or handle failures.");
				}
				failed({
					averageItemLength: metrics.getAverageCellLength(),
					highestMeasuredFrameIndex: metrics.getHighestMeasuredCellIndex(),
					index,
				});
				return true;
			},
			(): number => footerLength,
			(): void => {
				recordInteraction();
				updateViewableItems();
			},
			(probe: T): number => {
				const n = current === null ? 0 : itemTotal();
				for (let i: int32 = 0; i < n; i += 1) {
					if (itemAt(i) === probe) { return (i / columns) as number; }
				}
				return -1;
			},
		);
		if (userRef !== null) { userRef(handle as FlatListHandle<T>); }
	};

	return listScroller({
		style: props.inverted === null ? props.style : slotStyle(props.style), contentContainerStyle: props.contentContainerStyle,
		scrollEventThrottle: props.scrollEventThrottle, onScroll, onLayout, onContentSizeChange, ref: scrollRef, children: rows,
		horizontal: props.horizontal, scrollEnabled: props.scrollEnabled,
		showsHorizontalScrollIndicator: props.showsHorizontalScrollIndicator, showsVerticalScrollIndicator: props.showsVerticalScrollIndicator,
		pagingEnabled: props.pagingEnabled, keyboardDismissMode: props.keyboardDismissMode, keyboardShouldPersistTaps: props.keyboardShouldPersistTaps,
		onScrollBeginDrag, onScrollEndDrag: props.onScrollEndDrag,
		onMomentumScrollBegin: props.onMomentumScrollBegin, onMomentumScrollEnd: props.onMomentumScrollEnd,
		onRefresh: props.onRefresh, refreshing: props.refreshing,
		maintainVisibleContentPosition:
			keepProp === null ? null : keptPosition(keepProp as KeptPosition),
		refreshControl: props.refreshControl,
	});
}
