import { Host, HostNode, NeonNode } from "../../render/host";
import { int32From } from "../../render/int32From";
import { fontWeightNumber } from "../../render/fontFace";
import { Accessor } from "../../core/signal";
import { flush, getOwner } from "../../core/runtime";
import { TextSpan, TextMeasure, MeasureRect, MeasureError } from "../../render/hostTypes";
import { AreaPointerLock, WindowPointerLock } from "./pointerLock";
import { spanParagraph, spanText } from "../../render/spanHost";
import { overlayLayer, TOP_LAYER } from "../../render/overlayLayer";
import { NeonEvent, neonEvent, DOM_DELTA_LINE } from "../../render/event";
import { AreaKeyMod, AreaLayer, AreaPointerKind, LayerAnchor, setEventMods } from "../../render/voidAreaHandle";
import { onCleanup } from "../../core/cleanup";
import {
	Scene2D, NodeRef, DrawKind, group, label, mask, addChild, addChildAt, getChildIndex, dispose, kind,
	setPosition, setSize, setX, setZIndex, setAlpha, setVisible, setColor, setBackground, clearBackground,
	setText, text as labelText, setOutline, setFont, textStyle, setTextStyle, setCursorIndex, setSelectionRange, setCursorBlinkTime, setMaxLines, setMaxWidth, setWordBreak,
	local, content, scroll, setTransform3d, scrollTo as scrollNodeTo, localToGlobal, globalToLocal,
	setTextRuns, setMaxWidth, setTextAlign, setForceWidth, setCellWidths, setBoxStyle, setLayerSlot, order,
	setRotation, setScaleX, setScaleY, setPivot, sprite, setTile, setTileWrap, setImageStyle,
} from "../../../../void/src/void2d/node";
import { tile, whiteTile } from "../../../../void/src/void2d/types";
import { ObjectFit, imageStyle } from "../../../../void/src/void2d/imageStyle";
import { ImageEntry, ImageLoadOptions, imageCache, loadImage, releaseImage } from "../../../../void/src/assets/imageLoad";
import { ImageTexture, imageTexture, release as releaseTexture } from "../../../../void/src/assets/imageTexture";
import { LoadState } from "../../../../void/src/loader/load";
import { AssetUrl, assetUrlScope } from "../../render/assetScope";
import { countImageLoads } from "../../render/imageLoads";
import { memoryWarnings } from "../../api/memoryWarning";
import { FaceFile, FontFaceScope, fontFaceScope } from "../../render/fontFaces";
import { awaitedFace, awaitedFont, faceNow, familyFont, scopedFamilies } from "./fontFaces";
import { AreaFace, getAreaFaceContext } from "./areaFace";
import { useContext } from "../../render/context";
import {
	TextRun, TextLayout, UnderlineStyle, Align as TextAlign, Truncate, LineBox, LineOptions, PLAIN_LINES, shapeText, WrapAffinity, wrapText,
} from "../../../../void/src/void2d/textLayout";
import { BoxStyle, BoxShadow, CornerRadii, BorderWidths } from "../../../../void/src/void2d/boxStyle";
import { hitTest, xForIndex, lineBoxAt, indexAt, characterAt, textWidth, textHeight } from "../../../../void/src/void2d/render";
import { create, add, isDirty, isClosed } from "../../../../void/src/void2d/scene";
import { Color, Vec2, rgba, vec2 } from "../../../../void/src/void2d/types";
import { FontId, DEFAULT_FONT, FontStyle as FaceStyle, SizeAdjust, resolveFont } from "../../../../void/src/void2d/font";
import { FlexStyle, LayoutMeasure, MeasureMode, MeasureSize, YGNode, PositionType, Display, Overflow, Direction, layoutPassAt, freeLayoutTreeAt, markLayoutDirty } from "../../../../yoga/src/index";
import { YGNodeLayoutGetPadding, YGNodeLayoutGetBorder, YGEdge } from "../../../../yoga/src/yogaH";
import { Style, Cursor, sameLayout, FontWeight, FontSizeAdjust, TextDecorationStyle, PositionType as StylePositionType, Display as StyleDisplay, Overflow as StyleOverflow } from "../../render/style";
import { asFlexStyleBody } from "../../macros/style/fields";
import { parseColor as parseCssColor } from "../../components/svg/color";
import { MATERIAL_DISABLED, MATERIAL_PRIMARY } from "../../components/material";
import { I18nManager } from "../../api/i18nManager";
import { DevNode } from "../../devtools/driver";
import { NativeTransform, nativeTransform, transformMatrix } from "../native/contract";
import { ScrollPosition } from "../../scroll/position";
import { ScrollPhysics, BouncingScrollPhysics, NeverScrollableScrollPhysics } from "../../scroll/physics";
import { defaultScrollPhysics } from "../../scroll/configuration";
import { VoidScrollContext } from "./scrollContext";
import { recordGradients, recordSvg } from "./svgPicture";
import { Gradient, cssGradients, gradientPaints } from "../../render/gradient";
import { setPicture } from "../../../../void/src/void2d/picture";
import { fillRing } from "../../../../void/src/void2d/graphics";
import { bezier } from "pulse/src/easing";
import { NodeClock, nodeClockOf } from "../../render/voidClock";
import { TouchPhase } from "../../render/responder";
import { requestFrame, cancelFrame } from "../../animation/frame";
import { FilterStep, FilterStepKind, cssFilterSteps } from "../../render/cssFilter";
import { Filter, colorMatrixFilter, blurFilter, dropShadowFilter } from "../../../../void/src/void2d/types";
import { Mat4 } from "../../../../void/src/math/math3d";
import { EditAction, EditCommand, editCommand, EditUnit } from "../../render/editKeys";
import {
	applyEdit, caretAt, clampedSelection, commitText, commitWithin, composeText, DrawnText, EditSelection, editingValue,
	extentOf, isEmptyRange, lineFeeds, oneLine, paragraphBeyond, paragraphStart, position, rangeOf, selected, TextAffinity, textRange, TextEditingValue, TextPosition, TextRange, UNLIMITED,
	withSelection,
} from "../../render/textEditing";
import { wordAt, wordBeyond } from "../../render/textWords";
import { ClickSeries, grainOf, SelectionGrain } from "../../render/clickSeries";
import { UndoHistory } from "../../render/undoHistory";
import { targetPlatform, TargetPlatform } from "../../scroll/platform";

export { layoutPassAt, freeLayoutTreeAt } from "../../../../yoga/src/index";
export { DrawKind } from "../../../../void/src/void2d/node";
export { TextEditingValue, TextRange, editingValue, textRange, noRange } from "../../render/textEditing";

interface EventEntry {
	node: VoidNode;
	name: string;
	handler: (e: NeonEvent) => void;
}

struct Frame {
	x: float32;
	y: float32;
	w: float32;
	h: float32;
}

// RN's ActivityIndicator as the browser host draws it (render/web.ms CONTROL_CSS): a ring SPINNER_STROKE thick with a
// quarter open, turning once every SPINNER_TURN_MS, #999999 unless coloured.
const SPINNER_STROKE: float32 = 3.0;
const SPINNER_TURN_MS: float64 = 800.0;
const SPINNER_COLOR: Color = rgba(0x99 / 255.0, 0x99 / 255.0, 0x99 / 255.0, 1.0);

export class Spinner {
	ring: NodeRef;
	color: Color = SPINNER_COLOR;
	animating: boolean = true;
	hides: boolean = true;
	frame: int32 = 0;

	constructor(ring: NodeRef) {
		this.ring = ring;
	}
}

// RN's Switch as React Native Web draws it (exports/Switch/index.js @f1b5322): a round thumb over a track twice as wide as high
// and TOGGLE_TRACK of its height. On, it takes the colour of Neon's own controls, the track at half strength.
const TOGGLE_HEIGHT: float32 = 20.0;
const TOGGLE_TRACK: float32 = 0.7;
const TOGGLE_THUMB_SHADOW = "0px 1px 3px rgba(0, 0, 0, 0.5)";

export class Toggle {
	track: NodeRef;
	thumb: NodeRef;
	on: boolean = false;
	disabled: boolean = false;
	thumbColor: string | null = null;
	trackColorOn: string | null = null;
	trackColorOff: string | null = null;

	constructor(track: NodeRef, thumb: NodeRef) {
		this.track = track;
		this.thumb = thumb;
	}
}

export class VoidNode {
	ref: NodeRef;
	raw: boolean;
	tag: string = "";
	row: int32 = -1;
	scroller: NodeRef | null = null;
	clip: NodeRef | null = null;
	disposed: boolean = false;
	laid: Frame | null = null;
	laidRound: int32 = 0;
	style: Style | null = null;
	flex: FlexStyle | null = null;
	lastFlex: FlexStyle | null = null;
	yg: Ptr<YGNode> | null = null;
	focusAttr: boolean = false;
	imeBox: CaretRect | null = null;
	// A bare string's own text; its label may draw its neighbours' too (gatherStrings), or nothing.
	fieldLabel: NodeRef | null = null;
	fieldRows: boolean = false;
	bareText: string | null = null;
	// A Text draws its spans (src/render/spanHost.ms) as one paragraph label.
	isText: boolean = false;
	para: NodeRef | null = null;
	slot: NodeRef | null = null;
	styledRuns: boolean = false;
	runs: TextRun[] = [];
	paraStale: boolean = false;
	cell: float32 = 0.0;
	cellWidths: uint8[] = [];
	shapingBreaks: int32[] = [];
	// How many rows a Text may take, 0 for as many as it needs.
	maxLines: int32 = 0;
	ellipsize: Truncate = Truncate.End;
	boxed: boolean = false;
	stroked: boolean = false;
	strokeWidth: number = 0;
	strokeColor: string = "";
	shadowed: boolean = false;
	transform: NativeTransform | null = null;
	transform3d: string | null = null;
	filterCss: string | null = null;
	scrollEnabled: boolean = true;
	scroll: VoidScrollContext | null = null;
	position: ScrollPosition | null = null;
	contentWidth: float32 = 0.0;
	contentHeight: float32 = 0.0;
	svgList: string | null = null;
	svgPicture: NodeRef | null = null;
	gradientCss: string | null = null;
	gradients: Gradient[] = [];
	gradientPicture: NodeRef | null = null;
	gradientBox: string = "";
	spinner: Spinner | null = null;
	toggle: Toggle | null = null;
	image: ImageTexture | null = null;
	awaitedImage: ImageTexture | null = null;
	imageSource: string = "";
	shownSource: string = "";
	imageMode: string = "cover";
	imageAsk: ImageAsk | null = null;
	assetUrl: AssetUrl | null = null;
	faces: FontFaceScope | null = null;
	face: AreaFace | null = null;
	awaitedFont: FaceFile | null = null;
	accessibilityLabel: string | null = null;
	zIndex: int32 = 0;
	zChildren: int32 = 0;

	constructor(ref: NodeRef, raw: boolean = false) {
		this.ref = ref;
		this.raw = raw;
	}
}

const NO_CHILDREN: VoidNode[] = [];

interface IslandBox { raw: VoidNode; w: float32; h: float32; }

// The host's node tree. A node holds no reference to another node or to a closure, so VoidNode stays out of the
// cycle collector: its parent, its children and a Text's spans (whose handlers are closures) live here, in the row
// the node enters on its first append, insert or spans. A node that never entered has no parent, no children and no
// spans; a freed subtree leaves its rows, which later nodes reuse.
export class VoidTree {
	nodes: (VoidNode | null)[] = [];
	ups: (VoidNode | null)[] = [];
	downs: VoidNode[][] = [];
	texts: (TextSpan[] | null)[] = [];
	open: int32[] = [];

	rowOf(n: VoidNode): int32 {
		const at = n.row;
		if (at < 0) { return -1; }
		if (at >= this.nodes.length || this.nodes[at] !== n) { throw new Error("void host: a node's row belongs to another node"); }
		return at;
	}

	enter(n: VoidNode): int32 {
		const known = this.rowOf(n);
		if (known >= 0) { return known; }
		let at: int32;
		if (this.open.length > 0) {
			at = this.open[this.open.length - 1];
			this.open.splice(this.open.length - 1, 1);
			this.nodes[at] = n;
			this.ups[at] = null;
			this.downs[at] = [];
			this.texts[at] = null;
		} else {
			at = this.nodes.length as int32;
			this.nodes.push(n);
			this.ups.push(null);
			this.downs.push([]);
			this.texts.push(null);
		}
		n.row = at;
		return at;
	}

	parentOf(n: VoidNode): VoidNode | null {
		const at = this.rowOf(n);
		return at < 0 ? null : this.ups[at];
	}

	childrenOf(n: VoidNode): VoidNode[] {
		const at = this.rowOf(n);
		return at < 0 ? NO_CHILDREN : this.downs[at];
	}

	paintOrderOf(n: VoidNode): VoidNode[] {
		const kids = this.childrenOf(n);
		if (n.zChildren === 0) { return kids; }
		const order: VoidNode[] = [];
		for (const c of kids) {
			let at = order.length;
			while (at > 0 && order[at - 1].zIndex > c.zIndex) { at -= 1; }
			order.splice(at, 0, c);
		}
		return order;
	}

	setZIndex(n: VoidNode, zIndex: int32): void {
		const up = this.parentOf(n);
		if (up !== null) {
			if (n.zIndex !== 0) { (up as VoidNode).zChildren -= 1; }
			if (zIndex !== 0) { (up as VoidNode).zChildren += 1; }
		}
		n.zIndex = zIndex;
	}

	spansOf(n: VoidNode): TextSpan[] | null {
		const at = this.rowOf(n);
		return at < 0 ? null : this.texts[at];
	}

	setSpans(n: VoidNode, spans: TextSpan[]): void {
		this.texts[this.enter(n)] = spans;
	}

	attach(c: VoidNode, p: VoidNode, at: int32): void {
		const row = this.enter(c);
		if (this.ups[row] !== null) { throw new Error("void host: attach a node that still has a parent"); }
		const kids = this.downs[this.enter(p)];
		if (at < 0) { kids.push(c); } else { kids.splice(at, 0, c); }
		this.ups[row] = p;
		if (c.zIndex !== 0) { p.zChildren += 1; }
	}

	detach(c: VoidNode): void {
		const row = this.rowOf(c);
		if (row < 0) { return; }
		const up = this.ups[row];
		if (up === null) { return; }
		const kids = this.downs[this.rowOf(up as VoidNode)];
		const at = kids.indexOf(c);
		if (at < 0) { throw new Error("void host: a node is missing from its parent's children"); }
		kids.splice(at, 1);
		this.ups[row] = null;
		if (c.zIndex !== 0) { (up as VoidNode).zChildren -= 1; }
	}

	drop(n: VoidNode): void {
		const row = this.rowOf(n);
		if (row < 0) { return; }
		for (const c of this.downs[row]) { this.drop(c); }
		this.nodes[row] = null;
		this.ups[row] = null;
		this.downs[row] = [];
		this.texts[row] = null;
		this.open.push(row);
		n.row = -1;
	}
}

// Yoga's indexed pass walks the tree through this handle, so a pass allocates nothing per node.
export struct VoidLayout {
	tree: VoidTree;
	node: VoidNode;
}

export function layoutOf(tree: VoidTree, node: VoidNode): VoidLayout {
	return { tree, node };
}

function childHolder(n: VoidNode): NodeRef {
	const s = n.scroller;
	if (s !== null) { return s as NodeRef; }
	const c = n.clip;
	return c !== null ? c as NodeRef : n.ref;
}

export function layoutChildCount(this l: VoidLayout): int32 { return l.tree.childrenOf(l.node).length as int32; }
export function layoutChildAt(this l: VoidLayout, i: int32): VoidLayout { return { tree: l.tree, node: l.tree.childrenOf(l.node)[i] }; }
export function layoutGetStyle(this l: VoidLayout): FlexStyle | null {
	return l.node.raw ? null : l.node.flex;
}
export function layoutGetLastStyle(this l: VoidLayout): FlexStyle | null { return l.node.lastFlex; }
export function layoutSetLastStyle(this l: VoidLayout, s: FlexStyle | null): void { l.node.lastFlex = s; }
function freeNestedLayouts(tree: VoidTree, n: VoidNode): void {
	for (const c of tree.childrenOf(n)) {
		freeNestedLayouts(tree, c);
		if (n.raw && c.yg !== null) { freeLayoutTreeAt(layoutOf(tree, c)); }
	}
}

export function freeVoidLayoutTree(tree: VoidTree, n: VoidNode): void {
	// Yoga's recursive clear cannot retain pointers to independently owned nested islands.
	freeNestedLayouts(tree, n);
	freeLayoutTreeAt(layoutOf(tree, n));
}

export function layoutGetYg(this l: VoidLayout): Ptr<YGNode> | null { return l.node.yg; }
export function layoutSetYg(this l: VoidLayout, yg: Ptr<YGNode> | null): void { l.node.yg = yg; }
function fitTo(laid: float32, given: float32, mode: MeasureMode): float32 {
	if (mode === "exactly") { return given; }
	const whole = Math.ceil(laid) as float32;
	return mode === "at-most" && whole > given ? given : whole;
}

interface ImageLoad {
	node: VoidNode;
	source: string;
	error: string;
}

// The size an Image's picture was asked at: whole, or the box it fills in the screen's own pixels.
interface ImageAsk {
	url: string;
	waiting: boolean;
	mode: string;
	width: number;
	height: number;
}

const ASK_LARGER = 1.2;
const ASK_SMALLER = 0.5;

function sizeOptions(ask: ImageAsk): ImageLoadOptions {
	if (ask.width === 0) { return {}; }
	return { maxWidth: ask.width as int32, maxHeight: ask.height as int32, fit: ask.mode === "cover" ? "cover" : "contain" };
}

function wholeFile(entry: ImageEntry, ask: ImageAsk): boolean {
	if (ask.width === 0 || entry.url === entry.fileUrl) { return true; }
	const narrower = entry.width < ask.width;
	const shorter = entry.height < ask.height;
	return ask.mode === "cover" ? narrower || shorter : narrower && shorter;
}

// React Native's RCTShouldReloadImageForSizeChange (Libraries/Image/RCTImageView.mm:26 @693e9628e8c).
function outgrown(ask: ImageAsk, width: number, height: number): boolean {
	const across = width / ask.width;
	const down = height / ask.height;
	return across > ASK_LARGER || across < ASK_SMALLER || down > ASK_LARGER || down < ASK_SMALLER;
}

const UNDER_CHILDREN: int32 = -2147483647;
const SQUARE: CornerRadii = { topLeft: 0.0, topRight: 0.0, bottomRight: 0.0, bottomLeft: 0.0 };

function fitOf(mode: string): ObjectFit {
	if (mode === "cover") { return ObjectFit.Cover; }
	if (mode === "contain") { return ObjectFit.Contain; }
	if (mode === "stretch" || mode === "repeat") { return ObjectFit.Fill; }
	if (mode === "center") { return ObjectFit.ScaleDown; }
	throw new Error(`void host: Image resizeMode "${mode}" is not cover, contain, stretch, center or repeat`);
}

function imagePath(uri: string): string {
	if (uri.startsWith("file://")) { return uri.substring(7); }
	if (uri.indexOf("://") >= 0) {
		throw new Error(`void host: Image source "${uri}" is a remote URI, and a Void area loads only files; give a path`);
	}
	return uri;
}

// Images not yet reported: one counts from the moment its source is set until its onLoad or onError fires, at the layout
// after its load settles.
let unsettledImages: int32 = 0;
// Nodes that draw in the font behind their own: one counts until it is laid out again in the font that came.
let unsettledFonts: int32 = 0;
countImageLoads((): int32 => unsettledImages + unsettledFonts);
const _whenMemoryIsLow = memoryWarnings.add((state: string): void => { imageCache().clearIdle(); });

function openImage(url: string, options: ImageLoadOptions): Result<ImageTexture, string> {
	const entry = loadImage(url, options);
	defer entry.releaseImage();
	if (entry.loadState() === LoadState.Failed) { return Result.err(entry.error); }
	const made = imageTexture(entry);
	return made.ok ? Result.ok(made.value) : Result.err(made.error.toString());
}

function dropImage(n: VoidNode): void {
	const held = n.image;
	n.image = null;
	if (held !== null) { (held as ImageTexture).releaseTexture(); }
}

function dropAwaitedImage(n: VoidNode): void {
	const ask = n.imageAsk;
	if (ask !== null && ask.waiting) {
		ask.waiting = false;
		unsettledImages -= 1;
	}
	const held = n.awaitedImage;
	n.awaitedImage = null;
	if (held === null) { return; }
	unsettledImages -= 1;
	(held as ImageTexture).releaseTexture();
}

function wrapOf(a: TextAffinity): WrapAffinity {
	return a === TextAffinity.Upstream ? WrapAffinity.Upstream : WrapAffinity.Downstream;
}

function truncateMode(mode: string): Truncate {
	if (mode === "tail") { return Truncate.End; }
	if (mode === "head") { return Truncate.Start; }
	if (mode === "middle") { return Truncate.Middle; }
	throw new Error(`void host: ellipsizeMode ${mode} has no Void truncation; head, middle and tail are supported`);
}

// A word wider than its box breaks, as in React Native's Text and React Native Web's `wordWrap: 'break-word'`.
function linesOf(n: VoidNode): LineOptions {
	return { ...PLAIN_LINES, truncate: n.maxLines > 0 ? n.ellipsize : Truncate.None, maxLines: n.maxLines > 1 ? n.maxLines : 0, wordBreak: true };
}

// Void stops the program on a break outside the text, and a flush may bring the text and its breaks one after the other.
function breaksWithin(n: VoidNode, label: NodeRef): int32[] {
	const units = label.text().length;
	return n.shapingBreaks.filter((at: int32): boolean => at < units);
}

function setLines(label: NodeRef, n: VoidNode): void {
	const lines = linesOf(n);
	label.setTruncate(lines.truncate);
	label.setMaxLines(lines.maxLines);
	label.setWordBreak(lines.wordBreak);
}

function measureParagraph(n: VoidNode, width: float32, widthMode: MeasureMode, height: float32, heightMode: MeasureMode): MeasureSize {
	const held = n.bareText !== null ? n.ref : n.para;
	if (held === null || n.cell > 0.0 || n.cellWidths.length > 0) {
		return { width: widthMode === "exactly" ? width : 0.0, height: heightMode === "exactly" ? height : 0.0 };
	}
	const label = held as NodeRef;
	const oneRow = n.maxLines === 1;
	const wrap: float32 = widthMode === "undefined" || oneRow ? 0.0 : width;
	const style = { ...label.textStyle(), maxWidth: wrap };
	const breaks = breaksWithin(n, label);
	const shaped = shapeText(label.text(), style, n.runs, breaks);
	if (!shaped.ok) { throw new Error(`void host: a Text could not lay out "${label.text()}": ${shaped.error.toString()}`); }
	const laid = wrapText(shaped.value, style, linesOf(n));
	const laidHeight: float32 = oneRow && laid.lines.length > 0 ? laid.lines[0].height : laid.height;
	return { width: fitTo(laid.width, width, widthMode), height: fitTo(laidHeight, height, heightMode) };
}

// A field is as high as its text and one row at least, and as wide, with room for the caret (RN's TextInputShadowNode).
function measureField(n: VoidNode, label: NodeRef, width: float32, widthMode: MeasureMode, height: float32, heightMode: MeasureMode): MeasureSize {
	const wrap: float32 = n.fieldRows && widthMode !== "undefined" ? Math.max(width - CARET_WIDTH, 1.0) : 0.0;
	const style = { ...label.textStyle(), maxWidth: wrap };
	const shaped = shapeText(label.text(), style, [], []);
	if (!shaped.ok) { throw new Error(`void host: a TextInput could not lay out its text: ${shaped.error.toString()}`); }
	const laid = wrapText(shaped.value, style, { ...PLAIN_LINES, wordBreak: n.fieldRows });
	const high: float32 = Math.max(laid.height, label.lineBoxAt(0).height);
	return { width: fitTo(laid.width + CARET_WIDTH, width, widthMode), height: fitTo(high, height, heightMode) };
}

export function layoutGetMeasure(this l: VoidLayout): LayoutMeasure | null {
	const n = l.node;
	const field = n.fieldLabel;
	if (field !== null) {
		return (width: float32, widthMode: MeasureMode, height: float32, heightMode: MeasureMode): MeasureSize =>
			measureField(n, field as NodeRef, width, widthMode, height, heightMode);
	}
	if (!n.isText && n.bareText === null) { return null; }
	return (width: float32, widthMode: MeasureMode, height: float32, heightMode: MeasureMode): MeasureSize =>
		measureParagraph(n, width, widthMode, height, heightMode);
}
// An <Svg>'s display list recorded at its frame's size, into the picture node it holds (made the first time).
function drawSvg(n: VoidNode): void {
	const list = n.svgList;
	if (list === null) { return; }
	const size = n.ref.content();
	const p = recordSvg(list as string, size.w, size.h);
	const held = n.svgPicture;
	if (held !== null) {
		(held as NodeRef).setPicture(p);
		return;
	}
	const made = n.ref.scene.picture(p, size.w, size.h);
	n.ref.addChild(made);
	n.svgPicture = made;
}

// Over the box's own colour and inside its border, as CSS paints a background image; the node's first child, under the others.
function drawGradients(n: VoidNode): void {
	const held = n.gradientPicture;
	if (n.gradients.length === 0) {
		if (held !== null) { (held as NodeRef).dispose(); }
		n.gradientPicture = null;
		return;
	}
	const s = n.style as Style;
	const size = n.ref.content();
	const edge: float32 = s.borderWidth !== null ? s.borderWidth as float32 : 0.0;
	const w: float32 = Math.max(size.w - edge * 2.0, 0.0);
	const h: float32 = Math.max(size.h - edge * 2.0, 0.0);
	const outer = cornersOf(s) ?? SQUARE;
	const corners: CornerRadii = {
		topLeft: Math.max(outer.topLeft - edge, 0.0), topRight: Math.max(outer.topRight - edge, 0.0),
		bottomRight: Math.max(outer.bottomRight - edge, 0.0), bottomLeft: Math.max(outer.bottomLeft - edge, 0.0),
	};
	const box = `${n.gradientCss as string} ${w} ${h} ${edge} ${corners.topLeft} ${corners.topRight} ${corners.bottomRight} ${corners.bottomLeft}`;
	if (held !== null && box === n.gradientBox) { return; }
	n.gradientBox = box;
	const p = recordGradients(gradientPaints(n.gradients, w, h), edge, edge, w, h, corners);
	if (held !== null) {
		(held as NodeRef).setPicture(p);
		return;
	}
	const made = n.ref.scene.picture(p, size.w, size.h);
	made.setZIndex(UNDER_CHILDREN);
	n.ref.addChildAt(made, 0);
	n.gradientPicture = made;
}

function drawSpinner(n: VoidNode, spinner: Spinner): void {
	const size = n.ref.content();
	const outer: float32 = Math.min(size.w, size.h) * 0.5;
	spinner.ring.clear();
	spinner.ring.setPosition(size.w * 0.5, size.h * 0.5);
	if (outer > SPINNER_STROKE) {
		spinner.ring.fillRing(0.0, 0.0, outer, outer - SPINNER_STROKE, 0.0, (Math.PI * 1.5) as float32, spinner.color);
	}
	spinner.ring.setVisible(spinner.animating || !spinner.hides);
}

function pill(ref: NodeRef, x: float32, y: float32, w: float32, h: float32, color: Color, shadow: string | null): void {
	const box = BoxStyle.create(CornerRadii.uniform(h * 0.5), BorderWidths.uniform(0.0), CLEAR);
	ref.setPosition(x, y);
	ref.setSize(w, h);
	ref.setColor(color);
	ref.setBoxStyle(shadow === null ? box : box.castShadows(boxShadows(shadow as string)));
}

function drawToggle(n: VoidNode, t: Toggle): void {
	const size = n.ref.content();
	const h: float32 = Math.min(size.h, size.w * 0.5);
	const y: float32 = (size.h - h) * 0.5;
	const right = t.on !== I18nManager.isRTL();
	const track = t.on ? t.trackColorOn : t.trackColorOff;
	const plainTrack = t.disabled ? "#d5d5d5" : t.on ? MATERIAL_PRIMARY + "80" : "#939393";
	const plainThumb = t.disabled ? MATERIAL_DISABLED : t.on ? MATERIAL_PRIMARY : "#fafafa";
	pill(t.track, 0.0, y + h * (1.0 - TOGGLE_TRACK) * 0.5, size.w, h * TOGGLE_TRACK, colorOf(track ?? plainTrack, "Switch track colour"), null);
	pill(t.thumb, right ? size.w - h : 0.0, y, h, h, colorOf(t.thumbColor ?? plainThumb, "Switch thumbColor"), TOGGLE_THUMB_SHADOW);
}

// The size a Switch has without one of its own, as the native hosts' controls have theirs.
function sizeToggle(flex: FlexStyle): void {
	const height = flex.height;
	if (flex.width === null) { flex.width = typeof height === "number" ? (height as float32) * 2.0 : TOGGLE_HEIGHT * 2.0; }
	if (height === null) { flex.height = TOGGLE_HEIGHT; }
}

export function layoutSetFrame(this l: VoidLayout, x: float32, y: float32, w: float32, h: float32): void {
	const n = l.node;
	const was = n.ref.content();
	n.ref.setSize(w, h);
	if (n.svgList !== null && (was.w !== w || was.h !== h)) { drawSvg(n); }
	if (n.gradients.length > 0 && (was.w !== w || was.h !== h)) { drawGradients(n); }
	if (n.spinner !== null && (was.w !== w || was.h !== h)) { drawSpinner(n, n.spinner as Spinner); }
	if (n.toggle !== null && (was.w !== w || was.h !== h)) { drawToggle(n, n.toggle as Toggle); }
	placeAt(n, x, y);
	const s = n.scroller;
	if (s !== null) { (s as NodeRef).setSize(w, h); }
	const c = n.clip;
	if (c !== null) { (c as NodeRef).setSize(w, h); }
}

// Where a wheel at hit would go, for a caller that may act only inside top: the ScrollView it would move (inside top
// or not), and whether a listener at or below top hears it.
export interface WheelReach {
	scroller: VoidNode | null;
	heard: boolean;
}

export interface FirstPointer {
	type: string;
	x: float32;
	y: float32;
	button: int32;
	pressed: boolean;
	mods: number;
	dx: float32;
	dy: float32;
	deltaMode: number;
	by: string;
}

export interface StatusBarLook {
	hidden: boolean;
	barStyle: string;
}

export interface VoidHost {
	host: Host;
	root: HostNode;
	tree: VoidTree;
	scene: Scene2D;
	close: () => void;
	clickAt: (x: float32, y: float32) => void;
	hearsFirst: (name: string) => boolean;
	pointerFirst: (name: string, at: FirstPointer) => boolean;
	// `by` is the event's pointerType, "mouse" when left out.
	pointerDown: (x: float32, y: float32, button: int32, mods?: number, by?: string) => boolean;
	pointerMove: (x: float32, y: float32, button: int32, pressed: boolean, mods?: number, movementX?: float32, movementY?: float32, by?: string) => boolean;
	pointerUp: (x: float32, y: float32, button: int32, mods?: number, by?: string) => boolean;
	// A finger's touch events, from its landing to its lift; the presses it makes come through pointerDown and pointerUp.
	fingerTouch: (phase: TouchPhase, x: float32, y: float32, mods?: number) => void;
	// The node of the responder that keeps every scroller around it from taking the touch.
	scrollBlocker: () => VoidNode | null;
	wheel: (x: float32, y: float32, dx: float32, dy: float32, deltaMode: number, mods?: number) => boolean;
	takesPointer: (n: VoidNode) => boolean;
	// Whether a <Void> at `n` hears the pointer: any but one outside the scope whose scripted event this is.
	hearsScripted: (n: VoidNode) => boolean;
	// Whether the layer lies outside `top` and covers this point with nothing over it.
	foreignOver: (layer: AreaLayer, top: VoidNode, x: float32, y: float32) => boolean;
	drop: (x: float32, y: float32, files: string[], text: string) => boolean;
	pointerLeave: () => void;
	pointerCancel: () => void;
	setLayers: (paintOrder: () => AreaLayer[]) => void;
	textInput: (text: string) => void;
	keyDown: (e: NeonEvent) => void;
	keyUp: (e: NeonEvent) => void;
	commitText: (text: string) => void;
	composeText: (text: string, cursor: int32) => void;
	pasteText: (text: string) => void;
	// Answers the clipboard it takes the place of, for one that only stands in to be put back.
	useClipboard: (clipboard: TextClipboard | null) => TextClipboard | null;
	// Hears what the focused field can do now, each time that changes; a menu then asks for one with editCommand.
	onEditCommands: (listener: (commands: EditAction[]) => void) => void;
	editCommand: (action: EditAction) => void;
	setWindowFocus: (focused: boolean) => void;
	layout: (width: float32, height: float32, pointScale?: float32) => void;
	focus: (node: VoidNode | null) => void;
	focused: () => VoidNode | null;
	imeRect: () => CaretRect | null;
	attachTextInput: (node: VoidNode, client: TextInputClient, value: TextEditingValue) => void;
	setEditingState: (node: VoidNode, value: TextEditingValue) => void;
	onDirty: (fn: () => void) => void;
	onCursor: (fn: (cursor: Cursor) => void) => void;
	// What the app's <StatusBar>s ask for; null until one is mounted, so an app without any keeps the bar its settings chose.
	statusBar: () => StatusBarLook | null;
	lockPointerThrough: (window: WindowPointerLock) => void;
	// The node that holds the pointer, after asking the window whether it still does.
	pointerLock: () => VoidNode | null;
	mutate: (body: () => void) => void;
	snapshot: () => DevNode;
	describe: (n: VoidNode) => DevNode;
	settle: (n: VoidNode) => VoidNode | null;
	laidOut: () => boolean;
	layoutPending: () => boolean;
	version: () => int32;
	hitAt: (x: float32, y: float32) => VoidNode | null;
	layerKeepsFinger: (x: float32, y: float32) => boolean;
	hitFrom: (top: VoidNode, x: float32, y: float32) => VoidNode | null;
	focusHeldOutside: (hit: VoidNode, top: VoidNode) => VoidNode | null;
	takesFocus: (n: VoidNode) => boolean;
	wheelReach: (hit: VoidNode, top: VoidNode, dx: float32, dy: float32, deltaMode: number) => WheelReach;
	guarded: (top: VoidNode, cleanup: boolean, body: () => void) => string | null;
	lastBlocked: () => string | null;
	abortGesture: () => void;
	inGesture: () => boolean;
	layerSlot: (anchor: LayerAnchor) => NodeRef | null;
	layerShown: (anchor: LayerAnchor) => boolean;
	layerAfter: (layer: AreaLayer, other: AreaLayer) => boolean;
}

function styleNum(st: FlexStyle, key: string, v: float32): void {
	if (key === "width") { st.width = v; }
	else if (key === "height") { st.height = v; }
	else if (key === "flexGrow") { st.flexGrow = v; }
	else if (key === "flexShrink") { st.flexShrink = v; }
	else if (key === "padding") { st.padding = v; }
	else if (key === "margin") { st.margin = v; }
	else if (key === "gap") { st.gap = v; }
	else if (key === "left") { st.left = v; }
	else if (key === "top") { st.top = v; }
	else if (key === "right") { st.right = v; }
	else if (key === "bottom") { st.bottom = v; }
}

function styleEnum(st: FlexStyle, key: string, v: string): void {
	if (key === "flexDirection") {
		if (v === "column") { st.flexDirection = "column"; }
		else if (v === "row") { st.flexDirection = "row"; }
		else if (v === "column-reverse") { st.flexDirection = "column-reverse"; }
		else if (v === "row-reverse") { st.flexDirection = "row-reverse"; }
	} else if (key === "justifyContent") {
		if (v === "center") { st.justifyContent = "center"; }
		else if (v === "flex-start") { st.justifyContent = "flex-start"; }
		else if (v === "flex-end") { st.justifyContent = "flex-end"; }
		else if (v === "space-between") { st.justifyContent = "space-between"; }
		else if (v === "space-around") { st.justifyContent = "space-around"; }
		else if (v === "space-evenly") { st.justifyContent = "space-evenly"; }
	} else if (key === "alignItems") {
		if (v === "center") { st.alignItems = "center"; }
		else if (v === "flex-start") { st.alignItems = "flex-start"; }
		else if (v === "flex-end") { st.alignItems = "flex-end"; }
		else if (v === "stretch") { st.alignItems = "stretch"; }
	} else if (key === "position") {
		if (v === "absolute") { st.position = "absolute"; }
		else if (v === "relative") { st.position = "relative"; }
	}
}

const LAYOUT_PASSES = 8;

const NUMERIC_KEYS = ["width", "height", "flexGrow", "flexShrink", "padding", "margin", "gap", "left", "top", "right", "bottom"];

export function parseFlexStyle(s: string): FlexStyle {
	const st: FlexStyle = {};
	for (const part of s.split(";")) {
		const kv = part.split(":");
		if (kv.length !== 2) { continue; }
		const key = kv[0].trim();
		const val = kv[1].trim();
		let numeric = false;
		for (const nk of NUMERIC_KEYS) {
			if (nk === key) { numeric = true; break; }
		}
		if (numeric) { styleNum(st, key, parseFloat(val) as float32); }
		else { styleEnum(st, key, val); }
	}
	return st;
}

// A CSS colour (svg/color.ms) → normalized rgba. Returns null for anything else so the caller leaves
// the node's existing colour alone.
const parsedColors = new Map<string, Color>();

export function parseColor(css: string): Color | null {
	const known = parsedColors.get(css);
	if (known !== undefined) { return known; }
	const c = parseColorString(css);
	if (c === null) { return null; }
	if (parsedColors.size >= 1024) { parsedColors.clear(); }
	parsedColors.set(css, c as Color);
	return c;
}

function parseColorString(css: string): Color | null {
	const parsed = parseCssColor(css);
	if (!parsed.ok) { return null; }
	const c = parsed.value;
	const scale = 255.0 as float32;
	return { r: (c.r as float32) / scale, g: (c.g as float32) / scale, b: (c.b as float32) / scale, a: c.a as float32 };
}

function num(v: number | null): float32 | null {
	if (v === null) { return null; }
	const n = v as number;
	return n as float32;
}

function dim(v: number | string | null): float32 | string | null {
	if (v === null) { return null; }
	if (typeof v === "string") { return v as string; }
	return (v as number) as float32;
}

function int(v: number | null): int32 | null {
	if (v === null) { return null; }
	return (v as number) as int32;
}

function line(v: number | string | null): int32 | string | null {
	if (v === null) { return null; }
	if (typeof v === "string") { return v as string; }
	return (v as number) as int32;
}

function position(v: StylePositionType | null): PositionType | null {
	if (v === null || v === "fixed" || v === "sticky") { return null; }
	return v;
}

function display(v: StyleDisplay | null): Display | null {
	if (v === null) { return null; }
	return match (v) {
		"flex" => "flex",
		"grid" => "grid",
		"none" => "none",
		"contents" => "contents",
		"block" | "inline" | "inline-block" | "inline-flex" => null,
	};
}

function overflow(v: StyleOverflow | null): Overflow | null {
	if (v === "visible") { return "visible"; }
	if (v === "hidden" || v === "clip") { return "hidden"; }
	if (v === "scroll") { return "scroll"; }
	return null;
}

asFlexStyleBody(0);
const TEXT_SIZE: float32 = 16.0;
const FOCUS_HANDLERS = [
	"onKeyDown", "onKeyUp", "onFocus", "onBlur", "onTextInput", "onPreedit",
	"onPointerDown", "onPointerMove", "onPointerUp", "onWheel",
];
const PRESS_HANDLERS = [
	"onPress", "onPointerDown", "onPointerMove", "onPointerUp", "onPointerEnter", "onPointerLeave", "onPointerCancel",
	"onTouchStart", "onTouchMove", "onTouchEnd", "onTouchCancel",
];
const HOVER_HANDLERS = ["onPointerMove", "onPointerEnter", "onPointerLeave"];
const DROP_HANDLERS = ["onDrop"];
const WHEEL_HANDLERS = ["onWheel"];
const WHEEL_NOTCH_POINTS: float32 = 120.0;
const CLEANUP_HANDLERS = ["onPointerCancel", "onTouchCancel", "onPointerLeave"];
export const GUARD_NESTED = "a scoped operation is already running";
const CARET_WIDTH: float32 = 1.0;
const OBSCURING = "•";
// iOS and macOS blue at the strength Flutter's text field selects with (material/text_field.dart, 0.40).
const SELECTION_COLOR: Color = rgba(0.0, 122.0 / 255.0, 1.0, 0.4);
const WHITE: Color = rgba(1.0, 1.0, 1.0, 1.0);
// The Android host's hint colour, #888888: a mid grey that reads on a light or a dark field.
const PLACEHOLDER_COLOR: Color = rgba(0x88 / 255.0, 0x88 / 255.0, 0x88 / 255.0, 1.0);
const CLEAR: Color = rgba(0.0, 0.0, 0.0, 0.0);
const BLACK: Color = rgba(0.0, 0.0, 0.0, 1.0);

export interface CaretRect {
	x: float32;
	y: float32;
	w: float32;
	h: float32;
}

// "x,y,w,h" from the imeRect attribute; anything else is a bug in the producer, so it fails loud.
function parseCaretRect(s: string): CaretRect {
	const p = s.split(",");
	if (p.length !== 4) { throw new Error(`void host: imeRect "${s}" is not "x,y,width,height"`); }
	return { x: parseFloat(p[0]) as float32, y: parseFloat(p[1]) as float32, w: parseFloat(p[2]) as float32, h: parseFloat(p[3]) as float32 };
}

export interface TextClipboard {
	// Whether the system took the text.
	write: (text: string) => boolean;
	// null where a paste comes as an event of the window's, as a page's does.
	read: (() => string) | null;
}

export interface TextInputClient {
	updateEditingValue: (value: TextEditingValue) => void;
	caretRect: () => CaretRect;
}

interface ClientEntry {
	node: VoidNode;
	client: TextInputClient;
	value: TextEditingValue;
}

// What a press takes hold of, and the row it is on when two share its end.
interface Taken {
	range: TextRange;
	affinity: TextAffinity;
}

interface FieldDrag {
	field: Field;
	grain: SelectionGrain;
	anchor: TextRange;
}

interface Field {
	node: VoidNode;
	box: NodeRef;
	label: NodeRef;
	rows: boolean;
	committed: string;
	caret: int32;
	affinity: WrapAffinity;
	// Where the caret stood when it began to move from row to row, which a shorter row on the way does not change.
	goalX: float32 | null;
	movingRows: boolean;
	selected: TextRange;
	reported: TextRange;
	settled: TextEditingValue;
	history: UndoHistory;
	restoring: boolean;
	color: Color;
	placeholder: string;
	placeholderColor: Color;
	secret: boolean;
	editable: boolean;
	blurOnSubmit: boolean;
	maxLength: int32;
	controlled: boolean;
	touched: boolean;
}

function live(node: HostNode, op: string): VoidNode {
	const n = node as VoidNode;
	if (n.disposed) { throw new Error(`void host: ${op} on a node that was removed and freed`); }
	return n;
}

function within(tree: VoidTree, node: VoidNode, top: VoidNode): boolean {
	let cur: VoidNode | null = node;
	while (cur !== null) {
		if (cur === top) { return true; }
		cur = tree.parentOf(cur as VoidNode);
	}
	return false;
}

function paintsAfterSlot(tree: VoidTree, node: VoidNode, slot: VoidNode): boolean {
	const upper: VoidNode[] = [];
	const lower: VoidNode[] = [];
	for (let cur: VoidNode | null = node; cur !== null; cur = tree.parentOf(cur as VoidNode)) { upper.push(cur as VoidNode); }
	for (let cur: VoidNode | null = slot; cur !== null; cur = tree.parentOf(cur as VoidNode)) { lower.push(cur as VoidNode); }
	let i = upper.length - 1;
	let j = lower.length - 1;
	if (upper[i] !== lower[j]) { return false; }
	while (i > 0 && j > 0 && upper[i - 1] === lower[j - 1]) {
		i -= 1;
		j -= 1;
	}
	if (i === 0 || j === 0) { return false; }
	const order = tree.paintOrderOf(upper[i]);
	return order.indexOf(upper[i - 1]) > order.indexOf(lower[j - 1]);
}

// RN's pointerEvents: "none" hides the node and its subtree, "box-none" only the node, "box-only" only its children.
function pointerMode(n: VoidNode): string {
	if (n.style === null) { return "auto"; }
	const m = (n.style as Style).pointerEvents;
	if (m === null) { return "auto"; }
	const mode = m as string;
	if (mode !== "auto" && mode !== "none" && mode !== "box-none" && mode !== "box-only") {
		throw new Error(`void host: pointerEvents "${mode}" is not auto, none, box-none or box-only`);
	}
	return mode;
}

// Whether pointerEvents, its own and that of every View around it, leaves the node a pointer target: what a hit test
// finds on its way down, for a listener the hit test does not reach (a <Void>'s own area, a scene's layer).
function takesPointer(tree: VoidTree, n: VoidNode): boolean {
	const own = pointerMode(n);
	if (own === "none" || own === "box-none") { return false; }
	let up = tree.parentOf(n);
	while (up !== null) {
		const mode = pointerMode(up as VoidNode);
		if (mode === "none" || mode === "box-only") { return false; }
		up = tree.parentOf(up as VoidNode);
	}
	return true;
}

let hitVisits: int32 = 0;

// The nodes a hit test has visited since the process began, so a test can pin that a move walks O(depth), not O(nodes).
export function hitVisitCount(): int32 {
	return hitVisits;
}

// UIKit's hitTest:withEvent: and RN Android's TouchTargetHelper prune before descending: a display: "none" subtree is
// skipped, and a node that clips (overflow hidden or a ScrollView) is entered only when the point is in its box. A child
// drawn outside a parent that does not clip still hits, as on the web.
function deepestAt(tree: VoidTree, n: VoidNode, x: float32, y: float32, accepts: ((n: VoidNode) => boolean) | null): VoidNode | null {
	hitVisits += 1;
	const mode = pointerMode(n);
	if (mode === "none") { return null; }
	if (n.style !== null && (n.style as Style).display === "none") { return null; }
	if ((n.clip !== null || n.scroller !== null) && !n.ref.hitTest(vec2(x, y))) { return null; }
	const scrolling = n.scroll;
	if (mode !== "box-only" && (scrolling === null || !scrolling.ignoringPointer)) {
		const order = tree.paintOrderOf(n);
		for (let i = order.length - 1; i >= 0; i -= 1) {
			const c = order[i];
			if (c.disposed) { continue; }
			const hit = deepestAt(tree, c, x, y, accepts);
			if (hit !== null) { return hit; }
		}
	}
	if (mode === "box-none") { return null; }
	if (accepts !== null && !(accepts as (n: VoidNode) => boolean)(n)) { return null; }
	return n.ref.hitTest(vec2(x, y)) ? n : null;
}

function bounces(physics: ScrollPhysics | null): boolean {
	let link = physics;
	while (link !== null) {
		if (link instanceof BouncingScrollPhysics) { return true; }
		link = (link as ScrollPhysics).parent;
	}
	return false;
}

function markDisposed(tree: VoidTree, n: VoidNode): void {
	n.disposed = true;
	const p = n.position;
	if (p !== null) { p.dispose(); }
	for (const c of tree.childrenOf(n)) { markDisposed(tree, c); }
}

function applyTextPaint(label: NodeRef, s: Style): void {
	if (s.fontSize !== null) { label.setTextStyle({ ...label.textStyle(), size: s.fontSize as float32 }); }
	if (s.color !== null) {
		const c = parseColor(s.color as string);
		if (c !== null) { label.setColor(c); }
	}
}

function inheritTextPaint(child: VoidNode, parent: VoidNode): void {
	if (!child.raw && parent.style !== null && child.ref.kind() === DrawKind.Label) {
		applyTextPaint(child.ref, parent.style as Style);
		applyTextStroke(child, child.ref, parent.style as Style);
		applyTextShadow(child, child.ref, parent.style as Style);
	}
}

// A web text stroke of width w drawn under the fill (paint-order: stroke fill) shows w / 2 outside the glyph, which is
// void2d's outline: it grows outward from the edge and the fill draws over it.
// CSS text-align inside the Text's box, which flowText gives the paragraph as its maxWidth. "auto" is the start side,
// left, as the Void host lays every paragraph left to right.
function paragraphAlign(s: Style): TextAlign {
	const align = s.textAlign;
	if (align === null || align === "auto" || align === "left") { return TextAlign.Left; }
	if (align === "center") { return TextAlign.Center; }
	if (align === "right") { return TextAlign.Right; }
	throw new Error(`void host: textAlign ${align} has no Void layout; auto, left, center and right are supported`);
}

function applyTextStroke(n: VoidNode, label: NodeRef, s: Style): void {
	if ((s.textStrokeWidth === null) !== (s.textStrokeColor === null)) {
		throw new Error("void host: textStrokeWidth and textStrokeColor go together");
	}
	const width = s.textStrokeWidth === null ? 0 : s.textStrokeWidth as number;
	if (!(width >= 0.0)) { throw new Error(`void host: textStrokeWidth ${width} is not zero or above`); }
	if (width === 0.0) {
		if (n.stroked) {
			label.setOutline(0.0, CLEAR);
			n.stroked = false;
		}
		return;
	}
	const color = s.textStrokeColor as string;
	if (n.stroked && n.strokeWidth === width && n.strokeColor === color) { return; }
	when (voidTextOutline) {
		label.setOutline((width / 2.0) as float32, colorOf(color, "textStrokeColor"));
		n.stroked = true;
		n.strokeWidth = width;
		n.strokeColor = color;
	} else {
		throw new Error("void host: textStrokeWidth needs void2d's text outline; build with -d:voidTextOutline");
	}
}

// CSS text-shadow lies behind the glyphs and under the box's own filter, so it is a filter of the label, not of the
// Text's node. void2d's radius is the Gaussian sigma, as boxShadows returns it.
function applyTextShadow(n: VoidNode, label: NodeRef, s: Style): void {
	const chain: Filter[] = [];
	if (s.textShadow !== null) {
		const css = s.textShadow as string;
		const shadows = cssShadows(css, "textShadow", 3, colorOr(s.color, WHITE));
		if (shadows.length > 1) { throw new Error(`void host: textShadow "${css}" lists ${shadows.length} shadows, and a Void text casts one`); }
		for (const shadow of shadows) {
			if (shadow.inset) { throw new Error(`void host: textShadow "${css}" is inset, which CSS has for a boxShadow only`); }
			chain.push(dropShadowFilter(shadow.color, shadow.blur, shadow.offsetX, shadow.offsetY));
		}
	}
	if (chain.length === 0 && !n.shadowed) { return; }
	label.setFilters(chain);
	n.shadowed = chain.length > 0;
}

// CSS turns, scales and moves a box about its centre, after layout and without moving its layout frame: the void2d
// node pivots on half its size and sits that far past its frame's origin, and onLayout reads the frame back.
// A list with perspective, rotateX or rotateY tilts the View's whole subtree as one flat plane (CSS transform-style:
// flat), which void2d draws through the node's 3D transform; any other list stays on the 2D pivot.
function tilts(css: string): boolean {
	return css.indexOf("perspective(") >= 0 || css.indexOf("rotateX(") >= 0 || css.indexOf("rotateY(") >= 0;
}

function centredOnly(s: Style): void {
	const origin = s.transformOrigin;
	if (origin !== null && origin !== "center" && origin !== "50% 50%") {
		throw new Error(`void host: transformOrigin "${origin}"; Void turns a View about its centre only`);
	}
}

function transformOf(s: Style): NativeTransform | null {
	if (s.transform === null || tilts(s.transform as string)) { return null; }
	centredOnly(s);
	const t = nativeTransform(s.transform);
	const still = t.scaleX === 1.0 && t.scaleY === 1.0 && t.translateX === 0.0 && t.translateY === 0.0 && t.rotate === 0.0;
	return still ? null : t;
}

function layoutOrigin(n: VoidNode): Vec2 {
	const l = n.ref.local();
	const t = n.transform;
	if (t === null) { return vec2(l.x, l.y); }
	return vec2(l.x - l.pivotX - (t as NativeTransform).translateX, l.y - l.pivotY - (t as NativeTransform).translateY);
}

function placeAt(n: VoidNode, x: float32, y: float32): void {
	const t = n.transform;
	if (t === null) {
		n.ref.setPosition(x, y);
		const tilt = n.transform3d;
		if (tilt !== null) {
			const c = n.ref.content();
			const hw = c.w * 0.5;
			const hh = c.h * 0.5;
			n.ref.setTransform3d(transformMatrix(`translate(${hw}px, ${hh}px) ${tilt as string} translate(${-hw}px, ${-hh}px)`));
		}
		return;
	}
	const m = t as NativeTransform;
	const c = n.ref.content();
	const hw: float32 = c.w * 0.5;
	const hh: float32 = c.h * 0.5;
	n.ref.setPivot(hw, hh).setRotation((m.rotate * Math.PI / 180.0) as float32).setScaleX(m.scaleX).setScaleY(m.scaleY)
		.setPosition(x + hw + m.translateX, y + hh + m.translateY);
}

function applyTransform(n: VoidNode, s: Style): void {
	const next = transformOf(s);
	const tilt = s.transform !== null && tilts(s.transform as string) ? s.transform as string : null;
	if (tilt !== null) { centredOnly(s); }
	if (next === null && n.transform === null && tilt === n.transform3d) { return; }
	const at = layoutOrigin(n);
	n.transform = next;
	if (next === null) { n.ref.setPivot(0.0, 0.0).setRotation(0.0).setScaleX(1.0).setScaleY(1.0); }
	if (tilt === null && n.transform3d !== null) { n.ref.setTransform3d(null); }
	n.transform3d = tilt;
	placeAt(n, at.x, at.y);
}

// A colour step's rows (out R, G, B over in r, g, b, offset) as void2d's Mat4, whose m{in}{out} weighs input channel
// `in` into output `out` (effect.ms colorMatrixAlphaMask), with the offsets as the step's add.
function colorStepFilter(step: FilterStep): Filter {
	const r = step.matrix;
	const m: Mat4 = {
		m11: r[0] as float32, m12: r[4] as float32, m13: r[8] as float32, m14: 0.0,
		m21: r[1] as float32, m22: r[5] as float32, m23: r[9] as float32, m24: 0.0,
		m31: r[2] as float32, m32: r[6] as float32, m33: r[10] as float32, m34: 0.0,
		m41: 0.0, m42: 0.0, m43: 0.0, m44: 1.0,
	};
	return colorMatrixFilter(m, rgba(r[3] as float32, r[7] as float32, r[11] as float32, 0.0));
}

// CSS filter on the View's composited subtree, as void2d's filter chain draws it, in the order written.
function applyFilter(n: VoidNode, s: Style): void {
	const css = s.filter;
	if (css === n.filterCss) { return; }
	const chain: Filter[] = [];
	for (const step of cssFilterSteps(css)) {
		if (step.kind === FilterStepKind.Color) { chain.push(colorStepFilter(step)); }
		else if (step.kind === FilterStepKind.Blur) { chain.push(blurFilter(step.radius as float32)); }
		else {
			chain.push(dropShadowFilter(colorOf(step.color, "filter drop-shadow"), step.radius as float32, step.dx as float32, step.dy as float32));
		}
	}
	n.ref.setFilters(chain);
	n.filterCss = css;
}

function zIndexOf(s: Style): int32 {
	return s.zIndex !== null ? (s.zIndex as number) as int32 : 0;
}

export function applyPaint(n: VoidNode, s: Style): void {
	const ref = n.ref;
	ref.setVisible(s.display !== "none");
	applyTransform(n, s);
	applyFilter(n, s);
	ref.setAlpha(s.opacity !== null ? s.opacity as float32 : 1.0);
	ref.setZIndex(zIndexOf(s));
	const k = ref.kind();
	if (k === DrawKind.Label) {
		applyTextPaint(ref, s);
		applyTextStroke(n, ref, s);
	}
	const bg = s.backgroundColor;
	if (bg !== null) {
		const c = parseColor(bg as string);
		if (c !== null) {
			if (k !== DrawKind.Group && k !== DrawKind.Rect) { throw new Error(`void host: backgroundColor on a ${k.toString()} node; Void paints a background on a plain view only`); }
			ref.setBackground(c);
		}
	} else if (k === DrawKind.Rect) {
		ref.clearBackground();
	}
	const box = boxStyleOf(s);
	if (box !== null) {
		const now = ref.kind();
		if (now !== DrawKind.Group && now !== DrawKind.Rect) {
			throw new Error(`void host: a border, borderRadius or boxShadow on a ${now.toString()} node; Void paints them on a plain view only`);
		}
		ref.setBoxStyle(box as BoxStyle);
		n.boxed = true;
	} else if (n.boxed) {
		if (ref.kind() === DrawKind.Rect) { ref.setBoxStyle(BoxStyle.create(CornerRadii.uniform(0.0), BorderWidths.uniform(0.0), CLEAR)); }
		n.boxed = false;
	}
	applyGradients(n, s);
}

function applyGradients(n: VoidNode, s: Style): void {
	const css = s.backgroundImage;
	if (css !== n.gradientCss) {
		const gradients = cssGradients(css);
		const k = n.ref.kind();
		if (gradients.length > 0 && k !== DrawKind.Group && k !== DrawKind.Rect) {
			throw new Error(`void host: backgroundImage "${css as string}" on a <${n.tag}>; Void paints a background on a plain view only`);
		}
		const draws = gradients.length > 0 || n.gradients.length > 0;
		n.gradientCss = css;
		n.gradients = gradients;
		if (!draws) { return; }
	}
	if (n.gradients.length > 0 || n.gradientPicture !== null) { drawGradients(n); }
}

function colorOf(css: string, field: string): Color {
	const c = parseColor(css);
	if (c === null) { throw new Error(`void host: ${field} "${css}" is not a CSS colour`); }
	return c as Color;
}

// A corner's own radius, else its logical one, else borderRadius, as React Native resolves them (view/primitives.h:241 @693e9628e8c).
function cornersOf(s: Style): CornerRadii | null {
	const rtl = I18nManager.isRTL();
	const topLeft = s.borderTopLeftRadius ?? (rtl ? s.borderTopEndRadius : s.borderTopStartRadius) ?? s.borderRadius;
	const topRight = s.borderTopRightRadius ?? (rtl ? s.borderTopStartRadius : s.borderTopEndRadius) ?? s.borderRadius;
	const bottomRight = s.borderBottomRightRadius ?? (rtl ? s.borderBottomStartRadius : s.borderBottomEndRadius) ?? s.borderRadius;
	const bottomLeft = s.borderBottomLeftRadius ?? (rtl ? s.borderBottomEndRadius : s.borderBottomStartRadius) ?? s.borderRadius;
	if (topLeft === null && topRight === null && bottomRight === null && bottomLeft === null) { return null; }
	return {
		topLeft: (topLeft ?? 0) as float32, topRight: (topRight ?? 0) as float32,
		bottomRight: (bottomRight ?? 0) as float32, bottomLeft: (bottomLeft ?? 0) as float32,
	};
}

function boxStyleOf(s: Style): BoxStyle | null {
	const corners = cornersOf(s);
	if (s.borderWidth === null && corners === null && s.borderColor === null && s.boxShadow === null) { return null; }
	const width: float32 = s.borderWidth !== null ? s.borderWidth as float32 : 0.0;
	const color = s.borderColor !== null ? colorOf(s.borderColor as string, "borderColor") : BLACK;
	const box = BoxStyle.create(corners ?? SQUARE, BorderWidths.uniform(width), color);
	return s.boxShadow !== null ? box.castShadows(boxShadows(s.boxShadow as string)) : box;
}

function splitOutsideParens(text: string, sep: string): string[] {
	const out: string[] = [];
	let depth = 0;
	let start = 0;
	for (let i = 0; i < text.length; i++) {
		const c = text.charAt(i);
		if (c === "(") { depth += 1; }
		else if (c === ")") { depth -= 1; }
		else if (c === sep && depth === 0) {
			out.push(text.substring(start, i));
			start = i + 1;
		}
	}
	out.push(text.substring(start, text.length));
	return out;
}

function cssLength(word: string): float32 | null {
	const bare = word.endsWith("px") ? word.substring(0, word.length - 2) : word;
	let digits = 0;
	for (let i = 0; i < bare.length; i++) {
		const c = bare.charAt(i);
		if (c >= "0" && c <= "9") { digits += 1; }
		else if (c !== "." && !(c === "-" && i === 0)) { return null; }
	}
	return digits > 0 ? parseFloat(bare) as float32 : null;
}

// CSS box-shadow, one shadow per comma: "x y [blur [spread]] [colour] [inset]". CSS's blur radius is
// twice the Gaussian sigma void2d's BoxShadow takes.
function boxShadows(css: string): BoxShadow[] {
	return cssShadows(css, "boxShadow", 4, BLACK);
}

function cssShadows(css: string, field: string, most: int32, uncoloured: Color): BoxShadow[] {
	const out: BoxShadow[] = [];
	if (css.trim() === "" || css.trim() === "none") { return out; }
	for (const layer of splitOutsideParens(css, ",")) {
		const lengths: float32[] = [];
		let inset = false;
		let color: Color = uncoloured;
		for (const word of splitOutsideParens(layer.trim(), " ")) {
			if (word === "") { continue; }
			if (word === "inset") {
				inset = true;
				continue;
			}
			const len = cssLength(word);
			if (len !== null) {
				lengths.push(len as float32);
				continue;
			}
			color = colorOf(word, field);
		}
		if (lengths.length < 2 || lengths.length > most) {
			throw new Error(`void host: ${field} "${css}" needs two to ${most === 4 ? "four lengths per shadow (x y [blur [spread]])" : "three lengths per shadow (x y [blur])"}`);
		}
		if (lengths.length > 2 && lengths[2] < 0.0) { throw new Error(`void host: ${field} "${css}" has a negative blur`); }
		out.push({
			color, inset,
			offsetX: lengths[0], offsetY: lengths[1],
			blur: lengths.length > 2 ? lengths[2] / 2.0 : 0.0,
			spread: lengths.length > 3 ? lengths[3] : 0.0,
		});
	}
	return out;
}

function colorOr(css: string | null, fallback: Color): Color {
	if (css === null) { return fallback; }
	const c = parseColor(css as string);
	return c !== null ? c as Color : fallback;
}

function lineColor(s: Style, line: string, color: Color): Color {
	const d = s.textDecorationLine;
	return d !== null && (d as string).indexOf(line) >= 0 ? color : CLEAR;
}

// A data span's run, read straight from its own style over the Text's, with no merged Style built.
function spanRun(text: string, own: Style, base: Style, font: FontId, baseColor: Color): TextRun {
	if ((own.textStrokeWidth !== null && own.textStrokeWidth !== base.textStrokeWidth) || (own.textStrokeColor !== null && own.textStrokeColor !== base.textStrokeColor)) {
		throw new Error("void host: a span changes its text stroke, and a Void paragraph has one outline; set textStrokeWidth and textStrokeColor on the Text");
	}
	const color = colorOr(own.color !== null ? own.color : base.color, baseColor);
	if (own.textShadow !== null && own.textShadow !== base.textShadow) {
		throw new Error("void host: a span changes its text shadow, and a Void paragraph casts one; set textShadow on the Text");
	}
	const bg = own.backgroundColor !== null ? own.backgroundColor : base.backgroundColor;
	if (bg !== null && base.textShadow !== null) {
		throw new Error("void host: a span with a background in a Text with a textShadow; Void would cast the background's shadow too");
	}
	const deco: Style = own.textDecorationLine !== null ? own : base;
	const line = own.textDecorationStyle !== null ? own.textDecorationStyle : base.textDecorationStyle;
	const decoCss = own.textDecorationColor !== null ? own.textDecorationColor : base.textDecorationColor;
	const decoColor = decoCss !== null ? colorOf(decoCss as string, "textDecorationColor") : color;
	return {
		len: text.length as int32, font, size: own.fontSize !== null ? own.fontSize as float32 : 0.0, color, background: colorOr(bg, CLEAR),
		underline: lineColor(deco, "underline", decoColor), underlineStyle: underlineStyleOf(line),
		strikethrough: lineColor(deco, "line-through", decoColor), overline: lineColor(deco, "overline", decoColor),
	};
}

function underlineStyleOf(line: TextDecorationStyle | null): UnderlineStyle {
	if (line === null) { return UnderlineStyle.Solid; }
	return match (line as TextDecorationStyle) {
		"solid" => UnderlineStyle.Solid,
		"double" => UnderlineStyle.Double,
		"dotted" => UnderlineStyle.Dotted,
		"dashed" => UnderlineStyle.Dashed,
		"wavy" => UnderlineStyle.Wavy,
	};
}

function decorated(s: Style): boolean {
	const d = s.textDecorationLine;
	return d !== null && d !== "none";
}

function sizeAdjustOf(adjust: FontSizeAdjust | null): SizeAdjust {
	if (adjust === null) { return SizeAdjust.None; }
	return match (adjust as FontSizeAdjust) {
		"none" => SizeAdjust.None,
		"from-font" => SizeAdjust.ExHeight,
		"ex-height from-font" => SizeAdjust.ExHeight,
		"cap-height from-font" => SizeAdjust.CapHeight,
		"ic-width from-font" => SizeAdjust.IcWidth,
	};
}

interface ResolvedFont {
	family: string;
	weight: int32;
	italic: boolean;
	sizeAdjust: SizeAdjust;
	id: FontId;
}

export { familyFont } from "./fontFaces";

export function createVoidHost(): VoidHost {
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), DEFAULT_FONT);
}

export function createVoidHostWith(
	scene: Scene2D,
	font: FontId,
	defaultFamily: string | null = null,
	scene2dScope: boolean = false,
): VoidHost {
	const rootDirection: Direction = I18nManager.isRTL() ? "rtl" : "ltr";
	const ownFace: AreaFace = { font, family: defaultFamily, declaredBy: null };
	const events: EventEntry[] = [];
	const clients: ClientEntry[] = [];
	const fields: Field[] = [];
	const clicks = new ClickSeries();
	let fieldDrag: FieldDrag | null = null;
	const scrollers: VoidNode[] = [];
	let laidScale: float32 = 1.0;
	const modals: VoidNode[] = [];
	const images: VoidNode[] = [];
	let loads: ImageLoad[] = [];
	const tree = new VoidTree();
	const root = new VoidNode(scene.group());
	tree.enter(root);
	root.flex = {};
	scene.add(root.ref);
	let focusedNode: VoidNode | null = null;
	let windowFocused = true;
	let dirtyListener: (() => void) | null = null;
	let cursorListener: ((cursor: Cursor) => void) | null = null;
	let statusBar: StatusBarLook | null = null;
	let pointerLock: AreaPointerLock | null = null;

	// A frame has been asked for and its layout has not come. The scene's own dirt cannot stand for it: a font another
	// host resolves or a texture that is replaced marks this scene too, and asks for no frame.
	let signaled = false;
	let sceneChangePending = false;

	let layoutStale = true;

	// Bumped by every change the host makes or is told of, and by each layout pass: a reader that sees the same number
	// knows nothing under the host changed since it last read. A change may bump it without changing what a reader sees.
	let version: int32 = 0;

	const wokePaint = (): void => {
		version += 1;
		if (signaled || dirtyListener === null) { return; }
		if (sceneChangePending || scene.isDirty()) {
			signaled = true;
			(dirtyListener as () => void)();
		}
	};

	const woke = (): void => {
		layoutStale = true;
		wokePaint();
	};

	const attached = (n: VoidNode): boolean => within(tree, n, root);

	const askLayout = (): void => {
		version += 1;
		if (signaled || dirtyListener === null) { return; }
		signaled = true;
		(dirtyListener as () => void)();
	};

	let guardTop: VoidNode | null = null;
	let guardCleanup = false;
	let guardBlock: string | null = null;
	let touchSpanNode: VoidNode | null = null;
	let blocker: VoidNode | null = null;

	const owned = (n: VoidNode): boolean =>
		guardTop === null || (!n.disposed && attached(n) && within(tree, n, guardTop as VoidNode));

	const block = (what: string): void => {
		if (!guardCleanup && guardBlock === null) { guardBlock = what; }
	};

	const admits = (n: VoidNode, name: string): boolean => {
		if (guardTop === null) { return true; }
		if (guardCleanup) { return owned(n) && CLEANUP_HANDLERS.indexOf(name) >= 0; }
		if (guardBlock !== null) { return false; }
		if (owned(n)) { return true; }
		block(`<${n.tag}> ${name}`);
		return false;
	};

	let captureHeard = false;

	const admitsLayer = (slot: VoidNode | null, kind: AreaPointerKind): boolean => {
		if (guardTop === null) { return true; }
		const own = slot !== null && owned(slot as VoidNode);
		if (guardCleanup) { return own && kind === AreaPointerKind.Leave; }
		if (guardBlock !== null) { return false; }
		if (own) { return true; }
		block("an area layer");
		return false;
	};

	const fire = (n: VoidNode, name: string, e: NeonEvent): boolean => {
		const due: ((e: NeonEvent) => void)[] = [];
		for (const entry of events) {
			if (entry.node === n && entry.name === name) { due.push(entry.handler); }
		}
		for (const handler of due) {
			if (n.disposed || !admits(n, name)) { break; }
			handler(e);
		}
		return due.length > 0;
	};

	// RN's scroll event: the offset, the viewport and the content size fitScrollers measured.
	const scrollEvent = (n: VoidNode): NeonEvent => {
		const now = (n.scroller as NodeRef).scroll();
		const own = n.ref.content();
		const e = neonEvent("scroll");
		e.x = now.x;
		e.y = now.y;
		e.width = own.w;
		e.height = own.h;
		e.contentWidth = n.contentWidth > own.w ? n.contentWidth : own.w;
		e.contentHeight = n.contentHeight > own.h ? n.contentHeight : own.h;
		return e;
	};

	// The position's pixels on the void2d scroll, which Neon leaves unbounded because the position owns the clamp (Flutter's
	// viewport paints at whatever offset its position gives), and RN's onScroll after each move. The offset is paint, not a
	// layout input, so fitScrollers calling this at the end of a pass leaves the layout fresh.
	const showScroll = (n: VoidNode): void => {
		const p = n.position as ScrollPosition;
		const m = n.scroller as NodeRef;
		const from = m.scroll();
		const px = p.pixels as float32;
		if ((n.scroll as VoidScrollContext).horizontal) { m.scrollNodeTo(px, 0.0); } else { m.scrollNodeTo(0.0, px); }
		wokePaint();
		const now = m.scroll();
		if (now.x !== from.x || now.y !== from.y) { fire(n, "onScroll", scrollEvent(n)); }
	};

	const physicsOf = (n: VoidNode): ScrollPhysics =>
		n.scrollEnabled ? defaultScrollPhysics() : new NeverScrollableScrollPhysics(defaultScrollPhysics());

	const repickPhysics = (n: VoidNode): void => {
		const p = n.position as ScrollPosition;
		p.physics = physicsOf(n);
		p.didChangeViewportDimensionOrReceiveCorrection = true;
	};

	const pathFrom = (n: VoidNode | null): VoidNode[] => {
		const path: VoidNode[] = [];
		let cur = n;
		while (cur !== null) {
			path.push(cur as VoidNode);
			cur = tree.parentOf(cur as VoidNode);
		}
		return path;
	};

	const pathWithin = (n: VoidNode, top: VoidNode): VoidNode[] => {
		const path = pathFrom(n);
		return path.slice(0, path.indexOf(top) + 1);
	};

	// Input a scoped operation sends ends at the scope's root, as input pushed into a Godot SubViewport ends at that viewport.
	const inputPath = (n: VoidNode | null): VoidNode[] =>
		guardTop === null || n === null ? pathFrom(n) : pathWithin(n as VoidNode, guardTop as VoidNode);

	const fireAlong = (path: VoidNode[], name: string, e: NeonEvent): void => {
		for (const n of path) {
			if (e.propagationStopped) { return; }
			if (!n.disposed) { fire(n, name, e); }
		}
	};

	const hasHandler = (n: VoidNode, name: string): boolean => {
		if (name === "onPress" && n.toggle !== null) { return true; }
		for (const entry of events) {
			if (entry.node === n && entry.name === name) { return true; }
		}
		return false;
	};

	const clientOf = (n: VoidNode): ClientEntry | null => {
		for (const c of clients) {
			if (c.node === n) { return c; }
		}
		return null;
	};

	const fieldOf = (n: VoidNode): Field | null => {
		for (const f of fields) {
			if (f.node === n) { return f; }
		}
		return null;
	};

	const turnSpinner = (n: VoidNode, spinner: Spinner): void => {
		if (spinner.frame !== 0) { cancelFrame(spinner.frame); spinner.frame = 0; }
		if (!spinner.animating || n.disposed) { return; }
		spinner.frame = requestFrame((time: number): void => {
			spinner.frame = 0;
			if (n.disposed) { return; }
			spinner.ring.setRotation((((time as float64) % SPINNER_TURN_MS) / SPINNER_TURN_MS * Math.PI * 2.0) as float32);
			woke();
			turnSpinner(n, spinner);
		});
	};

	const spinnerOf = (n: VoidNode, name: string): Spinner => {
		const held = n.spinner;
		if (held === null) { throw new Error(`void host: ${name} belongs on an ActivityIndicator, not a <${n.tag}>`); }
		return held as Spinner;
	};

	// Whether name is one a Switch reads; a null value puts its default back.
	const setToggle = (n: VoidNode, name: string, value: string | null): boolean => {
		const t = n.toggle;
		if (t === null) { return false; }
		if (name === "value") { t.on = value === "true"; }
		else if (name === "disabled") { t.disabled = value === "true"; }
		else if (name === "thumbColor") { t.thumbColor = value; }
		else if (name === "trackColorOn") { t.trackColorOn = value; }
		else if (name === "trackColorOff") { t.trackColorOff = value; }
		else { return false; }
		drawToggle(n, t);
		return true;
	};

	// A Switch is controlled: the press reports the flip, and it is drawn when value follows.
	const pressToggle = (n: VoidNode, t: Toggle, timeStamp: number): void => {
		if (t.disabled) { return; }
		const change = neonEvent("valuechange");
		change.value = t.on ? "false" : "true";
		change.timeStamp = timeStamp;
		fire(n, "onValueChange", change);
	};

	const placeholderField = (n: VoidNode, name: string): Field => {
		const f = fieldOf(n);
		if (f === null) { throw new Error(`void host: ${name} belongs on a TextInput, not a <${n.tag}>`); }
		return f as Field;
	};

	const focusable = (n: VoidNode): boolean => {
		if (clientOf(n) !== null || n.focusAttr) { return true; }
		for (const name of FOCUS_HANDLERS) {
			if (hasHandler(n, name)) { return true; }
		}
		return false;
	};

	const contains = (n: VoidNode, x: float32, y: float32): boolean => {
		return n.ref.hitTest(vec2(x, y));
	};

	const showCaret = (f: Field): void => {
		const lit = windowFocused && focusedNode === f.node;
		const { start, end } = f.selected;
		f.label.setSelectionRange({ start, length: lit ? end - start : 0 }, SELECTION_COLOR);
		f.label.setCursorIndex(lit && start === end ? f.caret : -1, f.color, f.affinity);
	};

	let editListener: ((commands: EditAction[]) => void) | null = null;
	let toldCommands = "";

	const tellEditCommands = (): void => {
		if (editListener === null) { return; }
		const now: EditAction[] = [];
		const focusedField = focusedNode === null ? null : fieldOf(focusedNode as VoidNode);
		if (focusedField !== null) {
			const f = focusedField as Field;
			if (f.editable && f.history.canUndo()) { now.push(EditAction.Undo); }
			if (f.editable && f.history.canRedo()) { now.push(EditAction.Redo); }
			if (f.selected.start < f.selected.end && !f.secret) {
				if (f.editable) { now.push(EditAction.Cut); }
				now.push(EditAction.Copy);
			}
			if (f.editable) { now.push(EditAction.Paste); }
			if ((clientOf(f.node) as ClientEntry).value.text !== "") { now.push(EditAction.SelectAll); }
		}
		const told = now.map((a: EditAction): string => a.toString()).join(" ");
		if (told === toldCommands) { return; }
		toldCommands = told;
		(editListener as (commands: EditAction[]) => void)(now);
	};

	// Keeps the text's far edges at the box's: no room is left past its end.
	const scrollField = (f: Field, x: float32, y: float32): void => {
		const room = f.box.content();
		const right: float32 = f.rows ? 0.0 : Math.max(0.0, f.label.textWidth() + CARET_WIDTH - room.w);
		const bottom: float32 = f.rows ? Math.max(0.0, f.label.textHeight() - room.h) : 0.0;
		f.box.scrollNodeTo(Math.min(Math.max(x, 0.0), right), Math.min(Math.max(y, 0.0), bottom));
	};

	// The text scrolls as little as shows the caret (Flutter's _getOffsetToRevealCaret, widgets/editable_text.dart:4119-4162
	// @f101991).
	const revealCaret = (f: Field): void => {
		const room = f.box.content();
		if (room.w <= 0.0 || focusedNode !== f.node) { return; }
		const x = f.label.xForIndex(f.caret, f.affinity);
		const row = f.label.lineBoxAt(f.caret, f.affinity);
		const from = f.box.scroll();
		scrollField(f,
			Math.min(Math.max(from.x, x + CARET_WIDTH - room.w), x),
			Math.min(Math.max(from.y, row.top + row.height - room.h), row.top));
	};

	const showField = (f: Field, v: TextEditingValue): void => {
		const hint = v.text === "" && f.placeholder !== "";
		const text = hint ? f.placeholder : f.secret ? OBSCURING.repeat(v.text.length) : v.text;
		if (f.label.labelText() !== text) {
			f.label.setText(text);
			if (f.node.yg !== null) {
				markLayoutDirty(layoutOf(tree, f.node));
				askLayout();
			}
		}
		f.label.setColor(hint ? f.placeholderColor : f.color);
		const caret = extentOf(v.selection);
		f.caret = hint ? 0 : caret.offset;
		f.affinity = wrapOf(caret.affinity);
		if (!f.movingRows) { f.goalX = null; }
		f.selected = rangeOf(v.selection);
		showCaret(f);
		revealCaret(f);
	};

	const setValue = (c: ClientEntry, v: TextEditingValue): void => {
		if (guardTop !== null && (guardCleanup || guardBlock !== null || !owned(c.node))) {
			block(`<${c.node.tag}> text`);
			return;
		}
		c.value = v;
		c.client.updateEditingValue(v);
		woke();
	};

	const focusableAlong = (path: VoidNode[]): VoidNode | null => {
		for (const n of path) {
			if (focusable(n)) { return n; }
		}
		return null;
	};

	const focusHeldOutside = (top: VoidNode): VoidNode | null => {
		const held = focusedNode;
		if (held === null || within(tree, held as VoidNode, top)) { return null; }
		const n = held as VoidNode;
		const takesText = clientOf(n) !== null || fieldOf(n) !== null || hasHandler(n, "onTextInput") || hasHandler(n, "onPreedit");
		const losesIt = hasHandler(n, "onBlur") || (takesText && !within(tree, top, n));
		return losesIt ? held : null;
	};

	// A press is on what its field shows, so its focus moves nothing before the press is placed.
	let pressing = false;

	const focus = (n: VoidNode | null): void => {
		if (n === focusedNode) { return; }
		if (guardTop !== null) {
			if (n === null && !owned(focusedNode as VoidNode)) { return; }
			if (guardCleanup || guardBlock !== null || focusHeldOutside(guardTop as VoidNode) !== null || (n !== null && !owned(n as VoidNode))) {
				block(`focus of <${(n !== null ? n as VoidNode : focusedNode as VoidNode).tag}>`);
				return;
			}
		}
		const old = focusedNode;
		focusedNode = n;
		if (old !== null) {
			fire(old as VoidNode, "onBlur", neonEvent("blur"));
			const of = fieldOf(old as VoidNode);
			if (of !== null) { showCaret(of as Field); }
		}
		if (n !== null) {
			fire(n as VoidNode, "onFocus", neonEvent("focus"));
			if ((n as VoidNode).imeBox !== null && dirtyListener !== null) { (dirtyListener as () => void)(); }
			const nf = fieldOf(n as VoidNode);
			if (nf !== null) {
				showCaret(nf as Field);
				if (!pressing) { revealCaret(nf as Field); }
			}
		}
		tellEditCommands();
		woke();
	};

	// A focus asked for while the node is built off the tree waits until it is on it.
	let focusWaiting: VoidNode | null = null;

	const askFocus = (n: VoidNode): void => {
		if (attached(n)) { focus(n); } else { focusWaiting = n; }
	};

	const focusPlaced = (): void => {
		const n = focusWaiting;
		if (n === null || !attached(n as VoidNode)) { return; }
		focusWaiting = null;
		focus(n);
	};

	const select = (f: Field, v: TextEditingValue, s: EditSelection): void => {
		f.reported = rangeOf(s);
		setValue(clientOf(f.node) as ClientEntry, withSelection(v, s));
	};

	// The caret keeps its distance from the end of a text the app replaces (RCTTextInputComponentView.mm:766-780 @693e9628e8c).
	const fill = (f: Field, text: string): void => {
		if (f.committed === text) { return; }
		f.committed = text;
		const old = (clientOf(f.node) as ClientEntry).value;
		const at = text.length - (old.text.length - rangeOf(old.selection).end);
		select(f, editingValue(text), caretAt(position(Math.min(Math.max(at, 0), text.length))));
	};

	// Whether name is a TextInput's own; a null value puts its default back.
	const setFieldProp = (n: VoidNode, name: string, value: string | null): boolean => {
		const found = fieldOf(n);
		if (found === null) { return false; }
		const f = found as Field;
		if (name === "secureTextEntry") {
			f.secret = value === "true";
			showField(f, (clientOf(n) as ClientEntry).value);
		}
		else if (name === "defaultValue") { if (!f.controlled && !f.touched) { fill(f, value ?? ""); } }
		else if (name === "editable") {
			f.editable = value !== "false";
			tellEditCommands();
		}
		else if (name === "blurOnSubmit") { f.blurOnSubmit = value === null ? !f.rows : value !== "false"; }
		else if (name === "maxLength") { f.maxLength = value === null ? UNLIMITED : int32From(value as string) ?? UNLIMITED; }
		else if (name === "selection") {
			const v = (clientOf(n) as ClientEntry).value;
			if (value === null || !isEmptyRange(v.composing)) { return true; }
			const ends = (value as string).split(",");
			select(f, v, clampedSelection(v.text, int32From(ends[0]) ?? 0, int32From(ends[1]) ?? 0));
		}
		else if (name === "autoFocus") { if (value === "true" && !attached(n)) { focusWaiting = n; } }
		else { return false; }
		return true;
	};

	const attachTextInput = (node: VoidNode, client: TextInputClient, value: TextEditingValue): void => {
		if (clientOf(node) !== null) { throw new Error("attachTextInput: this node already has a text input client"); }
		clients.push({ node, client, value });
	};

	const setEditingState = (node: VoidNode, value: TextEditingValue): void => {
		const c = clientOf(node);
		if (c === null) { throw new Error("setEditingState: this node has no text input client"); }
		setValue(c as ClientEntry, value);
	};

	// The face text made here draws in when it names no family: the nearest one provided above it, else the host's.
	const faceHere = (): AreaFace => {
		const near = getOwner() !== null ? useContext(getAreaFaceContext()) : null;
		return faceNow(near, ownFace);
	};

	// A text the app gives a field nobody is typing in is where that field's history begins.
	const settleField = (f: Field, v: TextEditingValue): void => {
		if (!isEmptyRange(v.composing)) { return; }
		if (v.text !== f.settled.text && !f.restoring) {
			if (focusedNode === f.node) { f.history.record(f.settled, v, performance.now()); }
			else { f.history = new UndoHistory(v); }
		}
		f.settled = v;
	};

	const makeField = (rows: boolean): VoidNode => {
		const node = new VoidNode(scene.group());
		const box = scene.mask(0.0, 0.0);
		node.ref.addChild(box);
		const inner = scene.label("", TEXT_SIZE, WHITE);
		inner.setFont(faceHere().font);
		inner.setCursorBlinkTime(0.0);
		inner.setCursorIndex(-1, WHITE);
		if (rows) { inner.setWordBreak(true); }
		box.addChild(inner);
		node.fieldLabel = inner;
		node.fieldRows = rows;
		const f: Field = {
			node, box, label: inner, rows, committed: "", caret: 0, affinity: WrapAffinity.Upstream, goalX: null, movingRows: false,
			selected: textRange(0, 0), reported: textRange(0, 0),
			settled: editingValue(""), history: new UndoHistory(editingValue("")), restoring: false,
			color: WHITE, placeholder: "", placeholderColor: PLACEHOLDER_COLOR,
			secret: false, editable: true, blurOnSubmit: !rows, maxLength: UNLIMITED, controlled: false, touched: false,
		};
		fields.push(f);
		attachTextInput(node, {
			updateEditingValue: (v: TextEditingValue): void => {
				showField(f, v);
				settleField(f, v);
				tellEditCommands();
				if (isEmptyRange(v.composing) && v.text !== f.committed) {
					f.committed = v.text;
					f.touched = true;
					const e = neonEvent("changetext");
					e.value = v.text;
					fire(node, "onChangeText", e);
				}
				const { start, end } = rangeOf(v.selection);
				if (isEmptyRange(v.composing) && (start !== f.reported.start || end !== f.reported.end)) {
					f.reported = textRange(start, end);
					const e = neonEvent("selectionchange");
					e.value = `${start},${end}`;
					fire(node, "onSelectionChange", e);
				}
			},
			caretRect: (): CaretRect => {
				const row = f.label.lineBoxAt(f.caret, f.affinity);
				const at = f.label.local();
				const from = f.box.local();
				const by = f.box.scroll();
				return {
					x: from.x - by.x + at.x + f.label.xForIndex(f.caret, f.affinity), y: from.y - by.y + at.y + row.top,
					w: CARET_WIDTH, h: row.height,
				};
			},
		}, editingValue(""));
		return node;
	};

	const textLabel = (s: string): NodeRef => {
		const l = scene.label(s, TEXT_SIZE, WHITE);
		l.setFont(faceHere().font);
		return l;
	};

	const resolved: ResolvedFont[] = [];

	const remeasure = (n: VoidNode): void => {
		if (n.yg !== null) { markLayoutDirty(layoutOf(tree, n)); }
	};

	const fontWaits: VoidNode[] = [];
	const endFontWaits = (over: (n: VoidNode) => boolean): void => {
		for (let i = fontWaits.length - 1; i >= 0; i -= 1) {
			if (!over(fontWaits[i])) { continue; }
			fontWaits.splice(i, 1);
			unsettledFonts -= 1;
		}
	};

	const drawAgainWith = async (n: VoidNode, font: FaceFile, again: (n: VoidNode) => void): Promise<void> => {
		n.awaitedFont = font;
		if (!fontWaits.includes(n)) {
			fontWaits.push(n);
			unsettledFonts += 1;
		}
		try { await font.loaded; } catch (e) {}
		n.awaitedFont = null;
		if (n.disposed) { return; }
		again(n);
		remeasure(n);
		layoutStale = true;
		askLayout();
	};

	// A family whose file is still on its way draws in the font behind it, and `n` again once the file is in.
	const awaitFamily = (n: VoidNode, family: string | null, again: (n: VoidNode) => void): void => {
		if (n.awaitedFont !== null) { return; }
		const font = (family === null ? null : awaitedFont(n.faces, family)) ?? awaitedFace(n.face);
		if (font !== null) { const _drawn = drawAgainWith(n, font, again); }
	};

	const fontOf = (own: Style, base: Style, faces: FontFaceScope | null, plain: AreaFace): FontId => {
		const named = own.fontFamily !== null ? own.fontFamily : base.fontFamily;
		const weight = fontWeightNumber(own.fontWeight !== null ? own.fontWeight : base.fontWeight);
		const slant = own.fontStyle !== null ? own.fontStyle : base.fontStyle;
		const italic = slant === "italic";
		const adjust = own.fontSizeAdjust !== null ? own.fontSizeAdjust : base.fontSizeAdjust;
		const sizeAdjust = sizeAdjustOf(adjust);
		if (named === null && weight === 400 && !italic && sizeAdjust === SizeAdjust.None) { return plain.font; }
		const fam = named !== null ? named as string : plain.family;
		if (fam === null) {
			const adjusted = sizeAdjust !== SizeAdjust.None ? ` with fontSizeAdjust "${adjust as string}"` : "";
			throw new Error(`void host: a Text asks for weight ${weight}${italic ? " italic" : ""}${adjusted} and names no fontFamily, and this host has no default family`);
		}
		const family = fam as string;
		const declared = scopedFamilies(faces, family);
		if (declared === null && plain.family === null) { return plain.font; }
		const scoped = (declared ?? plain.family) as string;
		for (const r of resolved) {
			if (r.weight === weight && r.italic === italic && r.sizeAdjust === sizeAdjust && r.family === scoped) { return r.id; }
		}
		const got = familyFont(scoped, weight, italic, sizeAdjust);
		if (!got.ok) {
			if (awaitedFont(faces, family) !== null) { return plain.font; }
			throw new Error(`void host: font family "${family}" has no registered face (${got.error.toString()}); register its files with registerFace`);
		}
		resolved.push({ family: scoped, weight, italic, sizeAdjust, id: got.value });
		return got.value;
	};

	const showFieldFont = (n: VoidNode): void => {
		const label = (fieldOf(n) as Field).label;
		const style: Style = n.style ?? {};
		const plain = faceNow(n.face, ownFace);
		const font = fontOf({}, style, n.faces, plain);
		if (label.textStyle().font !== font) { label.setFont(font); }
		awaitFamily(n, style.fontFamily ?? plain.family, showFieldFont);
	};

	const waiting: VoidNode[] = [];

	const applyClip = (n: VoidNode, s: Style): void => {
		const wanted = (s.overflow === "hidden" || s.overflow === "clip") && n.scroller === null && !n.isText && fieldOf(n) === null;
		if (wanted && n.clip === null) {
			const m = scene.mask(n.ref.content().w, n.ref.content().h);
			n.ref.addChild(m);
			for (const c of tree.childrenOf(n)) { m.addChild(c.ref); }
			n.clip = m;
		} else if (!wanted && n.clip !== null) {
			for (const c of tree.childrenOf(n)) { n.ref.addChild(c.ref); }
			(n.clip as NodeRef).dispose();
			n.clip = null;
		}
		if (n.clip !== null) {
			(n.clip as NodeRef).setMaskRadii(cornersOf(s) ?? SQUARE);
		}
	};
	const showString = (n: VoidNode, text: string): void => {
		if (n.ref.labelText() === text) { return; }
		n.ref.setText(text);
		remeasure(n);
	};

	// CSS's anonymous flex item (css-flexbox-1 §4): the strings next to each other are laid out and drawn as one, by the first
	// that is not empty. An empty string is an anchor of Neon's own and takes no place.
	const gatherStrings = (p: VoidNode): void => {
		const kids = tree.childrenOf(p);
		for (let i = 0; i < kids.length; i += 1) {
			const lead = kids[i];
			if (lead.bareText === null) { gatherStrings(lead); continue; }
			if (lead.bareText === "" || p.raw) {
				lead.flex = null;
				continue;
			}
			let text = lead.bareText as string;
			while (i + 1 < kids.length && kids[i + 1].bareText !== null) {
				i += 1;
				text += kids[i].bareText as string;
				showString(kids[i], "");
				kids[i].flex = null;
			}
			showString(lead, text);
			const align = p.style === null ? TextAlign.Left : paragraphAlign(p.style as Style);
			if (lead.ref.textStyle().align !== align) { lead.ref.setTextAlign(align); }
			if (lead.flex === null) { lead.flex = {}; }
		}
	};

	const holdsString = (n: VoidNode): boolean => {
		for (const c of tree.childrenOf(n)) {
			if (c.bareText !== null && c.bareText !== "") { return true; }
		}
		return false;
	};

	const applyLines = (n: VoidNode): void => {
		if (n.para !== null) { setLines(n.para as NodeRef, n); }
		remeasure(n);
	};

	// One label per Text: its spans in order, and a run per span once a span is styled or the Text is decorated.
	const refreshParagraph = (root: VoidNode): void => {
		if (root.disposed) { return; }
		if (!attached(root)) {
			if (!root.paraStale) {
				root.paraStale = true;
				waiting.push(root);
			}
			return;
		}
		root.paraStale = false;
		const base: Style = root.style !== null ? root.style as Style : {};
		const held = tree.spansOf(root);
		const spans: TextSpan[] = held !== null ? held as TextSpan[] : [];
		let text = "";
		let styled = false;
		for (const s of spans) {
			text += s.text;
			if (s.style !== null) { styled = true; }
		}
		if (root.para === null) {
			const made = textLabel("");
			if (root.cell > 0.0) { made.setForceWidth(root.cell); }
			if (root.cellWidths.length > 0) { made.setCellWidths(root.cellWidths); }
			setLines(made, root);
			root.ref.addChild(made);
			root.para = made;
		}
		const label = root.para as NodeRef;
		applyTextStroke(root, label, base);
		applyTextShadow(root, label, base);
		const align = paragraphAlign(base);
		if (label.textStyle().align !== align) { label.setTextAlign(align); }
		if (base.fontSize !== null && label.textStyle().size !== base.fontSize as float32) {
			label.setTextStyle({ ...label.textStyle(), size: base.fontSize as float32 });
		}
		const baseColor = colorOr(base.color, WHITE);
		const none: Style = {};
		const plain = faceNow(root.face, ownFace);
		const baseFont = fontOf(none, base, root.faces, plain);
		awaitFamily(root, base.fontFamily ?? plain.family, refreshParagraph);
		if (label.textStyle().font !== baseFont) { label.setFont(baseFont); }
		label.setText(text);
		if (root.shapingBreaks.length > 0) { label.setShapingBreaks(breaksWithin(root, label)); }
		if (styled || decorated(base)) {
			const runs: TextRun[] = [];
			for (const s of spans) {
				const own: Style = s.style !== null ? s.style as Style : none;
				runs.push(spanRun(s.text, own, base, s.style !== null ? fontOf(own, base, root.faces, plain) : baseFont, baseColor));
				awaitFamily(root, own.fontFamily ?? null, refreshParagraph);
			}
			label.setColor(WHITE);
			label.setTextRuns(runs);
			root.runs = runs;
			root.styledRuns = true;
		} else {
			if (root.styledRuns) {
				const none: TextRun[] = [];
				label.setTextRuns(none);
				root.runs = none;
				root.styledRuns = false;
			}
			label.setColor(baseColor);
		}
		remeasure(root);
	};

	const refreshWaiting = (): void => {
		for (let i = waiting.length - 1; i >= 0; i -= 1) {
			const n = waiting[i];
			if (n.disposed || !n.paraStale) {
				waiting.splice(i, 1);
			} else if (attached(n)) {
				waiting.splice(i, 1);
				try {
					refreshParagraph(n);
				} catch (error) {
					const e = neonEvent("error");
					e.value = error.message;
					if (!fire(n, "onError", e)) { throw error; }
				}
			}
		}
	};

	// The place nearest to a point of the text, on the row the point is on when it is an end of two.
	const placeAt = (f: Field, x: float32, y: float32): TextPosition => {
		const offset = f.label.indexAt(x, y);
		const lower = y >= f.label.lineBoxAt(offset, WrapAffinity.Downstream).top;
		return { offset, affinity: lower ? TextAffinity.Downstream : TextAffinity.Upstream };
	};

	const rowEdge = (f: Field, from: TextPosition, forward: boolean): TextPosition => {
		const row = f.label.lineBoxAt(from.offset, wrapOf(from.affinity));
		return forward
			? { offset: row.indexEnd, affinity: TextAffinity.Upstream }
			: { offset: row.indexStart, affinity: TextAffinity.Downstream };
	};

	// Past the first or the last row a move goes to the text's own end, and a page stops at that row first (Flutter's
	// VerticalCaretMovementRun, rendering/editable.dart @f101991).
	const rowsAway = (f: Field, from: TextPosition, forward: boolean, page: boolean, end: int32): TextPosition => {
		const x = f.goalX ?? f.label.xForIndex(from.offset, wrapOf(from.affinity));
		f.goalX = x;
		const row = f.label.lineBoxAt(from.offset, wrapOf(from.affinity));
		const last = f.label.lineBoxAt(end, WrapAffinity.Downstream);
		if (row.top === (forward ? last.top : 0.0)) { return position(forward ? end : 0); }
		const middle = row.top + row.height * 0.5;
		const far: float32 = page ? f.box.content().h : row.height;
		return placeAt(f, x, Math.min(Math.max(forward ? middle + far : middle - far, 0.0), last.top + last.height * 0.5));
	};

	// A secure field shows no word to stop at.
	const drawnOf = (f: Field, text: string): DrawnText => ({
		wordBeyond: f.secret ? (t: string, from: int32, forward: boolean): int32 => (forward ? t.length : 0) : wordBeyond,
		rowEdge: (from: TextPosition, forward: boolean): TextPosition => f.rows ? rowEdge(f, from, forward) : position(forward ? text.length : 0),
		rowsAway: (from: TextPosition, forward: boolean, page: boolean): TextPosition =>
			f.rows ? rowsAway(f, from, forward, page, text.length) : position(forward ? text.length : 0),
	});

	const commit = (s: string): void => {
		if (focusedNode === null) { return; }
		const c = clientOf(focusedNode as VoidNode);
		if (c === null) { return; }
		const f = fieldOf(focusedNode as VoidNode);
		if (f !== null && !(f as Field).editable) { return; }
		setValue(c as ClientEntry, commitWithin((c as ClientEntry).value, s, f === null ? UNLIMITED : (f as Field).maxLength));
	};

	let clipboard: TextClipboard | null = null;

	const pasteText = (s: string): void => {
		const f = focusedNode === null ? null : fieldOf(focusedNode as VoidNode);
		if (f !== null) { commit((f as Field).rows ? lineFeeds(s) : oneLine(s)); }
	};

	const copySelected = (f: Field, v: TextEditingValue): boolean => {
		const { start, end } = rangeOf(v.selection);
		if (clipboard === null || f.secret || start === end) { return false; }
		if ((clipboard as TextClipboard).write(v.text.slice(start, end))) { return true; }
		console.error("TextInput: the system refused the clipboard, so nothing was copied");
		return false;
	};

	const paste = (): void => {
		const read = clipboard === null ? null : (clipboard as TextClipboard).read;
		if (read !== null) { pasteText((read as () => string)()); }
	};

	const restore = (f: Field, c: ClientEntry, v: TextEditingValue | null): void => {
		if (v === null || !f.editable) { return; }
		f.restoring = true;
		setValue(c, v as TextEditingValue);
		f.restoring = false;
	};

	const runEdit = (f: Field, command: EditCommand): void => {
		const c = clientOf(f.node) as ClientEntry;
		const v = c.value;
		if (!isEmptyRange(v.composing)) { return; }
		f.movingRows = command.unit === EditUnit.RowAway || command.unit === EditUnit.Page;
		match (command.action) {
			EditAction.Copy => { const _copied = copySelected(f, v); },
			EditAction.Cut => { if (f.editable && copySelected(f, v)) { setValue(c, commitText(v, "")); } },
			EditAction.Paste => { paste(); },
			EditAction.Undo => { restore(f, c, f.history.undo()); },
			EditAction.Redo => { restore(f, c, f.history.redo()); },
			EditAction.Delete => { if (f.editable) { setValue(c, applyEdit(v, command, drawnOf(f, v.text))); } },
			_ => { setValue(c, applyEdit(v, command, drawnOf(f, v.text))); },
		};
		f.movingRows = false;
	};

	const editField = (f: Field, e: NeonEvent): void => {
		const c = clientOf(f.node) as ClientEntry;
		const v = c.value;
		const command = editCommand(targetPlatform(), e);
		if (command !== null) { runEdit(f, command as EditCommand); }
		else if (e.key === "Enter" && f.rows && !f.blurOnSubmit) { commit("\n"); }
		else if (e.key === "Enter") {
			const s = neonEvent("submitediting");
			s.value = v.text;
			fire(f.node, "onSubmitEditing", s);
			if (f.blurOnSubmit && focusedNode === f.node) { focus(null); }
		}
	};

	const bubble = (name: string, e: NeonEvent): void => {
		fireAlong(inputPath(focusedNode === null ? guardTop : focusedNode), name, e);
	};

	const unlink = (c: VoidNode, into: VoidNode): void => {
		const old = tree.parentOf(c);
		if (old === null) { return; }
		tree.detach(c);
		if (old !== into) { freeVoidLayoutTree(tree, c); }
	};

	const refuseIntoText = (p: VoidNode, op: string): void => {
		if (p.isText) { throw new Error(`void host: ${op} into a Text; a Text's content arrives through its paragraph, so render it with the Text component`); }
	};

	const refuseCycle = (p: VoidNode, c: VoidNode, op: string): void => {
		const inside = tree.childrenOf(c).length === 0 ? p === c : within(tree, p, c);
		if (inside) { throw new Error(`${op}: a node cannot be placed inside itself or its own descendant`); }
	};

	const forget = (n: VoidNode): void => {
		markDisposed(tree, n);
		for (let i = events.length - 1; i >= 0; i -= 1) {
			if (events[i].node.disposed) { events.splice(i, 1); }
		}
		for (let i = clients.length - 1; i >= 0; i -= 1) {
			if (clients[i].node.disposed) { clients.splice(i, 1); }
		}
		for (let i = fields.length - 1; i >= 0; i -= 1) {
			if (!fields[i].node.disposed) { continue; }
			if (fieldDrag !== null && (fieldDrag as FieldDrag).field === fields[i]) { fieldDrag = null; }
			fields.splice(i, 1);
		}
		for (let i = scrollers.length - 1; i >= 0; i -= 1) {
			if (scrollers[i].disposed) { scrollers.splice(i, 1); }
		}
		for (let i = modals.length - 1; i >= 0; i -= 1) {
			if (modals[i].disposed) { modals.splice(i, 1); }
		}
		for (let i = images.length - 1; i >= 0; i -= 1) {
			if (!images[i].disposed) { continue; }
			dropAwaitedImage(images[i]);
			dropImage(images[i]);
			images.splice(i, 1);
		}
		endFontWaits((waiting: VoidNode): boolean => waiting.disposed);
		if (focusWaiting !== null && (focusWaiting as VoidNode).disposed) { focusWaiting = null; }
		if (pointerLock !== null) { (pointerLock as AreaPointerLock).leave((held: HostNode): boolean => (held as VoidNode).disposed); }
	};

	const release = (n: VoidNode): void => {
		forget(n);
		tree.drop(n);
	};

	// The tree stays, because a handler may close the window it is running in. What still loads finds its node disposed.
	const close = (): void => {
		forget(root as VoidNode);
		unsettledImages -= loads.length as int32;
		loads = [];
		scene.close();
	};

	const settle = (n: VoidNode, source: string, error: string): void => {
		loads.push({ node: n, source, error });
		unsettledImages += 1;
		layoutStale = true;
		askLayout();
	};

	const failImage = (n: VoidNode, uri: string, error: string): void => {
		dropImage(n);
		n.ref.setVisible(false);
		settle(n, uri, `void host: Image source "${uri}" did not load: ${error}`);
	};

	const showImage = (n: VoidNode, uri: string, next: ImageTexture): void => {
		const resized = n.image !== null && n.shownSource === uri;
		dropImage(n);
		n.image = next;
		const entry = next.entry;
		n.ref.setTile(tile(next.texture, entry.width as float32, entry.height as float32));
		n.ref.setVisible(true);
		n.shownSource = uri;
		if (resized) { askLayout(); } else { settle(n, uri, ""); }
	};

	const showWhenLoaded = async (n: VoidNode, uri: string, next: ImageTexture): Promise<void> => {
		let error = "";
		try { await next.entry.loaded; } catch (e) { error = e.message; }
		if (n.awaitedImage !== next || n.imageSource !== uri) { return; }
		if (error !== "") {
			dropAwaitedImage(n);
			failImage(n, uri, error);
			return;
		}
		n.awaitedImage = null;
		unsettledImages -= 1;
		showImage(n, uri, next);
	};

	const askImage = (n: VoidNode, uri: string, ask: ImageAsk): void => {
		const opened = openImage(ask.url, sizeOptions(ask));
		if (!opened.ok) {
			failImage(n, uri, opened.error);
			return;
		}
		const next = opened.value;
		if (next.entry.loadState() === LoadState.Failed) {
			const error = next.entry.error;
			next.releaseTexture();
			failImage(n, uri, error);
			return;
		}
		if (next.entry.loadState() === LoadState.Ready) {
			showImage(n, uri, next);
			return;
		}
		n.awaitedImage = next;
		unsettledImages += 1;
		const _shown = showWhenLoaded(n, uri, next);
	};

	// A source that has to load leaves the image before it on screen until it arrives, as an <img> does when its src
	// changes (HTML, "update the image data": the current request stays until the pending one is available).
	const setImageSource = (n: VoidNode, uri: string): void => {
		n.imageSource = uri;
		dropAwaitedImage(n);
		n.imageAsk = null;
		if (uri === "") {
			dropImage(n);
			n.ref.setVisible(false);
			return;
		}
		let url = imagePath(uri);
		try {
			if (n.assetUrl !== null) { url = (n.assetUrl as AssetUrl)(url); }
		} catch (error) {
			failImage(n, uri, error.message);
			return;
		}
		const ask: ImageAsk = { url, waiting: false, mode: n.imageMode, width: 0, height: 0 };
		n.imageAsk = ask;
		const wholeOneServes = imageCache().peek(url) !== null;
		if (wholeOneServes) {
			askImage(n, uri, ask);
			return;
		}
		ask.waiting = true;
		unsettledImages += 1;
		layoutStale = true;
		askLayout();
	};

	const free = (n: VoidNode): void => {
		if (focusedNode !== null && within(tree, focusedNode as VoidNode, n)) { focus(null); }
		freeVoidLayoutTree(tree, n);
		if (n.ref.isLive()) { n.ref.dispose(); }
		release(n);
	};

	const deliverSpans = (node: HostNode, spans: TextSpan[]): void => {
		const n = live(node, "setSpans");
		if (!n.isText) { throw new Error("void host: spans belong on a Text"); }
		tree.setSpans(n, spans);
		refreshParagraph(n);
		woke();
		askLayout();
	};

	const drawBefore = (p: VoidNode, n: VoidNode, next: VoidNode | null): void => {
		const holder = childHolder(p);
		if (next === null) {
			holder.addChild(n.ref);
			return;
		}
		let at = holder.getChildIndex((next as VoidNode).ref);
		const from = holder.getChildIndex(n.ref);
		if (from >= 0 && from < at) { at -= 1; }
		holder.addChildAt(n.ref, at);
	};

	const drawnAfter = (p: VoidNode, n: VoidNode): VoidNode | null => {
		const order = tree.paintOrderOf(p);
		const at = order.indexOf(n) + 1;
		return at < order.length ? order[at] : null;
	};

	const validatePlacement = (parent: VoidNode, child: VoidNode): void => {
		if (scene2dScope && (parent === root || parent.raw) && !child.raw &&
			child.ref.kind() === DrawKind.Label && child.ref.labelText() !== "") {
			throw new Error("Scene2D: raw text requires Label");
		}
	};

	const host: Host = {
		createElement: (tag: string): HostNode => {
			if (scene2dScope && tag !== "view" && tag !== "holder" && tag !== "text" && tag !== "textinput" && tag !== "multilinetextinput" &&
				tag !== "pressable" && tag !== "scrollview") {
				throw new Error("Scene2D: host element <" + tag + "> needs its UI host");
			}
			let n: VoidNode;
			if (tag === "textinput" || tag === "multilinetextinput") {
				n = makeField(tag === "multilinetextinput");
				if (getOwner() !== null) {
					n.faces = useContext(fontFaceScope);
					n.face = useContext(getAreaFaceContext());
					awaitFamily(n, null, showFieldFont);
				}
			} else if (tag === "scrollview") {
				n = new VoidNode(scene.group());
				const m = scene.mask(0.0, 0.0);
				n.ref.addChild(m);
				n.scroller = m;
				const scroller = n;
				const context = new VoidScrollContext(
					(): float64 => laidScale as float64,
					(): NodeClock | null => nodeClockOf(pathFrom(scroller).map((v: VoidNode): HostNode => v as unknown as HostNode)),
					(name: string): void => { fire(scroller, name, scrollEvent(scroller)); },
				);
				n.scroll = context;
				const position = new ScrollPosition(physicsOf(n), context);
				context.position = position;
				n.position = position;
				position.addListener((): void => { showScroll(scroller); });
				scrollers.push(n);
			} else if (tag === "activityindicator") {
				n = new VoidNode(scene.group());
				const ring = scene.graphics();
				n.ref.addChild(ring);
				const spinner = new Spinner(ring);
				n.spinner = spinner;
				turnSpinner(n, spinner);
			} else if (tag === "switch") {
				n = new VoidNode(scene.group());
				const toggle = new Toggle(scene.rect(0.0, 0.0, CLEAR), scene.rect(0.0, 0.0, CLEAR));
				n.ref.addChild(toggle.track);
				n.ref.addChild(toggle.thumb);
				n.toggle = toggle;
			} else if (tag === "image") {
				n = new VoidNode(scene.sprite(whiteTile(0.0, 0.0)));
				if (getOwner() !== null) { n.assetUrl = useContext(assetUrlScope); }
				n.ref.setVisible(false);
				n.ref.setImageStyle(imageStyle(SQUARE, false, ObjectFit.Cover));
				images.push(n);
			} else {
				n = new VoidNode(scene.group());
				if (tag === "modal") { modals.push(n); }
				if (tag === "text") {
					n.isText = true;
					if (getOwner() !== null) {
						n.faces = useContext(fontFaceScope);
						n.face = useContext(getAreaFaceContext());
						const text = n;
						onCleanup((): void => {
							const spans = tree.spansOf(text);
							if (spans === null) { return; }
							const retired: TextSpan[] = [];
							for (const span of spans as TextSpan[]) { retired.push({ text: span.text, style: span.style }); }
							tree.setSpans(text, retired);
						});
					}
				}
			}
			const flex: FlexStyle = {};
			if (n.toggle !== null) { sizeToggle(flex); }
			n.flex = flex;
			n.tag = tag;
			woke();
			return n;
		},
		createText: (s: string): HostNode => {
			const n = new VoidNode(textLabel(s));
			n.bareText = s;
			if (getOwner() !== null) {
				n.face = useContext(getAreaFaceContext());
				awaitFamily(n, null, (text: VoidNode): void => { text.ref.setFont(faceNow(text.face, ownFace).font); });
			}
			woke();
			return n;
		},
		setText: (node: HostNode, s: string): void => {
			const n = live(node, "setText");
			const up = tree.parentOf(n);
			if (scene2dScope && s !== "" && !n.raw && up !== null &&
				(up === root || up.raw)) {
				throw new Error("Scene2D: raw text requires Label");
			}
			n.bareText = s;
			showString(n, s);
			woke();
		},
		features: {
			setAttr: (node: HostNode, name: string, value: string): void => {
				const n = live(node, "setAttr");
				if (setToggle(n, name, value) || setFieldProp(n, name, value)) {
					woke();
					return;
				}
				if (name === "style") {
					n.flex = parseFlexStyle(value);
				} else if (name === "focusable") {
					n.focusAttr = value === "true";
				} else if (name === "accessibilityLabel") {
					n.accessibilityLabel = value;
				} else if (name === "statusBarStyle") {
					statusBar = { hidden: statusBar !== null && (statusBar as StatusBarLook).hidden, barStyle: value };
				} else if (name === "statusBarHidden") {
					statusBar = { hidden: value === "true", barStyle: statusBar === null ? "default" : (statusBar as StatusBarLook).barStyle };
				} else if (name === "cellWidth") {
					if (!n.isText) { throw new Error("void host: cellWidth belongs on a Text"); }
					const cell = parseFloat(value) as float32;
					if (!(cell >= 0.0)) { throw new Error(`void host: cellWidth "${value}" is not zero or more points`); }
					n.cell = cell;
					if (n.para !== null) {
						(n.para as NodeRef).setForceWidth(cell);
						if (cell > 0.0) { (n.para as NodeRef).setMaxWidth(0.0); }
					}
					remeasure(n);
				} else if (name === "cellWidths") {
					if (!n.isText) { throw new Error("void host: cellWidths belongs on a Text"); }
					const widths: uint8[] = [];
					for (let i = 0; i < value.length; i++) {
						const w = value.charCodeAt(i) - 48;
						if (w < 0 || w > 2) { throw new Error(`void host: cellWidths "${value}" holds a width that is not 0, 1 or 2`); }
						widths.push(w as uint8);
					}
					n.cellWidths = widths;
					if (n.para !== null) { (n.para as NodeRef).setCellWidths(widths); }
					remeasure(n);
				} else if (name === "shapingBreaks") {
					if (!n.isText) { throw new Error("void host: shapingBreaks belongs on a Text"); }
					n.shapingBreaks = value === "" ? [] : value.split(",").map((at: string): int32 => {
						const unit = int32From(at);
						if (unit === null) { throw new Error(`void host: shapingBreaks "${value}" holds "${at}", which is no position`); }
						if (unit < 0) { throw new Error(`void host: shapingBreaks "${value}" holds a position before the text`); }
						return unit;
					});
					if (n.para !== null) { (n.para as NodeRef).setShapingBreaks(breaksWithin(n, n.para as NodeRef)); }
					remeasure(n);
				} else if (name === "numberOfLines") {
					if (!n.isText) { throw new Error("void host: numberOfLines belongs on a Text"); }
					n.maxLines = int32From(value) ?? 0;
					applyLines(n);
				} else if (name === "ellipsizeMode") {
					if (!n.isText) { throw new Error("void host: ellipsizeMode belongs on a Text"); }
					n.ellipsize = truncateMode(value);
					applyLines(n);
				} else if (name === "source") {
					if (n.tag !== "image") { throw new Error(`void host: source belongs on an Image, not a <${n.tag}>`); }
					setImageSource(n, value);
				} else if (name === "resizeMode") {
					if (n.tag !== "image") { throw new Error(`void host: resizeMode belongs on an Image, not a <${n.tag}>`); }
					n.ref.setImageStyle(imageStyle(SQUARE, false, fitOf(value)));
					n.imageMode = value;
					n.ref.setTileWrap(value === "repeat");
				} else if (name === "blurRadius") {
					if (parseFloat(value) > 0) { throw new Error(`void host: Image blurRadius ${value} is not drawn in a Void area`); }
				} else if (name === "displayList") {
					if (n.tag !== "svg") { throw new Error(`void host: displayList belongs on an <svg>, not a <${n.tag}>`); }
					n.svgList = value;
					drawSvg(n);
				} else if (name === "scrollEnabled") {
					n.scrollEnabled = value !== "false";
					if (n.position !== null) { repickPhysics(n); }
				} else if (name === "horizontal") {
					const context = n.scroll;
					if (context === null) { throw new Error(`void host: horizontal belongs on a ScrollView, not a <${n.tag}>`); }
					(context as VoidScrollContext).horizontal = value === "true";
					(n.position as ScrollPosition).didChangeViewportDimensionOrReceiveCorrection = true;
				} else if (name === "imeRect") {
					n.imeBox = parseCaretRect(value);
					if (focusedNode === n && dirtyListener !== null) { (dirtyListener as () => void)(); }
				} else if (name === "value") {
					const f = fieldOf(n);
					if (f !== null) {
						(f as Field).controlled = true;
						fill(f as Field, value);
					}
				} else if (name === "placeholder") {
					const f = placeholderField(n, name);
					f.placeholder = value;
					showField(f, (clientOf(n) as ClientEntry).value);
				} else if (name === "animating" || name === "hidesWhenStopped") {
					const spinner = spinnerOf(n, name);
					if (name === "animating") { spinner.animating = value !== "false"; } else { spinner.hides = value !== "false"; }
					drawSpinner(n, spinner);
					turnSpinner(n, spinner);
				} else if (name === "color" && n.spinner !== null) {
					const c = parseColor(value);
					if (c === null) { throw new Error(`void host: ActivityIndicator color ${value} is not a colour`); }
					const spinner = n.spinner as Spinner;
					spinner.color = c as Color;
					drawSpinner(n, spinner);
				} else if (name === "placeholderTextColor") {
					const f = placeholderField(n, name);
					const c = parseColor(value);
					if (c === null) { throw new Error(`void host: placeholderTextColor ${value} is not a colour`); }
					f.placeholderColor = c as Color;
					showField(f, (clientOf(n) as ClientEntry).value);
				}
				woke();
			},
			removeAttr: (node: HostNode, name: string): void => {
				const n = live(node, "removeAttr");
				if (setToggle(n, name, null) || setFieldProp(n, name, null)) {
					woke();
					return;
				}
				if (name === "style") { n.flex = parseFlexStyle(""); }
				else if (name === "focusable") { n.focusAttr = false; }
				else if (name === "accessibilityLabel") { n.accessibilityLabel = null; }
				else if (name === "imeRect") {
					n.imeBox = null;
					if (focusedNode === n && dirtyListener !== null) { (dirtyListener as () => void)(); }
				}
				else if (name === "placeholder" || name === "placeholderTextColor") {
					const f = placeholderField(n, name);
					if (name === "placeholder") { f.placeholder = ""; } else { f.placeholderColor = PLACEHOLDER_COLOR; }
					showField(f, (clientOf(n) as ClientEntry).value);
				}
				else if (name === "animating" || name === "hidesWhenStopped") {
					const spinner = spinnerOf(n, name);
					if (name === "animating") { spinner.animating = true; } else { spinner.hides = true; }
					drawSpinner(n, spinner);
					turnSpinner(n, spinner);
				}
				else if (name === "color" && n.spinner !== null) {
					const spinner = n.spinner as Spinner;
					spinner.color = SPINNER_COLOR;
					drawSpinner(n, spinner);
				}
				else if (name === "scrollEnabled") {
					n.scrollEnabled = true;
					if (n.position !== null) { repickPhysics(n); }
				}
				else if (name === "numberOfLines") {
					n.maxLines = 0;
					applyLines(n);
				}
				else if (name === "ellipsizeMode") {
					n.ellipsize = Truncate.End;
					applyLines(n);
				}
				else if (name === "cellWidth") {
					n.cell = 0.0;
					if (n.para !== null) { (n.para as NodeRef).setForceWidth(0.0); }
					remeasure(n);
				}
				else if (name === "shapingBreaks") {
					n.shapingBreaks = [];
					if (n.para !== null) { (n.para as NodeRef).setShapingBreaks(breaksWithin(n, n.para as NodeRef)); }
					remeasure(n);
				}
				else if (name === "cellWidths") {
					n.cellWidths = [];
					if (n.para !== null) { (n.para as NodeRef).setCellWidths(n.cellWidths); }
					remeasure(n);
				}
				woke();
			},
			setStyle: (node: HostNode, style: Style): void => {
				const n = live(node, "setStyle");
				const laidBefore = n.flex;
				const prev = n.style;
				const paintOnly = prev !== null && prev !== style && laidBefore !== null && !n.isText
					&& fieldOf(n) === null && sameLayout(prev as Style, style)
					&& ((prev as Style).fontSize === style.fontSize || !holdsString(n));
				if (!paintOnly) {
					const flex = asFlexStyle(style);
					if (n.toggle !== null) { sizeToggle(flex); }
					n.flex = flex;
				}
				n.style = style;
				applyPaint(n, style);
				const zIndex = zIndexOf(style);
				if (zIndex !== n.zIndex) {
					tree.setZIndex(n, zIndex);
					const p = tree.parentOf(n);
					if (p !== null) { drawBefore(p as VoidNode, n, drawnAfter(p as VoidNode, n)); }
				}
				applyClip(n, style);
				if (n.isText) { refreshParagraph(n); }
				else {
					for (const c of tree.childrenOf(n)) {
						inheritTextPaint(c, n);
						if (!paintOnly && c.bareText !== null) { remeasure(c); }
					}
				}
				const f = fieldOf(n);
				if (f !== null) {
					const label = (f as Field).label;
					applyTextPaint(label, style);
				applyTextShadow(n, label, style);
					showFieldFont(n);
					(f as Field).color = colorOr(style.color, WHITE);
					showField(f as Field, (clientOf(n) as ClientEntry).value);
				}
				if (paintOnly) { wokePaint(); } else { woke(); }
				if (!paintOnly && (laidBefore !== null || n.flex !== null) && attached(n)) { askLayout(); }
			},
			setStyleProp: null,
			setStyleClass: null,
			addEvent: (node: HostNode, name: string, handler: (e: NeonEvent) => void): void => {
				let active = true;
				const entry: EventEntry = {
					node: live(node, "addEvent"), name,
					handler: (e: NeonEvent): void => { if (active) { handler(e); } },
				};
				events.push(entry);
				if (name.endsWith("Capture")) { captureHeard = true; }
				if (getOwner() !== null) {
					onCleanup((): void => {
						active = false;
						const at = events.indexOf(entry);
						if (at >= 0) { events.splice(at, 1); }
					});
				}
			},
			voidArea: null,
			paragraph: (host: Host, node: HostNode, before: HostNode | null, kids: NeonNode | null, spans: Accessor<TextSpan[]> | null): void => {
				spanParagraph(deliverSpans, node, kids, spans);
			},
			focus: (node: HostNode, focused: boolean): void => {
				const n = live(node, "focus");
				if (focused) { askFocus(n); }
				else if (focusWaiting === n) { focusWaiting = null; }
				else if (focusedNode === n) { focus(null); }
			},
			setResponder: (node: HostNode | null, blockNativeResponder: boolean): void => {
				blocker = node !== null && blockNativeResponder ? node as unknown as VoidNode : null;
			},
			// RN's scrollTo: a jump, or Flutter's animateTo with the status-bar scroll's duration and curve of the platform's look,
			// Cupertino's where the physics bounces (cupertino/page_scaffold.dart:131 @f101991, Curves.linearToEaseOut) and
			// Material's where it clamps (material/scaffold.dart:2766, Curves.easeOutCirc).
			scrollTo: (node: HostNode, x: number, y: number, animated: boolean): void => {
				const n = live(node, "scrollTo");
				const p = n.position;
				if (p === null) { throw new Error("void host: scrollTo needs a scroll view, and this node is not one"); }
				const target = (n.scroll as VoidScrollContext).horizontal ? x : y;
				if (!animated) {
					(p as ScrollPosition).jumpTo(target);
					return;
				}
				if (bounces((p as ScrollPosition).physics)) {
					(p as ScrollPosition).animateTo(target, 500.0, bezier(0.35, 0.91, 0.33, 0.97));
				} else {
					(p as ScrollPosition).animateTo(target, 1000.0, bezier(0.075, 0.82, 0.165, 1.0));
				}
			},
			measureText: (text: string, style: Style): TextMeasure => {
				const size: float32 = style.fontSize !== null ? style.fontSize as float32 : TEXT_SIZE;
				const laid = TextLayout.layout(text, {
					font: fontOf(style, {}, getOwner() !== null ? useContext(fontFaceScope) : null, faceHere()), size, letterSpacing: 0.0, lineSpacing: 0.0, maxWidth: 0.0, align: TextAlign.Left,
				});
				if (!laid.ok) { throw new Error(`void host: measureText could not lay out "${text}": ${laid.error.toString()}`); }
				return {
					width: laid.value.width as number,
					height: laid.value.lineHeight as number,
					ascender: laid.value.ascent as number,
					descender: laid.value.descent as number,
				};
			},
		},
		append: (parent: HostNode, child: HostNode): void => {
			const p = live(parent, "append");
			const c = live(child, "append");
			refuseCycle(p, c, "append");
			refuseIntoText(p, "append");
			validatePlacement(p, c);
			unlink(c, p);
			tree.attach(c, p, -1);
			drawBefore(p, c, p.zChildren === 0 ? null : drawnAfter(p, c));
			inheritTextPaint(c, p);
			if (waiting.length > 0) { refreshWaiting(); }
			focusPlaced();
			woke();
		},
		insertBefore: (parent: HostNode, node: HostNode, before: HostNode | null): void => {
			const p = live(parent, "insertBefore");
			const n = live(node, "insertBefore");
			refuseCycle(p, n, "insertBefore");
			refuseIntoText(p, "insertBefore");
			if (focusedNode !== null && within(tree, focusedNode as VoidNode, n) && !attached(p)) { focus(null); }
			validatePlacement(p, n);
			if (before === null) {
				unlink(n, p);
				tree.attach(n, p, -1);
				drawBefore(p, n, p.zChildren === 0 ? null : drawnAfter(p, n));
				inheritTextPaint(n, p);
				if (waiting.length > 0) { refreshWaiting(); }
				focusPlaced();
				woke();
				return;
			}
			const r = live(before, "insertBefore");
			const kids = tree.childrenOf(p);
			let idx = kids.indexOf(r);
			if (idx < 0) { throw new Error("insertBefore: the reference node is not a child of the parent"); }
			const cur = kids.indexOf(n);
			if (cur >= 0) {
				tree.detach(n);
				if (cur < idx) { idx = idx - 1; }
			} else {
				unlink(n, p);
			}
			tree.attach(n, p, idx as int32);
			drawBefore(p, n, p.zChildren === 0 ? r : drawnAfter(p, n));
			inheritTextPaint(n, p);
			if (waiting.length > 0) { refreshWaiting(); }
			focusPlaced();
			woke();
		},
		removeChild: (parent: HostNode, node: HostNode): void => {
			const p = live(parent, "removeChild");
			const n = live(node, "removeChild");
			if (tree.parentOf(n) !== p) { throw new Error("removeChild: the node is not a child of the parent"); }
			tree.detach(n);
			free(n);
			woke();
		},
		parentOf: (node: HostNode): HostNode | null => {
			const p = tree.parentOf(live(node, "parentOf"));
			if (p === null) { return null; }
			return p as HostNode;
		},
		release: (node: HostNode): void => {
			const n = live(node, "release");
			if (tree.parentOf(n) !== null) { throw new Error("release: the node still has a parent, and removeChild frees an attached node"); }
			free(n);
			woke();
		},
		nextSibling: (node: HostNode): HostNode | null => {
			const n = live(node, "nextSibling");
			const p = tree.parentOf(n);
			if (p === null) { return null; }
			const sibs = tree.childrenOf(p as VoidNode);
			const idx = sibs.indexOf(n);
			if (idx < 0 || idx + 1 >= sibs.length) { return null; }
			return sibs[idx + 1];
		},
		firstChild: (node: HostNode): HostNode | null => {
			const n = live(node, "firstChild");
			const kids = tree.childrenOf(n);
			if (kids.length === 0) { return null; }
			return kids[0];
		},
		cloneNode: null,
	};

	host.features.overlayRoot = overlayLayer(host, root as unknown as HostNode);

	// The span of a Text under a point: the grapheme the point falls in, none past a line's end.
	const spanAt = (n: VoidNode, x: float32, y: float32): TextSpan | null => {
		const held = tree.spansOf(n);
		if (!n.isText || n.para === null || held === null) { return null; }
		const label = n.para as NodeRef;
		const at = label.globalToLocal(vec2(x, y));
		const index = label.characterAt(at.x, at.y);
		if (index < 0) { return null; }
		let start: int32 = 0;
		for (const s of held as TextSpan[]) {
			const end = start + (s.text.length as int32);
			if (index >= start && index < end) { return s; }
			start = end;
		}
		return null;
	};

	const anyHandler = (name: string): boolean => {
		for (const entry of events) {
			if (entry.name === name && !entry.node.disposed && attached(entry.node)) { return true; }
		}
		return false;
	};

	const hearsFirst = (name: string): boolean => captureHeard && anyHandler(name);

	let captured: VoidNode | null = null;
	let capturedButton: int32 = 0;
	let capturedLayer: AreaLayer | null = null;
	let hoverLayer: AreaLayer | null = null;
	let layerOrder: (() => AreaLayer[]) | null = null;
	// A capture handler prevented the press the content is about to hear.
	let preventedFirst = false;
	let hovered: VoidNode[] = [];
	let shownCursor: Cursor = "default";
	let touchTarget: VoidNode | null = null;
	let fingerDown = false;
	let pressNode: VoidNode | null = null;
	let pressSpan: TextSpan | null = null;
	let touchSpan: TextSpan | null = null;
	let lastX: float32 = 0.0;
	let lastY: float32 = 0.0;
	let pointerType = "mouse";

	const locked = (): VoidNode | null => pointerLock === null ? null : (pointerLock as AreaPointerLock).node as VoidNode | null;

	const nodeUnder = (x: float32, y: float32): VoidNode | null => locked() ?? deepestAt(tree, root, x, y, null);

	// From onPointerDown until that button's release, the pressed node keeps the pointer, as RN's touch target does.
	const pointerTarget = (x: float32, y: float32): VoidNode | null => {
		if (locked() !== null) { return locked(); }
		if (captured !== null && !(captured as VoidNode).disposed && attached(captured as VoidNode)) { return captured; }
		return deepestAt(tree, root, x, y, null);
	};

	// Bubbles from the target; locationX/Y are relative to it, even outside its box.
	const pointerAt = (name: string, target: VoidNode | null, x: float32, y: float32, ev: NeonEvent): void => {
		if (target === null || !anyHandler(name)) { return; }
		const at = (target as VoidNode).ref.globalToLocal(vec2(x, y));
		ev.locationX = at.x;
		ev.locationY = at.y;
		fireAlong(inputPath(target), name, ev);
	};

	const pointerEvent = (type: string, x: float32, y: float32, button: int32, pressed: boolean, mods?: number): NeonEvent => {
		lastX = x;
		lastY = y;
		const ev = neonEvent(type);
		ev.timeStamp = performance.now();
		ev.pointerOrigin = true;
		ev.pointerType = type === "wheel" || type === "drop" ? "" : pointerType;
		ev.x = x;
		ev.y = y;
		ev.button = button;
		ev.pressed = pressed;
		setEventMods(ev, ((mods ?? 0) as uint16) as BitSet<AreaKeyMod>);
		return ev;
	};

	// pressSwallowed (responder.ms) matches a press to its touch by the touchend's timeStamp.
	const touchEvent = (type: string, from: NeonEvent): NeonEvent => {
		const ev = pointerEvent(type, from.x as float32, from.y as float32, from.button as int32, from.pressed, from.mods);
		ev.timeStamp = from.timeStamp;
		return ev;
	};

	// Ion numbers the left button 1; 0 is a pointer with no button, a touch.
	const primary = (button: int32): boolean => button === 0 || button === 1;

	// RN virtual text: a run with touches of its own hears them before the Text and views around it.
	const spanTouch = (name: string, ev: NeonEvent): void => {
		const span = touchSpan;
		if (span === null) { return; }
		const touch = (span as TextSpan).onTouch;
		if (touch !== null && touchSpanNode !== null && admits(touchSpanNode as VoidNode, name)) { (touch as (name: string, e: NeonEvent) => void)(name, ev); }
	};

	const forgetTouch = (): void => {
		touchTarget = null;
		touchSpan = null;
		touchSpanNode = null;
	};

	// RN sends each event of a touch to the node it began on, wherever it goes (JSTouchDispatcher.kt:156-170 @693e9628e8c).
	const tellTouch = (type: string, name: string, from: NeonEvent): void => {
		const target = touchTarget;
		if (target === null) { return; }
		const touch = touchEvent(type, from);
		spanTouch(name, touch);
		if (!(target as VoidNode).disposed && attached(target as VoidNode)) { pointerAt(name, target, touch.x as float32, touch.y as float32, touch); }
	};

	const beginTouch = (target: VoidNode | null, under: VoidNode | null, span: TextSpan | null, from: NeonEvent): void => {
		touchTarget = target;
		touchSpan = span !== null && (span as TextSpan).onTouch !== null ? span : null;
		touchSpanNode = touchSpan !== null ? under : null;
		tellTouch("touchstart", "onTouchStart", from);
	};

	const endTouch = (type: string, name: string, from: NeonEvent): void => {
		tellTouch(type, name, from);
		forgetTouch();
	};

	// Content that loses the press to a 3D object or a capture listener loses the finger with it.
	const loseFinger = (from: NeonEvent): void => {
		if (fingerDown) { endTouch("touchcancel", "onTouchCancel", from); }
	};

	const fingerTouch = (phase: TouchPhase, x: float32, y: float32, mods?: number): void => {
		pointerType = "touch";
		const ev = pointerEvent("touch", x, y, 1 as int32, phase === TouchPhase.Start || phase === TouchPhase.Move, mods);
		match (phase) {
			TouchPhase.Start => {
				const under = deepestAt(tree, root, x, y, null);
				fingerDown = true;
				beginTouch(under, under, under === null ? null : spanAt(under as VoidNode, x, y), ev);
			},
			TouchPhase.Move => { tellTouch("touchmove", "onTouchMove", ev); },
			TouchPhase.End => {
				fingerDown = false;
				endTouch("touchend", "onTouchEnd", ev);
			},
			TouchPhase.Cancel => {
				fingerDown = false;
				endTouch("touchcancel", "onTouchCancel", ev);
			},
		}
	};

	const handles = (n: VoidNode | null, names: string[]): boolean => {
		for (const at of inputPath(n)) {
			for (const name of names) {
				if (hasHandler(at, name)) { return true; }
			}
		}
		return false;
	};

	const pressableOn = (n: VoidNode | null): VoidNode | null => {
		for (const at of inputPath(n)) {
			if (hasHandler(at, "onPress")) { return at; }
		}
		return null;
	};

	const slotNode = (layer: AreaLayer): VoidNode | null => {
		if (!layer.anchor.inText) {
			if (!(layer.anchor.node instanceof VoidNode)) { throw new Error("void host: an area layer's anchor is not a node of this host"); }
			return layer.anchor.node as VoidNode;
		}
		return spanText(layer.anchor.node) as VoidNode | null;
	};

	const covered = (layer: AreaLayer, under: VoidNode | null): boolean => {
		const slot = slotNode(layer);
		return under !== null && slot !== null && paintsAfterSlot(tree, under as VoidNode, slot as VoidNode);
	};

	// A View around the layer's slot hears after it, as an element around a canvas does; any other that claims keeps it.
	const claimedOver = (layer: AreaLayer, under: VoidNode | null, names: string[], byFocus: boolean): boolean => {
		const slot = slotNode(layer);
		const around = pathFrom(slot);
		for (const at of inputPath(under)) {
			if (around.includes(at)) { return false; }
			if (byFocus && focusable(at)) { return true; }
			for (const name of names) {
				if (hasHandler(at, name)) { return true; }
			}
		}
		return false;
	};

	// W3C: a locked <Void> hears the pointer alone, with what is drawn in it, wherever on the window the lock found it.
	const lockedOut = (layer: AreaLayer): boolean => {
		const holder = locked();
		if (holder === null) { return false; }
		const slot = slotNode(layer);
		return (holder !== root && (holder as VoidNode).tag !== "void") || slot === null || !within(tree, slot as VoidNode, holder as VoidNode);
	};

	const layerPoint = (x: float32, y: float32): Vec2 => {
		const holder = locked();
		if (holder === null || (holder as VoidNode).ref.hitTest(vec2(x, y))) { return vec2(x, y); }
		const size = (holder as VoidNode).ref.content();
		return (holder as VoidNode).ref.localToGlobal(vec2(size.w * 0.5, size.h * 0.5));
	};

	// The layers a point reaches, top first, until one answers yes.
	const topLayerThat = (x: float32, y: float32, kind: AreaPointerKind, under: VoidNode | null, names: string[], byFocus: boolean,
		answers: (layer: AreaLayer, at: Vec2) => boolean): AreaLayer | null => {
		if (layerOrder === null) { return null; }
		const order = (layerOrder as () => AreaLayer[])();
		const p = layerPoint(x, y);
		for (let i = order.length - 1; i >= 0; i -= 1) {
			const layer = order[i];
			if (lockedOut(layer) || covered(layer, under) || claimedOver(layer, under, names, byFocus)) { continue; }
			const slot = slotNode(layer);
			if (slot !== null && !takesPointer(tree, slot as VoidNode)) { continue; }
			if (layer.hit === null) { continue; }
			if (guardTop !== null && slot !== null && !owned(slot as VoidNode) && !(slot as VoidNode).ref.hitTest(p)) { continue; }
			if (!admitsLayer(slot, kind)) { return null; }
			if (answers(layer, p)) { return layer; }
		}
		return null;
	};

	const topLayerTaking = (x: float32, y: float32, kind: AreaPointerKind, ev: NeonEvent, under: VoidNode | null, names: string[], byFocus: boolean = false): AreaLayer | null =>
		topLayerThat(x, y, kind, under, names, byFocus, (layer: AreaLayer, at: Vec2): boolean =>
			(layer.hit as (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent) => boolean)(at.x, at.y, kind, ev));

	const layerKeepsFinger = (x: float32, y: float32): boolean =>
		topLayerThat(x, y, AreaPointerKind.Button, nodeUnder(x, y), PRESS_HANDLERS, true, (layer: AreaLayer, at: Vec2): boolean => {
			const keeps = layer.keepsFinger;
			return keeps !== null && (keeps as (x: float32, y: float32) => boolean)(at.x, at.y);
		}) !== null;

	const foreignOver = (layer: AreaLayer, top: VoidNode, x: float32, y: float32): boolean => {
		const slot = slotNode(layer);
		if (covered(layer, deepestAt(tree, root, x, y, null))) { return false; }
		return slot === null || (!within(tree, slot as VoidNode, top) && takesPointer(tree, slot as VoidNode) && (slot as VoidNode).ref.hitTest(vec2(x, y)));
	};

	const tellLayer = (layer: AreaLayer, x: float32, y: float32, kind: AreaPointerKind, ev: NeonEvent): void => {
		const hit = layer.hit;
		const p = layerPoint(x, y);
		if (hit !== null && admitsLayer(slotNode(layer), kind)) { (hit as (x: float32, y: float32, kind: AreaPointerKind, e: NeonEvent) => boolean)(p.x, p.y, kind, ev); }
	};

	const leaveLayer = (x: float32, y: float32): void => {
		const was = hoverLayer;
		hoverLayer = null;
		if (was !== null) { tellLayer(was as AreaLayer, x, y, AreaPointerKind.Leave, pointerEvent("pointerleave", x, y, 0 as int32, false)); }
	};

	const fireAt = (n: VoidNode, name: string, x: float32, y: float32): void => {
		if (n.disposed || !attached(n) || !hasHandler(n, name)) { return; }
		const ev = pointerEvent(name === "onPointerEnter" ? "pointerenter" : "pointerleave", x, y, 0 as int32, false);
		const at = n.ref.globalToLocal(vec2(x, y));
		ev.locationX = at.x;
		ev.locationY = at.y;
		fire(n, name, ev);
	};

	// What a press or a drag there takes hold of: a place between characters, a word, or a paragraph.
	const takenAt = (f: Field, grain: SelectionGrain, x: float32, y: float32): Taken => {
		const text = (clientOf(f.node) as ClientEntry).value.text;
		const at = f.label.globalToLocal(vec2(x, y));
		const place = text === "" ? position(0) : placeAt(f, at.x, at.y);
		if (grain === SelectionGrain.Character) { return { range: textRange(place.offset, place.offset), affinity: place.affinity }; }
		if (f.secret) { return { range: textRange(0, text.length), affinity: TextAffinity.Downstream }; }
		const under = f.label.characterAt(at.x, Math.min(Math.max(at.y, 0.0), f.label.textHeight() - 0.5));
		const index = text === "" || under < 0 ? place.offset : under;
		const range = grain === SelectionGrain.Word
			? wordAt(text, index)
			: textRange(paragraphStart(text, index), paragraphBeyond(text, index, true));
		return { range, affinity: TextAffinity.Upstream };
	};

	// A finger dragged over a field scrolls what holds it.
	const phone = (): boolean => targetPlatform() === TargetPlatform.IOS || targetPlatform() === TargetPlatform.Android;

	const dragField = (d: FieldDrag, to: Taken): void => {
		const c = clientOf(d.field.node) as ClientEntry;
		const back = to.range.start < d.anchor.start;
		const base = back ? d.anchor.end : d.anchor.start;
		setValue(c, withSelection(c.value, { base, extent: back ? to.range.start : to.range.end, affinity: to.affinity }));
	};

	// Shift and a press move the end of the selection there: on macOS the nearer one, elsewhere the one that moved last
	// (onTapDown, widgets/text_selection.dart @f101991).
	const pressField = (f: Field, x: float32, y: float32, now: number, shift: boolean): void => {
		const count = clicks.press(x, y, now);
		const v = (clientOf(f.node) as ClientEntry).value;
		if (!isEmptyRange(v.composing)) { return; }
		const platform = targetPlatform();
		const grain = shift ? SelectionGrain.Character : grainOf(platform, count);
		const to = takenAt(f, grain, x, y);
		if (!shift) {
			fieldDrag = { field: f, grain, anchor: to.range };
		} else {
			const r = rangeOf(v.selection);
			const nearer = to.range.start - r.start < r.end - to.range.start ? r.end : r.start;
			const base = platform === TargetPlatform.MacOS ? nearer : v.selection.base;
			fieldDrag = { field: f, grain, anchor: textRange(base, base) };
		}
		dragField(fieldDrag as FieldDrag, to);
	};

	const cursorAlong = (path: VoidNode[]): Cursor => {
		for (const n of path) {
			const c = n.style === null ? null : (n.style as Style).cursor;
			if (c !== null && c !== "auto") { return c as Cursor; }
			if (fieldOf(n) !== null) { return "text"; }
			if (c !== null) { return "default"; }
		}
		return "default";
	};

	const showCursor = (): void => {
		const held = captured !== null && !(captured as VoidNode).disposed && attached(captured as VoidNode);
		const next = cursorAlong(held ? pathFrom(captured) : hovered);
		if (next === shownCursor) { return; }
		shownCursor = next;
		if (cursorListener !== null) { (cursorListener as (cursor: Cursor) => void)(next); }
	};

	const hoveredOutside = (): VoidNode[] => hovered.filter((n: VoidNode): boolean => !owned(n));

	// W3C pointerleave/pointerenter do not bubble: left nodes hear it deepest first, then entered nodes outermost first.
	const hoverTo = (under: VoidNode | null, x: float32, y: float32): void => {
		if (locked() !== null) { return; }
		const next = [...inputPath(under), ...hoveredOutside()];
		const left: VoidNode[] = [];
		for (const n of hovered) {
			if (next.indexOf(n) < 0) { left.push(n); }
		}
		const was = hovered;
		hovered = next;
		for (const n of left) { fireAt(n, "onPointerLeave", x, y); }
		for (let i = next.length - 1; i >= 0; i -= 1) {
			if (was.indexOf(next[i]) < 0) { fireAt(next[i], "onPointerEnter", x, y); }
		}
		showCursor();
	};

	// W3C: a device that cannot hover leaves what it was on as its pointer goes up, the layer that held it included.
	const liftTouch = (holder: AreaLayer | null, x: float32, y: float32): void => {
		if (pointerType !== "touch") { return; }
		if (holder !== null && holder !== hoverLayer) {
			tellLayer(holder as AreaLayer, x, y, AreaPointerKind.Leave, pointerEvent("pointerleave", x, y, 0 as int32, false));
		}
		leaveLayer(x, y);
		hoverTo(null, x, y);
	};

	// RN Pressable and R3F initialHits: a press fires when the release lands on the node it began on, or inside it.
	const pressAt = (under: VoidNode | null, x: float32, y: float32, timeStamp: number): void => {
		const node = pressNode;
		const span = pressSpan;
		pressNode = null;
		pressSpan = null;
		if (node === null || under === null) { return; }
		const n = node as VoidNode;
		if (n.disposed || !attached(n) || !within(tree, under as VoidNode, n)) { return; }
		const ev = neonEvent("press");
		ev.pointerOrigin = true;
		ev.pointerType = pointerType;
		ev.x = x;
		ev.y = y;
		ev.timeStamp = timeStamp;
		if (n.toggle !== null) {
			pressToggle(n, n.toggle as Toggle, timeStamp);
			return;
		}
		if (span === null) {
			fire(n, "onPress", ev);
			return;
		}
		const press = (span as TextSpan).onPress;
		if (press !== null && spanAt(under as VoidNode, x, y) === span && admits(under as VoidNode, "onPress")) { (press as (e: NeonEvent) => void)(ev); }
	};

	// React's capture phase: the nodes from the root in to the target hear the event before the content does. The node
	// that stops a press holds the pointer until that button is up, as the target of a press does.
	const pointerFirst = (name: string, at: FirstPointer): boolean => {
		preventedFirst = false;
		pointerType = at.by;
		const target = pointerTarget(at.x, at.y);
		if (target === null) { return false; }
		const ev = pointerEvent(at.type, at.x, at.y, at.button, at.pressed, at.mods);
		if (at.type === "pointermove") {
			ev.movementX = at.dx;
			ev.movementY = at.dy;
		} else {
			ev.deltaX = at.dx;
			ev.deltaY = at.dy;
		}
		ev.deltaMode = at.deltaMode;
		const local = (target as VoidNode).ref.globalToLocal(vec2(at.x, at.y));
		ev.locationX = local.x;
		ev.locationY = local.y;
		for (const n of inputPath(target).reverse()) {
			if (n.disposed) { continue; }
			fire(n, name, ev);
			preventedFirst = ev.defaultPrevented && at.type === "pointerdown";
			if (!ev.propagationStopped) { continue; }
			preventedFirst = false;
			if (at.type === "pointerdown" && captured === null && capturedLayer === null && !n.disposed) {
				captured = n;
				capturedButton = at.button;
				loseFinger(ev);
			} else if (at.type === "pointerup" && at.button === capturedButton) {
				const holder = capturedLayer;
				captured = null;
				capturedLayer = null;
				loseFinger(ev);
				forgetTouch();
				liftTouch(holder, at.x, at.y);
				showCursor();
			}
			return true;
		}
		return false;
	};

	const tellLock = (node: HostNode | null): void => {
		const n = node as VoidNode | null;
		if (n !== null && !n.disposed && attached(n)) { fire(n, "onPointerLockChange", pointerEvent("pointerlockchange", lastX, lastY, 0 as int32, false)); }
	};

	const lockMoved = (lost: HostNode | null, gained: HostNode | null): void => {
		const layer = capturedLayer;
		if (layer !== null && lockedOut(layer as AreaLayer)) {
			capturedLayer = null;
			tellLayer(layer as AreaLayer, lastX, lastY, AreaPointerKind.Leave, pointerEvent("pointercancel", lastX, lastY, 0 as int32, false));
		}
		if (hoverLayer !== null && lockedOut(hoverLayer as AreaLayer)) { leaveLayer(lastX, lastY); }
		tellLock(lost);
		tellLock(gained);
	};

	const pointerDown = (x: float32, y: float32, button: int32, mods?: number, by?: string): boolean => {
		pointerType = by ?? "mouse";
		const ev = pointerEvent("pointerdown", x, y, button, true, mods);
		ev.defaultPrevented = preventedFirst;
		preventedFirst = false;
		if (capturedLayer !== null) {
			tellLayer(capturedLayer as AreaLayer, x, y, AreaPointerKind.Button, ev);
			return true;
		}
		const under = nodeUnder(x, y);
		const focusTarget = focusableAlong(inputPath(under));
		const span = under === null ? null : spanAt(under as VoidNode, x, y);
		const spanPress = span !== null && (span as TextSpan).onPress !== null;
		const takes = captured !== null || focusTarget !== null || spanPress || handles(under, PRESS_HANDLERS);
		hoverTo(under, x, y);
		if (captured === null && !spanPress) {
			const layer = topLayerTaking(x, y, AreaPointerKind.Button, ev, under, PRESS_HANDLERS, true);
			if (layer !== null) {
				capturedLayer = layer;
				capturedButton = button;
				loseFinger(ev);
				pointerAt("onPointerDown", slotNode(layer), x, y, ev);
				if (!ev.defaultPrevented) { focus(focusTarget !== null && (focusTarget as VoidNode).disposed ? null : focusTarget); }
				return true;
			}
		}
		const target = pointerTarget(x, y);
		const begins = captured === null && target !== null;
		if (begins) {
			captured = target;
			capturedButton = button;
		}
		pointerAt("onPointerDown", target, x, y, ev);
		if (!ev.defaultPrevented) {
			pressing = true;
			focus(focusTarget !== null && (focusTarget as VoidNode).disposed ? null : focusTarget);
			pressing = false;
		}
		const pressed = !ev.defaultPrevented && primary(button) && !spanPress && focusedNode !== null ? fieldOf(focusedNode as VoidNode) : null;
		if (pressed !== null && focusedNode === focusTarget) { pressField(pressed as Field, x, y, ev.timeStamp, ev.shiftKey); }
		if (begins && primary(button)) {
			pressNode = spanPress ? under : pressableOn(under);
			pressSpan = spanPress ? span : null;
			if (!fingerDown) { beginTouch(target, under, span, ev); }
		}
		return takes;
	};

	const pointerMove = (x: float32, y: float32, button: int32, pressed: boolean, mods?: number, movementX?: float32, movementY?: float32, by?: string): boolean => {
		pointerType = by ?? "mouse";
		const ev = pointerEvent("pointermove", x, y, button, pressed, mods);
		ev.movementX = movementX ?? 0.0;
		ev.movementY = movementY ?? 0.0;
		if (capturedLayer !== null) {
			tellLayer(capturedLayer as AreaLayer, x, y, AreaPointerKind.Motion, ev);
			pointerAt("onPointerMove", slotNode(capturedLayer as AreaLayer), x, y, ev);
			return true;
		}
		const under = nodeUnder(x, y);
		const takes = captured !== null || handles(under, HOVER_HANDLERS);
		if (captured !== null) { leaveLayer(x, y); }
		else {
			const over = topLayerTaking(x, y, AreaPointerKind.Motion, ev, under, HOVER_HANDLERS);
			if (over !== hoverLayer) {
				leaveLayer(x, y);
				hoverLayer = over;
			}
		}
		hoverTo(under, x, y);
		const drag = fieldDrag;
		if (drag !== null && !phone()) { dragField(drag as FieldDrag, takenAt((drag as FieldDrag).field, (drag as FieldDrag).grain, x, y)); }
		pointerAt("onPointerMove", pointerTarget(x, y), x, y, ev);
		if (!fingerDown) { tellTouch("touchmove", "onTouchMove", ev); }
		return takes;
	};

	const pointerUp = (x: float32, y: float32, button: int32, mods?: number, by?: string): boolean => {
		pointerType = by ?? "mouse";
		const ev = pointerEvent("pointerup", x, y, button, false, mods);
		const layer = capturedLayer;
		if (layer !== null) {
			if (button === capturedButton) { capturedLayer = null; }
			tellLayer(layer as AreaLayer, x, y, AreaPointerKind.Button, ev);
			pointerAt("onPointerUp", slotNode(layer as AreaLayer), x, y, ev);
			liftTouch(layer, x, y);
			return true;
		}
		const under = nodeUnder(x, y);
		if (fieldDrag !== null && primary(button)) {
			fieldDrag = null;
			clicks.release(x, y, ev.timeStamp);
		}
		hoverTo(under, x, y);
		const target = pointerTarget(x, y);
		const holder = captured;
		const ends = holder !== null && button === capturedButton;
		if (ends) {
			captured = null;
			showCursor();
		}
		pointerAt("onPointerUp", target, x, y, ev);
		liftTouch(null, x, y);
		if (ends && primary(button)) {
			endTouch("touchend", "onTouchEnd", ev);
			pressAt(under, x, y, ev.timeStamp);
		}
		return holder !== null || handles(under, PRESS_HANDLERS);
	};

	// A drop goes to the node under the drop point and bubbles, as a press does; the window put the pointer there first.
	const drop = (x: float32, y: float32, files: string[], text: string): boolean => {
		const under = deepestAt(tree, root, x, y, null);
		if (!handles(under, DROP_HANDLERS)) { return false; }
		const ev = pointerEvent("drop", x, y, 0 as int32, false);
		ev.files = files;
		ev.text = text;
		pointerAt("onDrop", under, x, y, ev);
		return true;
	};

	// Leaving ends the hover alone; a held button keeps its holder until its release or a pointerCancel (Godot viewport.cpp
	// NOTIFICATION_VP_MOUSE_EXIT @e7cfa294).
	const pointerLeave = (): void => {
		const x = lastX;
		const y = lastY;
		const holder = capturedLayer;
		if (holder !== null && holder !== hoverLayer) {
			tellLayer(holder as AreaLayer, x, y, AreaPointerKind.Leave, pointerEvent("pointerleave", x, y, 0 as int32, false));
		}
		leaveLayer(x, y);
		hoverTo(null, x, y);
	};

	const pointerCancel = (): void => {
		const x = lastX;
		const y = lastY;
		const layer = capturedLayer;
		capturedLayer = null;
		if (layer !== null) { tellLayer(layer as AreaLayer, x, y, AreaPointerKind.Leave, pointerEvent("pointercancel", x, y, 0 as int32, false)); }
		leaveLayer(x, y);
		const holder = captured;
		captured = null;
		fieldDrag = null;
		pressNode = null;
		pressSpan = null;
		if (holder !== null && !(holder as VoidNode).disposed && attached(holder as VoidNode)) {
			const ev = pointerEvent("pointercancel", x, y, capturedButton, false);
			pointerAt("onPointerCancel", holder, x, y, ev);
			if (!fingerDown) { tellTouch("touchcancel", "onTouchCancel", ev); }
		}
		if (!fingerDown) { forgetTouch(); }
		hoverTo(null, x, y);
	};

	const clickAt = (x: float32, y: float32): void => {
		pointerDown(x, y, 1 as int32);
		pointerUp(x, y, 1 as int32);
	};

	// The scroll offset a wheel asks of a scroller along its axis (Flutter scrollable.dart _pointerSignalEventDelta): one
	// notch is 120 points, and dy > 0 is away from the user (src/render/event.ms).
	const wheelDelta = (n: VoidNode, dx: float32, dy: float32, deltaMode: number): float64 => {
		const k: float32 = deltaMode === DOM_DELTA_LINE ? WHEEL_NOTCH_POINTS : 1.0;
		return (n.scroll as VoidScrollContext).horizontal ? (dx * k) as float64 : (0.0 - dy * k) as float64;
	};

	// RNW's OnPointerWheelChanged, as the native Windows host takes it (docs/WINDOWS.md §Wheel): from the node under the
	// pointer up to the root, the first enabled ScrollView that can move scrolls, one notch being 120 points, and one at
	// its limit passes the wheel to the one above. dy > 0 is away from the user (src/render/event.ms).
	// Flutter's pointer signal resolver: the innermost Scrollable whose physics accepts a user offset and whose clamped
	// target moves takes the wheel (scrollable.dart _receivedPointerSignal), so one at its limit passes it on.
	const wheelScroller = (under: VoidNode | null, dx: float32, dy: float32, deltaMode: number): VoidNode | null => {
		for (const n of inputPath(under)) {
			const p = n.position;
			if (p === null || !(p as ScrollPosition).haveDimensions) { continue; }
			const m = (p as ScrollPosition).metrics();
			if (!(p as ScrollPosition).physics.shouldAcceptUserOffset(m)) { continue; }
			const delta = wheelDelta(n, dx, dy, deltaMode);
			const target = Math.min(Math.max(m.pixels + delta, m.minScrollExtent), m.maxScrollExtent);
			if (delta !== 0.0 && target !== m.pixels) { return n; }
		}
		return null;
	};

	// A field scrolls its own text, and at its limit leaves the wheel to what holds it.
	const wheelField = (f: Field, dx: float32, dy: float32, deltaMode: number): boolean => {
		const k: float32 = deltaMode === DOM_DELTA_LINE ? WHEEL_NOTCH_POINTS : 1.0;
		const from = f.box.scroll();
		scrollField(f, from.x + dx * k, from.y - dy * k);
		const to = f.box.scroll();
		if (to.x === from.x && to.y === from.y) { return false; }
		woke();
		return true;
	};

	const scrollUnder = (under: VoidNode | null, dx: float32, dy: float32, deltaMode: number): boolean => {
		const f = under === null ? null : fieldOf(under as VoidNode);
		if (f !== null && wheelField(f as Field, dx, dy, deltaMode)) { return true; }
		const n = wheelScroller(under, dx, dy, deltaMode);
		if (n === null) { return false; }
		((n as VoidNode).position as ScrollPosition).pointerScroll(wheelDelta(n as VoidNode, dx, dy, deltaMode));
		return true;
	};

	const wheel = (x: float32, y: float32, dx: float32, dy: float32, deltaMode: number, mods?: number): boolean => {
		const ev = pointerEvent("wheel", x, y, 0 as int32, false, mods);
		ev.deltaX = dx;
		ev.deltaY = dy;
		ev.deltaMode = deltaMode;
		if (capturedLayer !== null) {
			tellLayer(capturedLayer as AreaLayer, x, y, AreaPointerKind.Wheel, ev);
			return true;
		}
		const under = nodeUnder(x, y);
		const zoomed = topLayerTaking(x, y, AreaPointerKind.Wheel, ev, under, WHEEL_HANDLERS);
		if (zoomed !== null) {
			pointerAt("onWheel", slotNode(zoomed as AreaLayer), x, y, ev);
			return true;
		}
		const heard = handles(under, WHEEL_HANDLERS);
		pointerAt("onWheel", under, x, y, ev);
		return scrollUnder(under, dx, dy, deltaMode) || heard;
	};


	const modalHearingKeys = (): VoidNode | null => {
		for (let i = modals.length - 1; i >= 0; i -= 1) {
			const modal = modals[i];
			if (!attached(modal) || !owned(modal)) { continue; }
			if (focusedNode === null) { return modal; }
			let region = tree.parentOf(modal) as VoidNode;
			while (region.tag === "modal" || region.zIndex === TOP_LAYER) { region = tree.parentOf(region) as VoidNode; }
			if (within(tree, focusedNode as VoidNode, region) || within(tree, region, focusedNode as VoidNode)) { return modal; }
		}
		return null;
	};

	const keyDown = (e: NeonEvent): void => {
		bubble("onKeyDown", e);
		if (e.defaultPrevented) { return; }
		if (e.key === "Escape" && !e.repeat && !e.propagationStopped && !e.isComposing && !e.imeHandled) {
			const modal = modalHearingKeys();
			if (modal !== null) {
				fire(modal as VoidNode, "onRequestClose", neonEvent("requestclose"));
				return;
			}
		}
		if (focusedNode === null) { return; }
		const f = fieldOf(focusedNode as VoidNode);
		if (f === null) { return; }
		const press = neonEvent("keypress");
		press.key = e.key;
		fire((f as Field).node, "onKeyPress", press);
		if (!e.isComposing && !e.imeHandled) { editField(f as Field, e); }
	};

	const keyUp = (e: NeonEvent): void => {
		bubble("onKeyUp", e);
	};

	const compose = (s: string, cursor: int32): void => {
		if (focusedNode === null) { return; }
		const c = clientOf(focusedNode as VoidNode);
		if (c === null) {
			const ev = neonEvent("preedit");
			ev.text = s;
			ev.cursor = cursor;
			bubble("onPreedit", ev);
			return;
		}
		const f = fieldOf(focusedNode as VoidNode);
		if (f !== null && !(f as Field).editable) { return; }
		setValue(c as ClientEntry, composeText((c as ClientEntry).value, s, cursor));
	};

	// Text the window delivers on its own (an IME commit): a text input client edits, any other focused node hears onTextInput.
	// A typed key's text reaches a client through commitText and a handler through the key event's `text`, so no key is heard twice.
	const textInput = (s: string): void => {
		if (focusedNode === null) { return; }
		if (clientOf(focusedNode as VoidNode) !== null) {
			commit(s);
			return;
		}
		const ev = neonEvent("textinput");
		ev.text = s;
		bubble("onTextInput", ev);
	};

	const setWindowFocus = (focused: boolean): void => {
		if (focused === windowFocused) { return; }
		if (!focused) { pointerCancel(); }
		windowFocused = focused;
		if (focusedNode === null) { return; }
		fire(focusedNode as VoidNode, focused ? "onFocus" : "onBlur", neonEvent(focused ? "focus" : "blur"));
		const f = fieldOf(focusedNode as VoidNode);
		if (f !== null) { showCaret(f as Field); }
		woke();
	};

	const flowText = (n: VoidNode): void => {
		if (n.isText) {
			const w = n.ref.content().w;
			if (n.para !== null && w > 0.0 && n.cell <= 0.0) { (n.para as NodeRef).setMaxWidth(w); }
			return;
		}
		if (n.bareText !== null) {
			if (n.flex !== null) { n.ref.setMaxWidth(n.ref.content().w); }
			return;
		}
		for (const c of tree.childrenOf(n)) { flowText(c); }
	};

	const insetOf = (yg: Ptr<YGNode>, edge: YGEdge): float32 => YGNodeLayoutGetPadding(yg, edge) + YGNodeLayoutGetBorder(yg, edge);

	// A one-line field's text sits inside the padding and centred, as RCTUITextField's textRectForBounds over UITextField, and
	// is cut at the padding's sides; several rows begin at the top and are cut on every side.
	const placeFieldText = (): void => {
		for (const f of fields) {
			if (f.node.yg === null) { continue; }
			const yg = f.node.yg as Ptr<YGNode>;
			const content = f.node.ref.content();
			const left = insetOf(yg, YGEdge.YGEdgeLeft);
			const top = insetOf(yg, YGEdge.YGEdgeTop);
			const w: float32 = Math.max(0.0, content.w - left - insetOf(yg, YGEdge.YGEdgeRight));
			const room = content.h - top - insetOf(yg, YGEdge.YGEdgeBottom);
			const h: float32 = f.rows ? Math.max(0.0, room) : content.h;
			const before = f.box.content();
			f.box.setPosition(left, f.rows ? top : 0.0);
			f.box.setSize(w, h);
			if (f.rows) { f.label.setMaxWidth(Math.max(w - CARET_WIDTH, 1.0)); }
			else { f.label.setPosition(0.0, top + Math.max(0.0, (room - f.label.lineBoxAt(0).height) * 0.5)); }
			const by = f.box.scroll();
			if (before.w !== w || before.h !== h) { revealCaret(f); } else { scrollField(f, by.x, by.y); }
		}
	};

	const frameOf = (n: VoidNode): Frame => {
		const at = layoutOrigin(n);
		const c = n.ref.content();
		return { x: at.x, y: at.y, w: c.w, h: c.h };
	};

	// Each scroller's viewport and content extent to its position, until its physics accepts them as Flutter's
	// RenderViewport does (at most 10 corrections, viewport.dart _maxLayoutCyclesPerChild), then its pixels on the scroll.
	const fitScrollers = (): void => {
		for (const n of scrollers) {
			const own = frameOf(n);
			let right = own.w;
			let bottom = own.h;
			for (const c of tree.childrenOf(n)) {
				const f = frameOf(c);
				if (f.x + f.w > right) { right = f.x + f.w; }
				if (f.y + f.h > bottom) { bottom = f.y + f.h; }
			}
			n.contentWidth = right;
			n.contentHeight = bottom;
			const p = n.position as ScrollPosition;
			const horizontal = (n.scroll as VoidScrollContext).horizontal;
			const viewport = (horizontal ? own.w : own.h) as float64;
			const extent = (horizontal ? right : bottom) as float64;
			p.applyViewportDimension(viewport);
			let corrections: int32 = 0;
			while (!p.applyContentDimensions(0.0, Math.max(0.0, extent - viewport))) {
				corrections += 1;
				if (corrections >= 10) { throw new Error(`void host: a ScrollView's position corrected its offset ${corrections} times in one layout`); }
			}
			showScroll(n);
		}
	};

	let islands: IslandBox[] = [];
	const layoutIslands = (n: VoidNode): void => {
		for (const c of tree.childrenOf(n)) {
			if (n.raw && !c.raw && c.flex !== null) {
				const box = n.ref.content();
				islands.push({ raw: n, w: box.w, h: box.h });
				layoutPassAt(layoutOf(tree, c), box.w, box.h, rootDirection, laidScale);
			}
			layoutIslands(c);
		}
	};

	const islandResized = (): boolean => {
		for (const i of islands) {
			if (i.raw.disposed) { return true; }
			const box = i.raw.ref.content();
			if (box.w !== i.w || box.h !== i.h) { return true; }
		}
		return false;
	};

	let lastFired: VoidNode[] = [];
	let layoutRound: int32 = 0;
	const fireLayoutsFiredAny = (): boolean => {
		let fired = false;
		lastFired = [];
		layoutRound += 1;
		for (const e of events.slice(0)) {
			if (scene.isClosed()) { return fired; }
			if (e.name !== "onLayout" || e.node.disposed || !attached(e.node)) { continue; }
			const n = e.node;
			const now = frameOf(n);
			const last = n.laid;
			const heardThisRound = n.laidRound === layoutRound;
			if (!heardThisRound && last !== null && last.x === now.x && last.y === now.y && last.w === now.w && last.h === now.h) { continue; }
			n.laid = now;
			n.laidRound = layoutRound;
			const ev = neonEvent("layout");
			ev.x = now.x;
			ev.y = now.y;
			ev.width = now.w;
			ev.height = now.h;
			e.handler(ev);
			fired = true;
			if (!heardThisRound) { lastFired.push(n); }
		}
		return fired;
	};

	const deliverLoads = (): void => {
		const due = loads;
		loads = [];
		unsettledImages -= due.length as int32;
		for (const load of due) {
			const n = load.node;
			if (n.disposed || n.imageSource !== load.source) { continue; }
			const e = neonEvent(load.error === "" ? "load" : "error");
			e.value = load.error;
			const heard = fire(n, load.error === "" ? "onLoad" : "onError", e);
			if (load.error !== "" && !heard) { console.error(load.error); }
		}
	};

	// An Image is asked for at the size it is laid out at, and again when its box or its mode needs another copy. One
	// with no size, or drawn stretched or repeated, takes the whole file.
	const askImages = (): void => {
		for (const n of images.slice(0)) {
			const last = n.imageAsk;
			if (last === null || n.disposed || !attached(n)) { continue; }
			const box = frameOf(n);
			const width = Math.ceil(box.w * laidScale) as number;
			const height = Math.ceil(box.h * laidScale) as number;
			const sized = width > 0 && height > 0 && n.imageMode !== "stretch" && n.imageMode !== "repeat";
			if (!last.waiting) {
				const held = n.awaitedImage ?? n.image;
				if (held === null || wholeFile((held as ImageTexture).entry, last)) { continue; }
				if (sized && n.imageMode === last.mode && !outgrown(last, width, height)) { continue; }
			}
			dropAwaitedImage(n);
			const ask: ImageAsk = { url: last.url, waiting: false, mode: n.imageMode, width: sized ? width : 0, height: sized ? height : 0 };
			n.imageAsk = ask;
			askImage(n, n.imageSource, ask);
		}
	};

	const layoutPasses = (w: float32, h: float32): void => {
		flush();
		deliverLoads();
		flush();
		for (let pass = 0; pass < LAYOUT_PASSES; pass += 1) {
			if (scene.isClosed()) { return; }
			layoutStale = false;
			islands = [];
			version += 1;
			gatherStrings(root);
			layoutPassAt(layoutOf(tree, root), w, h, rootDirection, laidScale);
			layoutIslands(root);
			flowText(root);
			placeFieldText();
			fitScrollers();
			const settled = !flush((): boolean => fireLayoutsFiredAny());
			sceneChangePending = false;
			if (settled) {
				askImages();
				return;
			}
		}
		const refusal = `void host: onLayout handlers still change the layout after ${LAYOUT_PASSES} passes in one frame; a handler that sets what it measures must settle`;
		let unheard = lastFired.length === 0;
		for (const n of lastFired) {
			if (n.disposed) { continue; }
			const e = neonEvent("error");
			e.value = refusal;
			if (!fire(n, "onError", e)) { unheard = true; }
		}
		if (unheard) { throw new Error(refusal); }
	};

	let laidWidth: float32 = -1.0;
	let laidHeight: float32 = -1.0;
	let laying = false;
	const owesLayout = (): boolean => layoutStale || loads.length > 0;
	const layout = (w: float32, h: float32, pointScale?: float32): void => {
		const scale = pointScale ?? 1.0;
		flush();
		if (!owesLayout() && w === laidWidth && h === laidHeight && scale === laidScale && !islandResized()) {
			fitScrollers();
			return;
		}
		laidWidth = w;
		laidHeight = h;
		laidScale = scale;
		laying = true;
		try { layoutPasses(w, h); } finally { laying = false; }
		endFontWaits((n: VoidNode): boolean => n.awaitedFont === null);
	};

	// The host lays out as it starts the frame it was asked for, so the next change asks again. A picture that was ready
	// at once has its onLoad still to come, on a frame of its own.
	const layoutFrame = (w: float32, h: float32, pointScale?: float32): void => {
		try { layout(w, h, pointScale); } finally { signaled = false; }
		if (loads.length > 0) { askLayout(); }
	};

	const settled = (node: HostNode): VoidNode | null => {
		const n = node as VoidNode;
		if (n.disposed || !attached(n)) { return null; }
		if (!laying && laidWidth >= 0.0 && (sceneChangePending || scene.isDirty())) { layout(laidWidth, laidHeight, laidScale); }
		return n.disposed || !attached(n) ? null : n;
	};

	host.features.measureInWindow = (node: HostNode): Result<MeasureRect, MeasureError> => {
		if (laidWidth < 0.0) { return Result.err(MeasureError.NotLaidOut); }
		const at = settled(node);
		if (at === null) { return Result.err(MeasureError.NotMounted); }
		const n = at as VoidNode;
		const f = frameOf(n);
		const a = n.ref.localToGlobal(vec2(0.0, 0.0));
		const b = n.ref.localToGlobal(vec2(f.w, 0.0));
		const c = n.ref.localToGlobal(vec2(0.0, f.h));
		const d = n.ref.localToGlobal(vec2(f.w, f.h));
		const left = Math.min(Math.min(a.x, b.x), Math.min(c.x, d.x));
		const top = Math.min(Math.min(a.y, b.y), Math.min(c.y, d.y));
		const right = Math.max(Math.max(a.x, b.x), Math.max(c.x, d.x));
		const bottom = Math.max(Math.max(a.y, b.y), Math.max(c.y, d.y));
		return Result.ok({ x: left as number, y: top as number, width: (right - left) as number, height: (bottom - top) as number });
	};

	host.features.measureLayout = (node: HostNode, ancestor: HostNode): Result<MeasureRect, MeasureError> => {
		if (laidWidth < 0.0) { return Result.err(MeasureError.NotLaidOut); }
		const at = settled(node);
		if (at === null || settled(ancestor) === null) { return Result.err(MeasureError.NotMounted); }
		const n = at as VoidNode;
		let x: float32 = 0.0;
		let y: float32 = 0.0;
		const top = ancestor as VoidNode;
		let up: VoidNode | null = n;
		while (up !== top) {
			if (up === null) { return Result.err(MeasureError.NotAncestor); }
			const f = frameOf(up as VoidNode);
			x += f.x;
			y += f.y;
			up = tree.parentOf(up as VoidNode);
		}
		const own = frameOf(n);
		return Result.ok({ x: x as number, y: y as number, width: own.w as number, height: own.h as number });
	};

	const imeRect = (): CaretRect | null => {
		if (focusedNode === null) { return null; }
		const n = focusedNode as VoidNode;
		const c = clientOf(n);
		if (c === null) {
			if (n.imeBox === null) { return null; }
			const box = n.imeBox as CaretRect;
			const at = n.ref.localToGlobal(vec2(box.x, box.y));
			return { x: at.x, y: at.y, w: box.w, h: box.h };
		}
		const f = fieldOf(n);
		if (f !== null && !(f as Field).editable) { return null; }
		const r = (c as ClientEntry).client.caretRect();
		const at = n.ref.localToGlobal(vec2(r.x, r.y));
		return { x: at.x, y: at.y, w: r.w, h: r.h };
	};

	const ownText = (n: VoidNode): string => {
		if (n.isText) {
			let out = "";
			const held = tree.spansOf(n);
			if (held !== null) { for (const span of held as TextSpan[]) { out += span.text; } }
			return out;
		}
		if (n.bareText !== null) { return n.bareText as string; }
		return n.ref.kind() === DrawKind.Label ? n.ref.labelText() : "";
	};

	const valueOf = (n: VoidNode): string | null => {
		if (n.toggle !== null) { return (n.toggle as Toggle).on ? "true" : "false"; }
		const c = clientOf(n);
		if (c !== null) { return (c as ClientEntry).value.text; }
		const f = fieldOf(n);
		return f !== null ? (f as Field).committed : null;
	};

	const describe = (n: VoidNode): DevNode => {
		const at = n.ref.localToGlobal(vec2(0.0, 0.0));
		const f = frameOf(n);
		return {
			tag: n.tag,
			text: ownText(n),
			value: valueOf(n),
			focused: focusedNode === n,
			pressable: hasHandler(n, "onPress"),
			x: at.x,
			y: at.y,
			w: f.w,
			h: f.h,
			children: [],
		};
	};

	const snapshot = (n: VoidNode): DevNode => {
		const d = describe(n);
		for (const c of tree.childrenOf(n)) {
			if (!c.disposed) { d.children.push(snapshot(c)); }
		}
		return d;
	};

	// A layer inside a Text paints after the Text's paragraph, at a slot kept as the Text's last child.
	// A layer under a display: "none" ancestor is not drawn, so it takes no pointer either.
	const layerShown = (anchor: LayerAnchor): boolean => {
		const start = anchor.inText ? spanText(anchor.node) : anchor.node as HostNode;
		if (start === null) { return false; }
		let n: VoidNode | null = live(start as HostNode, "layerShown");
		while (n !== null) {
			const at = n as VoidNode;
			if (at.disposed || (at.style !== null && (at.style as Style).display === "none")) { return false; }
			n = tree.parentOf(at);
		}
		return true;
	};

	const layerSlot = (anchor: LayerAnchor): NodeRef | null => {
		if (!anchor.inText) {
			const n = live(anchor.node, "layerSlot");
			if (!n.ref.order().layerSlot) {
				n.ref.setLayerSlot(true);
				woke();
			}
			return n.ref;
		}
		const text = spanText(anchor.node);
		if (text === null) { return null; }
		const t = live(text as HostNode, "layerSlot");
		if (t.slot === null) {
			const made = scene.group();
			made.setLayerSlot(true);
			t.ref.addChild(made);
			t.slot = made;
			woke();
		}
		return t.slot as NodeRef;
	};

	return {
		host, root, tree, scene, close, layerKeepsFinger, clickAt, hearsFirst, pointerFirst, pointerDown, pointerMove, pointerUp, fingerTouch, scrollBlocker: (): VoidNode | null => blocker, wheel, drop, pointerLeave, pointerCancel, textInput, keyDown, keyUp,
		takesPointer: (n: VoidNode): boolean => takesPointer(tree, n),
		hearsScripted: owned,
		foreignOver,
		setLayers: (paintOrder: () => AreaLayer[]): void => { layerOrder = paintOrder; },
		commitText: commit, composeText: compose, pasteText, setWindowFocus, layout: layoutFrame,
		useClipboard: (c: TextClipboard | null): TextClipboard | null => {
			const before = clipboard;
			clipboard = c;
			return before;
		},
		onEditCommands: (listener: (commands: EditAction[]) => void): void => { editListener = listener; },
		editCommand: (action: EditAction): void => {
			const f = focusedNode === null ? null : fieldOf(focusedNode as VoidNode);
			if (f !== null) { runEdit(f as Field, { action, unit: EditUnit.Document, forward: true }); }
		},
		focus: (n: VoidNode | null): void => { focus(n); },
		focused: (): VoidNode | null => focusedNode,
		imeRect, attachTextInput, setEditingState, layerSlot, layerShown,
		layerAfter: (layer: AreaLayer, other: AreaLayer): boolean => {
			const upper = slotNode(layer);
			const lower = slotNode(other);
			return upper !== null && lower !== null && paintsAfterSlot(tree, upper as VoidNode, lower as VoidNode);
		},
		onDirty: (fn: () => void): void => { dirtyListener = fn; },
		onCursor: (fn: (cursor: Cursor) => void): void => { cursorListener = fn; },
		statusBar: (): StatusBarLook | null => statusBar,
		lockPointerThrough: (window: WindowPointerLock): void => {
			pointerLock = new AreaPointerLock(window, lockMoved);
			host.features.pointerLock = (pointerLock as AreaPointerLock).host();
		},
		pointerLock: (): VoidNode | null => {
			if (pointerLock !== null) { (pointerLock as AreaPointerLock).follow(); }
			return locked();
		},
		mutate: (body: () => void): void => {
			const clear = scene.clear;
			const camera = scene.cam;
			const smooth = scene.defaultSmooth;
			const scale = scene.scaleMode;
			const width = scene.designW;
			const height = scene.designH;
			try { body(); } finally {
				if (clear != scene.clear || camera != scene.cam || smooth !== scene.defaultSmooth ||
					scale !== scene.scaleMode || width !== scene.designW || height !== scene.designH) {
					sceneChangePending = true;
				}
				woke();
			}
		},
		snapshot: (): DevNode => snapshot(root),
		describe,
		settle: (n: VoidNode): VoidNode | null => settled(n as HostNode),
		laidOut: (): boolean => laidWidth >= 0.0,
		layoutPending: (): boolean => laidWidth >= 0.0 && owesLayout(),
		version: (): int32 => version,
		hitAt: (x: float32, y: float32): VoidNode | null => deepestAt(tree, root, x, y, null),
		hitFrom: (top: VoidNode, x: float32, y: float32): VoidNode | null => deepestAt(tree, top, x, y, null),
		guarded: (top: VoidNode, cleanup: boolean, body: () => void): string | null => {
			if (guardTop !== null) { return GUARD_NESTED; }
			guardTop = top;
			guardCleanup = cleanup;
			guardBlock = null;
			try {
				body();
			} finally {
				guardTop = null;
				guardCleanup = false;
			}
			return guardBlock;
		},
		lastBlocked: (): string | null => guardBlock,
		inGesture: (): boolean => captured !== null || capturedLayer !== null || touchTarget !== null || pressNode !== null || pressSpan !== null,
		abortGesture: (): void => {
			try {
				if (fingerDown) { fingerTouch(TouchPhase.Cancel, lastX, lastY); }
				pointerCancel();
			} finally {
				captured = null;
				capturedLayer = null;
				pressNode = null;
				pressSpan = null;
				fingerDown = false;
				forgetTouch();
				hovered = hoveredOutside();
				hoverLayer = null;
			}
		},
		wheelReach: (hit: VoidNode, top: VoidNode, dx: float32, dy: float32, deltaMode: number): WheelReach => {
			const heard = pathWithin(hit, top).some((n: VoidNode): boolean => hasHandler(n, "onWheel"));
			return { scroller: wheelScroller(hit, dx, dy, deltaMode), heard };
		},
		focusHeldOutside: (hit: VoidNode, top: VoidNode): VoidNode | null =>
			focusableAlong(pathWithin(hit, top)) === null ? null : focusHeldOutside(top),
		takesFocus: focusable,
	};
}
