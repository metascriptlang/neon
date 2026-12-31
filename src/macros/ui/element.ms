// element macro — JSX → a NeonNode: `(host, parent, before) => void`, a function
// that performs the host ops itself (docs/RENDER-MODEL.md). Nested lowercase
// elements flatten INLINE into the one mount block (D3): a single statement
// list, temps numbered across the whole tree (_r0/_r1/... elements, _t0/...
// dynamic texts, _k0/... component children, _s0/... style temps), child subtree
// emitted depth-first then appended to its parent — no per-level closure, no
// per-level call. A subtree with a static skeleton is built once and cloned per
// mount instead (D4, src/render/template.ms).
//
// Component tags, Show and For do NOT flatten: their structure changes at
// runtime, so they stay runtime calls through createComponent.

import { Node, NodeKind, DeclKind, NodeFlag, childCount, childAt, bindSym, sameType, getType, getTypeImpl, getImpl, SymbolKind, define, expansionFile, resolveType, stringValue, intValue, isFloatLiteral, typeKind, TypeKind } from "std/meta";
import { foreignTagNames, hyphenatedAttributeNames, refusedAttributeNames } from "../../render/htmlTags";
import { isReactiveExpr, isEventName, peelHidden } from "./reactive";
import { accessor } from "../../core/signal";
import { NeonNode as _NeonNode } from "../../render/hostTypes";
import { given, mountChild, nodeOf } from "../../render/node";
import { Kids as _Kids, NoKids as _NoKids } from "../../render/hostTag";
import { bindTextContent, mountText, setTextContent } from "../../render/paragraph";
import {
	accessible as _accessible, accessibilityLabel as _accessibilityLabel, accessibilityHint as _accessibilityHint, nativeID as _nativeID,
	accessibilityRole as _accessibilityRole, role as _role, accessibilityState as _accessibilityState, accessibilityValue as _accessibilityValue,
	accessibilityLiveRegion as _accessibilityLiveRegion, importantForAccessibility as _importantForAccessibility,
	accessibilityElementsHidden as _accessibilityElementsHidden, accessibilityViewIsModal as _accessibilityViewIsModal,
	accessibilityLabelledBy as _accessibilityLabelledBy, accessibilityActions as _accessibilityActions, tabIndex as _tabIndex, className as _className,
	focusable as _focusable, imeRect as _imeRect, numberOfLines as _numberOfLines, ellipsizeMode as _ellipsizeMode, selectable as _selectable,
	ref as _ref, refOrNone as _refOrNone, shapingBreaks as _shapingBreaks,
	scrollEnabled as _scrollEnabled, showsHorizontalScrollIndicator as _showsHorizontalScrollIndicator, showsVerticalScrollIndicator as _showsVerticalScrollIndicator, pagingEnabled as _pagingEnabled,
	keyboardDismissMode as _keyboardDismissMode, keyboardShouldPersistTaps as _keyboardShouldPersistTaps, maintainVisibleContentPosition as _maintainVisibleContentPosition, source as _source,
	resizeMode as _resizeMode, blurRadius as _blurRadius, switch_value as _switch_value, value as _value, disabled as _disabled,
	thumbColor as _thumbColor, trackColorOn as _trackColorOn, trackColorOff as _trackColorOff, animating as _animating,
	hidesWhenStopped as _hidesWhenStopped, color as _color,
	android_ripple as _android_ripple, defaultValue as _defaultValue, placeholder as _placeholder, placeholderTextColor as _placeholderTextColor,
	editable as _editable, autoFocus as _autoFocus, autoCorrect as _autoCorrect, blurOnSubmit as _blurOnSubmit, autoCapitalize as _autoCapitalize,
	maxLength as _maxLength, keyboardType as _keyboardType, returnKeyType as _returnKeyType, inputAccessoryViewID as _inputAccessoryViewID,
	selection as _selection, onChangeText as _onChangeText, onSelectionChange as _onSelectionChange,
} from "../../components/props";
import { viewRefOf } from "../../render/viewHandle";
import { applyRef, applyStaticStyle, bindAttr, bindStyleAll, bindStyleFields, bindStyleProp, bindText, composeRefs, setupRef, writeAttr } from "../../render/bind";
import { place } from "../../render/reconcile";
import { childOf, createTemplate, mountTemplate, siblingOf } from "../../render/template";
import { createComponent } from "../../render/component";
import { Style as _Style, emptyStyle, layerStyles, styleOf } from "../../render/style";
import { caseWhen, showWhen } from "./flow";
import { setAttr, removeAttr } from "../../render/hostAttrs";
import { activityIndicatorTag, switchTag } from "../../render/hostControls";
import { addEvent, handlerOf, takenBy } from "../../render/hostEvents";
import { metaTag, titleTag } from "../../render/hostHead";
import { imageTag } from "../../render/hostImage";
import { addLayout } from "../../render/hostLayout";
import { modalTag } from "../../render/hostModal";
import { multilineTag } from "../../render/hostMultiline";
import { addPress } from "../../render/hostPress";
import { scrollViewTag } from "../../render/hostScrollView";
import { setStyle } from "../../render/hostStyle";
import { svgTag } from "../../render/hostSvg";
import { addTouch } from "../../render/hostTouch";
import { flowTags, htmlTables } from "./ownTags";
import { stylesOverlap } from "../style/fields";

function trimEdgeSpaces(s: string, fromStart: boolean, fromEnd: boolean): string {
	let lo = 0;
	let hi = s.length;
	if (fromStart) {
		while (lo < hi && s.charAt(lo) === " ") { lo = lo + 1; }
	}
	if (fromEnd) {
		while (hi > lo && s.charAt(hi - 1) === " ") { hi = hi - 1; }
	}
	return s.slice(lo, hi);
}

// JSX whitespace rule (Babel cleanJSXElementLiteralChild): a text child that
// spans lines has each line's indentation stripped and is rejoined with single
// spaces; a whitespace-only one collapses to "" and is dropped by the caller.
// Text with no newline is significant and passes through untouched.
export function cleanJsxText(raw: string): string {
	let hasNewline = false;
	let i = 0;
	while (i < raw.length) {
		const ch = raw.charAt(i);
		if (ch === "\n" || ch === "\r") { hasNewline = true; break; }
		i = i + 1;
	}
	if (!hasNewline) { return raw; }

	const lines: string[] = [];
	let cur = "";
	i = 0;
	while (i < raw.length) {
		const ch = raw.charAt(i);
		if (ch === "\n") { lines.push(cur); cur = ""; }
		else if (ch === "\t") { cur = cur + " "; }
		else if (ch !== "\r") { cur = cur + ch; }
		i = i + 1;
	}
	lines.push(cur);

	let lastNonEmpty = -1;
	i = 0;
	while (i < lines.length) {
		if (trimEdgeSpaces(lines[i], true, true) !== "") { lastNonEmpty = i; }
		i = i + 1;
	}

	let out = "";
	i = 0;
	while (i < lines.length) {
		const line = trimEdgeSpaces(lines[i], i !== 0, i !== lines.length - 1);
		if (line !== "") {
			out = i !== lastNonEmpty ? out + line + " " : out + line;
		}
		i = i + 1;
	}
	return out;
}

export macro named(tag: Node, name: Node): Node { return name; }

export macro element(node: Node): Node {
	const L = node.line;
	const C = node.column;
	const boundAccessor = bindSym("accessor") as Node;
	const boundApplyRef = bindSym("applyRef") as Node;
	const boundApplyStaticStyle = bindSym("applyStaticStyle") as Node;
	const boundBindAttr = bindSym("bindAttr") as Node;
	const boundBindStyleAll = bindSym("bindStyleAll") as Node;
	const boundStyleOf = bindSym("styleOf") as Node;
	const boundBindStyleFields = bindSym("bindStyleFields") as Node;
	const boundBindStyleProp = bindSym("bindStyleProp") as Node;
	const boundBindText = bindSym("bindText") as Node;
	const boundChildOf = bindSym("childOf") as Node;
	const boundComposeRefs = bindSym("composeRefs") as Node;
	const boundCreateComponent = bindSym("createComponent") as Node;
	const boundCreateTemplate = bindSym("createTemplate") as Node;
	const boundEmptyStyle = bindSym("emptyStyle") as Node;
	const boundLayerStyles = bindSym("layerStyles") as Node;
	const boundMountChild = bindSym("mountChild") as Node;
	const boundMountTemplate = bindSym("mountTemplate") as Node;
	const boundNodeOf = bindSym("nodeOf") as Node;
	const boundPlace = bindSym("place") as Node;
	const boundGiven = bindSym("given") as Node;
	const boundMountText = bindSym("mountText") as Node;
	const boundSetText = bindSym("setTextContent") as Node;
	const boundBindContent = bindSym("bindTextContent") as Node;
	const boundSetupRef = bindSym("setupRef") as Node;
	const boundSiblingOf = bindSym("siblingOf") as Node;
	const boundWriteAttr = bindSym("writeAttr") as Node;
	const boundSetAttr = bindSym("setAttr") as Node;
	const boundRemoveAttr = bindSym("removeAttr") as Node;
	const boundSetStyle = bindSym("setStyle") as Node;
	const boundAddEvent = bindSym("addEvent") as Node;
	const boundAddLayout = bindSym("addLayout") as Node;
	const boundAddPress = bindSym("addPress") as Node;
	const boundAddTouch = bindSym("addTouch") as Node;
	const boundTagNames = new Map<string, Node>();
	boundTagNames.set("activityindicator", bindSym("activityIndicatorTag") as Node);
	boundTagNames.set("image", bindSym("imageTag") as Node);
	boundTagNames.set("meta", bindSym("metaTag") as Node);
	boundTagNames.set("modal", bindSym("modalTag") as Node);
	boundTagNames.set("multilinetextinput", bindSym("multilineTag") as Node);
	boundTagNames.set("scrollview", bindSym("scrollViewTag") as Node);
	boundTagNames.set("svg", bindSym("svgTag") as Node);
	boundTagNames.set("switch", bindSym("switchTag") as Node);
	boundTagNames.set("title", bindSym("titleTag") as Node);
	const boundShowWhen = bindSym("showWhen") as Node;
	const boundCaseWhen = bindSym("caseWhen") as Node;
	const ownTags = flowTags();
	let styleShape: Node | null = null;
	const boundKids = bindSym("_Kids") as Node;
	const boundNoKids = bindSym("_NoKids") as Node;
	const boundHandlerOf = bindSym("handlerOf") as Node;
	const boundViewRefOf = bindSym("viewRefOf") as Node;
	const boundTakenBy = bindSym("takenBy") as Node;
	const hostTags = new Map<string, Node | null>();
	const namedTags: string[] = [];
	const boundNamed = bindSym("named") as Node;
	// What a tag is given is read when the tag is made, and the tag may be mounted later: `early` says that the spot being
	// written belongs to that moment, and made() takes a value that could be another by then out of the mount.
	let early = false;
	const madeValues: Node[] = [];
	let styleIdx = 0;
	const nodeTypeOfNeon = getType(bindSym("_NeonNode") as Node);
	const neonSource = (boundAccessor.resolvedSym.modulePath as string).slice(0, -"core/signal.ms".length);
	function flowTag(name: string): Node {
		for (const tag of ownTags) { if (tag.resolvedSym.name === name) { return tag; } }
		throw new Error("element: " + name + " is not a control flow tag");
	}
	const flowModule = boundShowWhen.resolvedSym.modulePath;
	// The name flow.ms declares the tag under, whatever this file calls it; "" for any other component.
	function flowName(c: Node): string {
		if (c.jsxTag.indexOf(".") >= 0) { return ""; }
		const tag = c.typeExpr;
		const sym = tag !== null && tag.resolvedSym !== null ? tag : bindSym(c.jsxTag);
		return sym !== null && sym.resolvedSym.modulePath === flowModule ? sym.resolvedSym.name : "";
	}
	function isFlow(c: Node, name: string): boolean { return flowName(c) === name; }
	const neonHostTags = ["view", "text", "textinput", "multilinetextinput", "pressable", "scrollview", "activityindicator", "switch", "image", "webview", "camera", "statusbar"];
	let htmlTable: Node | null = null;
	let htmlGlobals: Node | null = null;
	let domClasses: Node | null = null;
	function kidsOf(n: Node): Node[] {
		return n.kind === NodeKind.JSXFragment ? n.jsxFragChildren : n.jsxChildren;
	}
	function peelTypeRef(t: Node): Node {
		let cur = t;
		while (cur.kind === NodeKind.TypeGeneric) {
			const b = cur.typExprBase;
			if (b.kind !== NodeKind.Identifier) { return cur; }
			if (b.name !== "Ref" && b.name !== "Borrow" && b.name !== "Cursor" && b.name !== "Lent") { return cur; }
			if (cur.typExprArgs.length !== 1) { return cur; }
			cur = cur.typExprArgs[0];
		}
		return cur;
	}
	function isAccessorType(t: Node): boolean {
		if (t.kind !== NodeKind.TypeGeneric) { return false; }
		const b = t.typExprBase;
		return b.kind === NodeKind.Identifier && b.name === "Accessor";
	}
	function isMapType(t: Node): boolean {
		const at = peelTypeRef(t);
		if (at.kind !== NodeKind.TypeGeneric) { return false; }
		const b = at.typExprBase;
		return b.kind === NodeKind.Identifier && b.name === "Map";
	}
	function unionHasNull(t: Node): boolean {
		if (t.kind !== NodeKind.TypeUnion) { return false; }
		for (const m of t.typExprMembers) {
			if (m.kind === NodeKind.Identifier && m.name === "null") { return true; }
		}
		return false;
	}
	function clonePath(e: Node): Node | null {
		const p = peelHidden(e);
		if (p.kind === NodeKind.Identifier) {
			return { kind: NodeKind.Identifier, line: p.line, column: p.column, name: p.name };
		}
		if (p.kind === NodeKind.MemberExpr) {
			const base = clonePath(p.object);
			if (base === null) { return null; }
			return { kind: NodeKind.MemberExpr, line: p.line, column: p.column, object: base as Node, property: p.property, isOptional: false };
		}
		return null;
	}
	function expandAttrs(list: Node[]): Node[] {
		let names: string[] = [];
		let out: Node[] = [];
		for (const a of list) {
			if (a.kind === NodeKind.JSXAttribute) {
				let at = -1;
				for (let i = 0; i < names.length; i = i + 1) { if (names[i] === a.jsxAttrName) { at = i; } }
				if (at >= 0) { out[at] = a; } else { names.push(a.jsxAttrName); out.push(a); }
				continue;
			}
			if (a.kind !== NodeKind.JSXSpreadAttribute) { continue; }
			const arg = a.jsxSpreadArg;
			const argType = arg.nodeType;
			if (argType === null) {
				error("a spread needs a typed object: annotate the value being spread", a as Node);
				continue;
			}
			const t = objectType(argType);
			if (t === null || t.typExprFieldNames.length === 0 || isMapType(argType)) {
				error("a spread needs an object type with named fields — a map or an index signature has no names to read at compile time", a as Node);
				continue;
			}
			if (clonePath(arg) === null) {
				error("a spread needs a variable or a field, not an expression: it is read once per prop", a as Node);
				continue;
			}
			for (let i = 0; i < t.typExprFieldNames.length; i = i + 1) {
				const fname = t.typExprFieldNames[i];
				const ftype = t.typExprFieldTypes[i];
				if (fname === "children") {
					error("children cannot come from a spread: pass it as a child of the element", a as Node);
					continue;
				}
				const isEvent = isEventName(fname);
				if (isEvent && unionHasNull(ftype)) {
					error("a nullable " + fname + " handler is not supported yet: give the prop a non-null handler", a as Node);
					continue;
				}
				if (fname === "style" && unionHasNull(ftype)) {
					error("a nullable style is not supported yet: pass an empty style instead of null", a as Node);
					continue;
				}
				let value: Node = {
					kind: NodeKind.MemberExpr, line: a.line, column: a.column,
					object: clonePath(arg) as Node, property: fname, isOptional: false,
				};
				if (isAccessorType(ftype)) {
					value = { kind: NodeKind.CallExpr, line: a.line, column: a.column, callee: value, arguments: [] };
				}
				const attrNode: Node = {
					kind: NodeKind.JSXAttribute, line: a.line, column: a.column,
					jsxAttrName: fname, jsxAttrValue: value,
				};
				let at = -1;
				for (let j = 0; j < names.length; j = j + 1) { if (names[j] === fname) { at = j; } }
				if (at >= 0) { out[at] = attrNode; } else { names.push(fname); out.push(attrNode); }
			}
		}
		return out;
	}
	function loadHtmlTable(at: Node): boolean {
		if (htmlTable === null) {
			const tables = htmlTables();
			htmlTable = objectType(tables[0]);
			htmlGlobals = objectType(tables[1]);
		}
		if (htmlTable === null || htmlGlobals === null) {
			error("<" + at.jsxTag + "> is checked against the HTML tag table, which is not in scope: name neon's src/converters in build.ms globalImports", at);
			return false;
		}
		return true;
	}
	function fieldType(obj: Node, name: string): Node | null {
		for (let i = 0; i < obj.typExprFieldNames.length; i = i + 1) {
			if (obj.typExprFieldNames[i] === name) { return obj.typExprFieldTypes[i]; }
		}
		return null;
	}
	function editDistance(a: string, b: string): number {
		let before: number[] = [];
		let prev: number[] = [];
		for (let j = 0; j <= b.length; j = j + 1) { prev.push(j); }
		for (let i = 1; i <= a.length; i = i + 1) {
			let cur: number[] = [i];
			for (let j = 1; j <= b.length; j = j + 1) {
				let best = prev[j] + 1;
				if (cur[j - 1] + 1 < best) { best = cur[j - 1] + 1; }
				const change = prev[j - 1] + (a.charAt(i - 1) === b.charAt(j - 1) ? 0 : 1);
				if (change < best) { best = change; }
				if (i > 1 && j > 1 && a.charAt(i - 1) === b.charAt(j - 2) && a.charAt(i - 2) === b.charAt(j - 1) && before[j - 2] + 1 < best) {
					best = before[j - 2] + 1;
				}
				cur.push(best);
			}
			before = prev;
			prev = cur;
		}
		return prev[b.length];
	}
	function nearestName(name: string, names: string[]): string {
		let best = "";
		let bestDistance: number = name.length < 5 ? 2 : 3;
		for (const c of names) {
			const d = editDistance(name.toLowerCase(), c.toLowerCase());
			if (d < bestDistance) { best = c; bestDistance = d; }
		}
		return best;
	}
	function typeText(t: Node): string {
		const p = peelTypeRef(t);
		if (p.kind === NodeKind.Identifier) { return p.name; }
		if (p.kind === NodeKind.StringLiteral) { return "\"" + stringValue(p) + "\""; }
		if (p.kind === NodeKind.TypeUnion) {
			let parts: string[] = [];
			for (const m of p.typExprMembers) { parts.push(typeText(m)); }
			return parts.join(" | ");
		}
		if (isAccessorType(p)) { return "Accessor<" + typeText(p.typExprArgs[0]) + ">"; }
		return "a non-attribute type";
	}
	function attributeKinds(t: Node, into: string[], depth: number): void {
		const p = peelTypeRef(t);
		if (p.kind === NodeKind.TypeUnion) {
			for (const m of p.typExprMembers) { attributeKinds(m, into, depth); }
			return;
		}
		if (isAccessorType(p)) { attributeKinds(p.typExprArgs[0], into, depth); return; }
		if (p.kind === NodeKind.StringLiteral) { into.push("lit:" + stringValue(p)); return; }
		if (p.kind === NodeKind.BooleanLiteral) { into.push("boolean"); return; }
		if (p.kind === NodeKind.NumberLiteral) { into.push("number"); return; }
		if (p.kind === NodeKind.Identifier) {
			const n = p.name;
			if (n === "string" || n === "null" || n === "boolean" || n === "number") { into.push(n); return; }
			if (n === "true" || n === "false") { into.push("boolean"); return; }
			if (n === "float32" || n === "float64" || n === "int8" || n === "int16" || n === "int32" || n === "int64"
				|| n === "uint8" || n === "uint16" || n === "uint32" || n === "uint64") { into.push("number"); return; }
			const impl = getTypeImpl(p);
			if (depth < 8 && impl !== null && !((impl as Node).kind === NodeKind.Identifier && (impl as Node).name === n)) {
				attributeKinds(impl as Node, into, depth + 1);
				return;
			}
		}
		into.push("other");
	}
	function takesKind(expected: string[], kind: string): boolean {
		if (kind.startsWith("lit:")) { return expected.includes("string") || expected.includes(kind); }
		return expected.includes(kind);
	}
	function choose(cond: Node, yes: Node, no: Node): Node {
		return { kind: NodeKind.ConditionalExpr, line: cond.line, column: cond.column, ternaryCondition: cond, ternaryConsequent: yes, ternaryAlternate: no };
	}
	function htmlAttribute(tag: string, own: Node | null, a: Node): Node | null {
		const name = a.jsxAttrName;
		if (isEventName(name) || name === "ref" || name === "style") { return a; }
		if (name.startsWith("data-") || name.startsWith("aria-")) { return a; }
		let expectedType: Node | null = own === null ? null : fieldType(own as Node, name);
		if (expectedType === null && refusedAttributeNames().includes(tag + "." + name)) {
			error("<" + tag + "> does not take the attribute '" + name + "'", a);
			return null;
		}
		if (expectedType === null) { expectedType = fieldType(htmlGlobals as Node, name); }
		if (expectedType === null && name.includes("-") && hyphenatedAttributeNames().includes(name)) { return a; }
		if (expectedType === null) {
			let names: string[] = [];
			if (own !== null) { for (const f of (own as Node).typExprFieldNames) { names.push(f); } }
			for (const f of (htmlGlobals as Node).typExprFieldNames) { names.push(f); }
			const near = nearestName(name, names);
			error("<" + tag + "> has no attribute '" + name + "'" + (near === "" ? "." : ": did you mean '" + near + "'?") + " Custom data goes in a data-* attribute", a);
			return null;
		}
		let expected: string[] = [];
		attributeKinds(expectedType as Node, expected, 0);
		const value = a.jsxAttrValue;
		const enumerated = expected.includes("lit:true");
		const at = (v: Node): Node => ({ kind: NodeKind.JSXAttribute, line: a.line, column: a.column, jsxAttrName: name, jsxAttrValue: v });
		if (value.kind === NodeKind.BooleanLiteral) {
			if (!expected.includes("boolean")) {
				error("<" + tag + "> attribute '" + name + "' takes " + typeText(expectedType as Node) + ", so it needs a value", a);
				return null;
			}
			if (enumerated) { return at(strLit(value.boolValue ? "true" : "false", a.line, a.column)); }
			return value.boolValue ? at(strLit("", a.line, a.column)) : null;
		}
		if (value.kind === NodeKind.StringLiteral) {
			if (takesKind(expected, "lit:" + stringValue(value))) { return a; }
			error("<" + tag + "> attribute '" + name + "' takes " + typeText(expectedType as Node) + ", not \"" + stringValue(value) + "\"", a);
			return null;
		}
		const valueType = peelHidden(value).nodeType;
		if (valueType === null) { return a; }
		let given: string[] = [];
		attributeKinds(valueType as Node, given, 0);
		let lowered = "";
		let nullable = false;
		for (const k of given) {
			if (k === "null") { nullable = true; continue; }
			if (!takesKind(expected, k)) {
				error("<" + tag + "> attribute '" + name + "' takes " + typeText(expectedType as Node) + ", not " + typeText(valueType as Node), a);
				return null;
			}
			const lowering = k === "number" || k === "boolean" ? k : "string";
			if (lowered !== "" && lowered !== lowering) {
				error("<" + tag + "> attribute '" + name + "' needs a value of one type, not " + typeText(valueType as Node) + ": convert it to a string first", a);
				return null;
			}
			lowered = lowering;
		}
		if (lowered === "string" || lowered === "") { return a; }
		if (lowered === "number" && value.kind === NodeKind.NumberLiteral && !isFloatLiteral(value)) {
			return at(strLit(intValue(value).toString(), a.line, a.column));
		}
		const accessorRead = isAccessorTyped(value);
		const readOf = (v: Node): Node => accessorRead ? { kind: NodeKind.CallExpr, line: a.line, column: a.column, callee: v, arguments: [] } : v;
		const noValue: Node = { kind: NodeKind.NullLiteral, line: a.line, column: a.column };
		const lower = (v: Node): Node => {
			if (lowered === "number") { return { kind: NodeKind.BinaryExpr, line: a.line, column: a.column, operator: "+", left: strLit("", a.line, a.column), right: v }; }
			if (enumerated) { return choose(v, strLit("true", a.line, a.column), strLit("false", a.line, a.column)); }
			return choose(v, strLit("", a.line, a.column), noValue);
		};
		if (!nullable) { return at(lower(readOf(value))); }
		const payload = accessorRead ? peelTypeRef(valueType as Node).typExprArgs[0] : (valueType as Node);
		const held = ident("__msAttr", a.line, a.column);
		const absent: Node = { kind: NodeKind.BinaryExpr, line: a.line, column: a.column, operator: "===", left: held, right: { kind: NodeKind.NullLiteral, line: a.line, column: a.column } };
		const pick: Node = {
			kind: NodeKind.ArrowFunction, line: a.line, column: a.column,
			arrowParams: ["__msAttr"], arrowParamTypes: [typeText(payload)], arrowFlags: "", arrowReturnType: "string | null",
			arrowBody: choose(absent, noValue, lower(ident("__msAttr", a.line, a.column))),
		};
		return at({ kind: NodeKind.CallExpr, line: a.line, column: a.column, callee: pick, arguments: [readOf(value)] });
	}
	function checkHtmlElement(el: Node, attrs: Node[]): Node[] {
		const tag = el.jsxTag;
		if (tag.includes("-") || neonHostTags.includes(tag) || !loadHtmlTable(el)) { return attrs; }
		const ownType = fieldType(htmlTable as Node, tag);
		if (ownType === null) {
			if (foreignTagNames().includes(tag)) { return attrs; }
			const near = nearestName(tag, (htmlTable as Node).typExprFieldNames);
			error("<" + tag + "> is not an HTML element" + (near === "" ? "." : ": did you mean <" + near + ">?") + " A custom element needs a '-' in its name", el);
			return attrs;
		}
		const own = objectType(ownType);
		let out: Node[] = [];
		for (const a of attrs) {
			const kept = a.kind === NodeKind.JSXAttribute ? htmlAttribute(tag, own === htmlGlobals ? null : own, a) : a;
			if (kept !== null) { out.push(kept as Node); }
		}
		return out;
	}
	function flattenFragments(n: Node): Node {
		let out: Node[] = [];
		for (const c of kidsOf(n)) {
			if (c.kind === NodeKind.JSXFragment) {
				for (const g of kidsOf(flattenFragments(c))) { out.push(g); }
			} else if (c.kind === NodeKind.JSXElement) {
				out.push(flattenFragments(c));
			} else {
				out.push(c);
			}
		}
		if (n.kind === NodeKind.JSXFragment) {
			return { kind: NodeKind.JSXFragment, line: n.line, column: n.column, jsxFragChildren: out };
		}
		const first = n.jsxTag.charAt(0);
		const attrs = expandAttrs(n.jsxAttrs);
		return { kind: NodeKind.JSXElement, line: n.line, column: n.column, jsxTag: n.jsxTag, typeExpr: n.typeExpr, jsxAttrs: first >= "a" && first <= "z" ? checkHtmlElement(n, attrs) : attrs, jsxChildren: out, jsxSelfClosing: n.jsxSelfClosing };
	}
	function isAccessorTyped(n: Node): boolean {
		const t = peelHidden(n).nodeType;
		if (t !== null && t.kind === NodeKind.TypeGeneric) {
			const base = t.typExprBase;
			return base.kind === NodeKind.Identifier && base.name === "Accessor";
		}
		return false;
	}
	function accessorSlot(t: Node): number {
		if (isAccessorType(t)) { return 1; }
		if (t.kind !== NodeKind.TypeUnion) { return 0; }
		let reactive = false;
		let other = false;
		for (const m of t.typExprMembers) {
			if (isAccessorType(m)) {
				reactive = true;
			} else if (!(m.kind === NodeKind.Identifier && m.name === "null")) {
				other = true;
			}
		}
		if (!reactive) { return 0; }
		return other ? -1 : 1;
	}
	function objectType(t: Node | null): Node | null {
		if (t === null) { return null; }
		const direct = peelTypeRef(t as Node);
		if (direct.kind === NodeKind.TypeObject) { return direct; }
		const impl = getTypeImpl(direct);
		if (impl === null) { return null; }
		const expanded = peelTypeRef(impl as Node);
		return expanded.kind === NodeKind.TypeObject ? expanded : null;
	}
	function tagType(c: Node): Node | null {
		const tag = c.typeExpr;
		if (tag !== null && tag.resolvedSym !== null) { return getType(tag); }
		const parts: string[] = c.jsxTag.split(".");
		const sym = bindSym(parts[0]);
		if (sym === null) {
			error("<" + c.jsxTag + "> is not a component in scope", c);
			return null;
		}
		let t: Node | null = getType(sym);
		for (let i = 1; i < parts.length; i = i + 1) {
			const holder = objectType(t);
			t = null;
			if (holder !== null) {
				for (let j = 0; j < holder.typExprFieldNames.length; j = j + 1) {
					if (holder.typExprFieldNames[j] === parts[i]) { t = holder.typExprFieldTypes[j]; }
				}
			}
			if (t === null) {
				error("<" + c.jsxTag + "> names no field '" + parts[i] + "'", c);
				return null;
			}
		}
		return t;
	}
	function isContextTag(c: Node): boolean {
		const t = tagType(c);
		if (t === null) { return false; }
		const generic = peelTypeRef(t as Node);
		if (generic.kind !== NodeKind.TypeGeneric) { return false; }
		const base = generic.typExprBase;
		return base.kind === NodeKind.Identifier && base.name === "Context";
	}
	function startsUpper(name: string): boolean { return name.charAt(0) >= "A" && name.charAt(0) <= "Z"; }
	function isComponentTag(c: Node): boolean { return startsUpper(c.jsxTag) && (hostTagOf(c) === null || hasHeld(c)); }
	// A tag leaves nothing of its import in the code, so the first one of each name goes through a macro that is given it,
	// which counts as the use.
	function wireName(c: Node): Node {
		const name = tagName(wireTag(c), c.line, c.column);
		if (namedTags.includes(c.jsxTag)) { return name; }
		namedTags.push(c.jsxTag);
		return call(boundNamed, [ident(c.jsxTag.split(".")[0], c.line, c.column), name], c);
	}
	function wireTag(c: Node): string {
		const tag = hostTagOf(c);
		return tag === null ? c.jsxTag : stringValue(tag.elements[0]);
	}
	// What a tag written out where it stands declares (render/hostTag.ms), or null for a component: its name, the function that
	// takes the props which need each other, all its props, those, what every element gets, whether that function always builds
	// it, and whether nothing stands inside.
	function hostTagOf(c: Node): Node | null {
		if (c.kind !== NodeKind.JSXElement || !startsUpper(c.jsxTag)) { return null; }
		if (hostTags.has(c.jsxTag)) { return hostTags.get(c.jsxTag) as Node | null; }
		const parts: string[] = c.jsxTag.split(".");
		const tag = c.typeExpr;
		const direct = tag !== null && tag.resolvedSym !== null;
		const sym = direct ? tag : bindSym(parts[0]);
		let t: Node | null = sym === null ? null : getType(sym);
		for (let i = 1; i < parts.length && !direct; i = i + 1) {
			const holder = objectType(t);
			t = holder === null ? null : slotOf(holder as Node, parts[i]);
		}
		const fn = t === null ? null : peelTypeRef(t as Node);
		const marked = fn === null ? null : markedReturn(fn as Node);
		let found: Node | null = null;
		if (marked !== null) {
			const args = marked.typExprArgs;
			const kind = marked.typExprBase.name;
			const parted = tagParts(direct || parts.length === 1 ? sym : null, c);
			found = list([args[0], partOf(parted, "held", c), fn.typExprParams[0], args[1], kind === "BasedElement" ? partOf(parted, "base", c) : nil(c),
				flagLit(kind === "HeldElement", c), flagLit(sameType(args[2], getType(boundNoKids)), c)], c);
		}
		hostTags.set(c.jsxTag, found);
		return found;
	}
	// The marker says it by its own symbol: a type of an app that is called HostElement has another.
	function markedReturn(fn: Node): Node | null {
		if (fn.kind !== NodeKind.TypeFunction || fn.typExprParams.length !== 1) { return null; }
		const made = peelTypeRef(fn.typExprReturn);
		if (made.kind !== NodeKind.TypeGeneric || made.typExprBase.kind !== NodeKind.Identifier || made.typExprArgs.length !== 3 || !made.typExprBase.name.endsWith("Element")) { return null; }
		return sameType(made.typExprArgs[2], getType(boundKids)) || sameType(made.typExprArgs[2], getType(boundNoKids)) ? made : null;
	}
	// The object the tag's function returns, read from its declaration, or the call that gives it where only the program knows.
	function tagParts(sym: Node | null, c: Node): Node {
		let decl = sym === null ? null : getImpl(sym);
		while (decl !== null && isConstDecl(decl as Node) && decl.initializer.kind === NodeKind.Identifier) { decl = getImpl(decl.initializer as Node); }
		if (decl !== null && decl.kind === NodeKind.FunctionDecl) {
			const first = decl.fnBody.statements[0];
			if (first.kind === NodeKind.ReturnStmt && first.argument.kind === NodeKind.ObjectLiteral) { return first.argument as Node; }
		}
		return call(tagPath(c.jsxTag.split("."), c), [record([], [], c)], c);
	}
	function partOf(parts: Node, name: string, c: Node): Node { return parts.kind === NodeKind.ObjectLiteral ? parts.properties[parts.keys.indexOf(name)] : member(parts, name, c); }
	function flagLit(on: boolean, at: Node): Node { return { kind: NodeKind.BooleanLiteral, line: at.line, column: at.column, boolValue: on }; }
	function member(object: Node, property: string, at: Node): Node { return { kind: NodeKind.MemberExpr, line: at.line, column: at.column, object: object, property: property, isOptional: false }; }
	function nil(at: Node): Node { return { kind: NodeKind.NullLiteral, line: at.line, column: at.column }; }
	function list(elements: Node[], at: Node): Node { return { kind: NodeKind.ArrayLiteral, line: at.line, column: at.column, elements: elements }; }
	function record(keys: string[], values: Node[], at: Node): Node { return { kind: NodeKind.ObjectLiteral, line: at.line, column: at.column, properties: values, keys: keys }; }
	function isConstDecl(n: Node): boolean { return n.kind === NodeKind.VariableDecl && n.declKind === DeclKind.Const; }
	function tagPath(parts: string[], c: Node): Node {
		let path: Node = ident(parts[0], c.line, c.column);
		for (let i = 1; i < parts.length; i = i + 1) { path = member(path, parts[i], c); }
		return path;
	}
	function slotOf(props: Node, name: string): Node | null {
		for (let i = 0; i < props.typExprFieldNames.length; i = i + 1) { if (props.typExprFieldNames[i] === name) { return props.typExprFieldTypes[i]; } }
		return null;
	}
	function tagSlot(tag: Node, name: string): Node | null {
		tag.elements[2] = objectType(tag.elements[2]) as Node;
		return slotOf(tag.elements[2], name);
	}
	function alwaysHeld(tag: Node): boolean { return tag.elements[5].boolValue; }
	// Every tag takes a style, and only one with parts of its own may take it itself.
	function holds(tag: Node, name: string): boolean {
		if (name === "style" && !alwaysHeld(tag) && tag.elements[4].kind === NodeKind.NullLiteral) { return false; }
		tag.elements[3] = objectType(tag.elements[3]) as Node;
		return slotOf(tag.elements[3], name) !== null;
	}
	// Whether its held function builds the element: always, or for a held prop that has no function of its own (components/props.ms).
	function hasHeld(c: Node): boolean {
		const tag = hostTagOf(c);
		if (tag === null) { return false; }
		if (alwaysHeld(tag as Node)) { return true; }
		for (const a of c.jsxAttrs) { if (a.kind === NodeKind.JSXAttribute && holds(tag as Node, a.jsxAttrName) && (a.jsxAttrName === "ref" || bindSym("_" + a.jsxAttrName) === null)) { return true; } }
		return false;
	}
	function componentType(c: Node): Node | null {
		const t = tagType(c);
		const fn = t === null ? null : peelTypeRef(t as Node);
		if (fn === null || fn.kind !== NodeKind.TypeFunction) {
			error("<" + c.jsxTag + "> is not a component: its type is not a function", c);
			return null;
		}
		return fn;
	}
	function declaredProps(c: Node): Node | null {
		const fn = componentType(c);
		if (fn === null) { return null; }
		if (fn.typExprParams.length === 0) {
			return { kind: NodeKind.TypeObject, line: c.line, column: c.column, typExprFieldNames: [], typExprFieldTypes: [] };
		}
		const props = objectType(fn.typExprParams[0]);
		if (props === null) {
			error("<" + c.jsxTag + "> takes props of a type the element macro cannot read field by field", c);
		}
		return props;
	}
	function isNumberTyped(n: Node): boolean {
		const t = peelHidden(n).nodeType;
		if (t === null) { return false; }
		let payload: Node = t as Node;
		if (payload.kind === NodeKind.TypeGeneric && payload.typExprArgs.length === 1) {
			const base = payload.typExprBase;
			if (base.kind === NodeKind.Identifier && base.name === "Accessor") { payload = payload.typExprArgs[0]; }
		}
		if (payload.kind !== NodeKind.Identifier) { return false; }
		const name = payload.name;
		return name === "number" || name === "float32" || name === "float64"
			|| name === "int8" || name === "int16" || name === "int32" || name === "int64"
			|| name === "uint8" || name === "uint16" || name === "uint32" || name === "uint64";
	}
	function asText(n: Node): Node {
		if (!isNumberTyped(n)) { return n; }
		return {
			kind: NodeKind.CallExpr, line: n.line, column: n.column,
			callee: { kind: NodeKind.MemberExpr, line: n.line, column: n.column, object: n, property: "toString", isOptional: false },
			arguments: [],
		};
	}
	function hostCall(recv: string, method: string, args: Node[], ln: int32, col: int32): Node {
		return {
			kind: NodeKind.CallExpr, line: ln, column: col,
			callee: { kind: NodeKind.MemberExpr, line: ln, column: col, object: ident(recv, ln, col), property: method, isOptional: false },
			arguments: args,
		};
	}

	function boundCall(callee: Node, args: Node[], ln: int32, col: int32): Node {
		return { kind: NodeKind.CallExpr, line: ln, column: col, callee: callee, arguments: args };
	}
	function call(callee: Node, args: Node[], at: Node): Node { return boundCall(callee, args, at.line, at.column); }
	function readOf(source: Node): Node { return call(source, [], source); }
	function thunk(body: Node): Node {
		return { kind: NodeKind.ArrowFunction, line: body.line, column: body.column, arrowParams: [], arrowParamTypes: [], arrowFlags: "", arrowReturnType: "", arrowBody: body };
	}
	function push(into: Node[], expr: Node): void { into.push({ kind: NodeKind.ExprStmt, line: expr.line, column: expr.column, expr: expr }); }
	function pushConst(into: Node[], name: string, value: Node): void {
		into.push({ kind: NodeKind.VariableDecl, line: value.line, column: value.column, declName: name, declType: "", declKind: DeclKind.Const, initializer: value });
	}
	function tagName(tag: string, ln: int32, col: int32): Node {
		const named = boundTagNames.get(tag);
		return named === null ? strLit(tag, ln, col) : boundCall(named as Node, [], ln, col);
	}
	function eventCallee(name: string): Node {
		if (name === "onPress") { return boundAddPress; }
		if (name === "onLayout") { return boundAddLayout; }
		return name.startsWith("onTouch") ? boundAddTouch : boundAddEvent;
	}
	function eventLead(elVar: string, name: string, ln: int32, col: int32): Node[] {
		const lead = [ident("_host$", ln, col), ident(elVar, ln, col)];
		if (name !== "onPress" && name !== "onLayout") { lead.push(strLit(name, ln, col)); }
		return lead;
	}

	function ident(n: string, ln: int32, col: int32): Node {
		return { kind: NodeKind.Identifier, line: ln, column: col, name: n };
	}

	function strLit(v: string, ln: int32, col: int32): Node {
		return { kind: NodeKind.StringLiteral, line: ln, column: col, value: v };
	}

	let errNodes: Node[] = [];
	let errMsgs: string[] = [];
	let componentHome = "";
	const followed: string[] = [];
	let inComponent = false;
	// Written after the others, in this order, wherever they stand: each writes an attribute another prop writes too, or changes
	// what another one gave (the colour of a placeholder, the selection of a text).
	const writtenLast = ["importantForAccessibility", "accessibilityElementsHidden", "role", "ellipsizeMode", "placeholderTextColor", "defaultValue", "selection"];
	const readsNothing = [
		"accessor", "createAsyncMemo", "createComponent", "createEffect", "createMemo", "createRenderEffect", "createSignal", "createStore",
		"createTemplate", "getOwner", "given", "mountTemplate", "onCleanup", "onSettled",
	];
	let optIdx = 0;
	function presentKind(n: Node): string {
		const t = peelHidden(n).nodeType;
		if (t === null || t.kind !== NodeKind.TypeUnion) { return ""; }
		let hasNull = false;
		let kind = "value";
		for (const m of t.typExprMembers) {
			if (m.kind === NodeKind.Identifier && m.name === "null") { hasNull = true; }
			if (m.kind === NodeKind.TypeGeneric) {
				const base = m.typExprBase;
				if (base.kind === NodeKind.Identifier && base.name === "Accessor") { kind = "accessor"; }
			}
		}
		return hasNull ? kind : "";
	}
	function pushIfPresent(into: Node[], name: string, value: Node, then: Node, otherwise: Node[], ln: int32, col: int32): void {
		into.push({
			kind: NodeKind.VariableDecl, line: ln, column: col,
			declName: name, declType: "", declKind: DeclKind.Const,
			initializer: value,
		});
		into.push({
			kind: NodeKind.IfStmt, line: ln, column: col,
			condition: {
				kind: NodeKind.BinaryExpr, line: ln, column: col, operator: "!==",
				left: { kind: NodeKind.Identifier, line: ln, column: col, name: name },
				right: { kind: NodeKind.NullLiteral, line: ln, column: col },
			},
			consequent: {
				kind: NodeKind.BlockStmt, line: ln, column: col,
				statements: [{ kind: NodeKind.ExprStmt, line: ln, column: col, expr: then }],
			},
			alternate: { kind: NodeKind.BlockStmt, line: ln, column: col, statements: otherwise },
		});
	}
	function pushWhenPresent(into: Node[], callee: Node, lead: Node[], value: Node, otherwise: Node[], ln: int32, col: int32): void {
		const name = "_o$" + optIdx.toString();
		optIdx = optIdx + 1;
		const args: Node[] = [];
		for (const l of lead) { args.push(l); }
		args.push({ kind: NodeKind.Identifier, line: ln, column: col, name: name });
		pushIfPresent(into, name, value, { kind: NodeKind.CallExpr, line: ln, column: col, callee: callee, arguments: args }, otherwise, ln, col);
	}
	function flattenRefs(v: Node, into: Node[]): void {
		if (v.kind === NodeKind.ArrayLiteral) {
			for (const e of v.elements) { flattenRefs(e, into); }
		} else if (v.kind !== NodeKind.NullLiteral) {
			into.push(v);
		}
	}
	function setupRefCall(inner: Node): Node {
		return {
			kind: NodeKind.CallExpr, line: inner.line, column: inner.column,
			callee: boundSetupRef,
			arguments: [{
				kind: NodeKind.ArrowFunction, line: inner.line, column: inner.column,
				arrowParams: [], arrowParamTypes: [], arrowFlags: "", arrowReturnType: "",
				arrowBody: inner,
			}],
		};
	}
	// A ref array is composed at compile time (nested arrays and null entries
	// flatten away); a call is a directive factory, so its setup runs here, in the
	// current owner and untracked, while the function it returns is the apply phase.
	function refSource(v: Node): Node {
		if (v.kind === NodeKind.ArrayLiteral) {
			let fns: Node[] = [];
			flattenRefs(v, fns);
			if (fns.length === 0) {
				errNodes.push(v);
				errMsgs.push("a ref array needs at least one ref: ref={[a, b]}");
				return v;
			}
			return setupRefCall({
				kind: NodeKind.CallExpr, line: v.line, column: v.column,
				callee: boundComposeRefs,
				arguments: [{ kind: NodeKind.ArrayLiteral, line: v.line, column: v.column, elements: fns }],
			});
		}
		if (v.kind === NodeKind.CallExpr) { return setupRefCall(v); }
		return v;
	}
	function refElementClass(tag: string, v: Node): string {
		if (define("js") !== "true" || v.kind === NodeKind.ArrayLiteral || v.kind === NodeKind.CallExpr) { return ""; }
		if (domClasses === null) { domClasses = objectType(resolveType("HTMLElementTagNameMap")); }
		if (domClasses === null) { return ""; }
		const cls = fieldType(domClasses as Node, tag);
		const fnType = peelHidden(v).nodeType;
		if (cls === null || fnType === null) { return ""; }
		let fn: Node = fnType as Node;
		if (fn.kind === NodeKind.TypeUnion) {
			for (const m of fn.typExprMembers) {
				if (m.kind === NodeKind.TypeFunction) { fn = m; }
			}
		}
		if (fn.kind !== NodeKind.TypeFunction || fn.typExprParams.length === 0) { return ""; }
		const param = peelTypeRef(fn.typExprParams[0]);
		if (typeKind(param) === TypeKind.Unknown) { return ""; }
		return typeText(cls as Node);
	}
	function pushRef(into: Node[], tag: string, elVar: string, v: Node, ln: int32, col: int32): void {
		const cls = refElementClass(tag, v);
		if (cls !== "" && define("server") !== "") { return; }
		const target: Node = cls === "" ? ident(elVar, ln, col) : { kind: NodeKind.TypeAssertion, line: ln, column: col, asExpr: ident(elVar, ln, col), asType: cls };
		const source = refSource(v);
		if (v.kind !== NodeKind.ArrayLiteral && presentKind(v) !== "") {
			pushWhenPresent(into, boundApplyRef, [target], source, [], ln, col);
		} else {
			into.push({
				kind: NodeKind.ExprStmt, line: ln, column: col,
				expr: {
					kind: NodeKind.CallExpr, line: ln, column: col,
					callee: boundApplyRef,
					arguments: [target, source],
				},
			});
		}
	}
	function pushAttrWhenPresent(into: Node[], elName: string, attrName: string, value: Node, otherwise: Node[], ln: int32, col: int32): void {
		const name = "_o$" + optIdx.toString();
		optIdx = optIdx + 1;
		const read: Node = {
			kind: NodeKind.CallExpr, line: ln, column: col,
			callee: { kind: NodeKind.TypeAssertion, line: ln, column: col, asExpr: { kind: NodeKind.Identifier, line: ln, column: col, name: name }, asType: "() => string" },
			arguments: [],
		};
		const bind: Node = {
			kind: NodeKind.CallExpr, line: ln, column: col,
			callee: boundBindAttr,
			arguments: [
				ident("_host$", ln, col),
				{ kind: NodeKind.Identifier, line: ln, column: col, name: elName },
				{ kind: NodeKind.StringLiteral, line: ln, column: col, value: attrName },
				{ kind: NodeKind.ArrowFunction, line: ln, column: col, arrowParams: [], arrowParamTypes: [], arrowFlags: "", arrowReturnType: "", arrowBody: read },
			],
		};
		pushIfPresent(into, name, value, bind, otherwise, ln, col);
	}
	const optChangeTextMsg = "a nullable onChangeText handler is not supported yet — pass a handler that is always present";
	function ownStyle(sv: Node): Node {
		if (sv.keys.length < 2 || !sv.keys.includes("...")) { return sv; }
		const nil: Node = { kind: NodeKind.NullLiteral, line: sv.line, column: sv.column };
		return { kind: NodeKind.ObjectLiteral, line: sv.line, column: sv.column, properties: [...sv.properties, nil, nil], keys: [...sv.keys, "cssId", "css"] };
	}
	function pushSetStyle(into: Node[], style: Node, nodeVar: string, ln: int32, col: int32): void {
		push(into, boundCall(boundSetStyle, [ident("_host$", ln, col), ident(nodeVar, ln, col), style], ln, col));
	}
	// A layer a class or a breakpoint can stand in, so only the whole style, applied, says what the host gets.
	function isLayered(layer: Node): boolean {
		return layer.kind !== NodeKind.ObjectLiteral || layer.keys.includes("...") || layer.keys.includes("media") || layer.keys.includes("cssId") || layer.keys.includes("claims");
	}
	function pushStyleLayers(into: Node[], sv: Node, nodeVar: string, ln: int32, col: int32): void {
		if (sv.elements.length === 0) {
			errNodes.push(sv);
			errMsgs.push("a style layer array needs at least one layer: style={[base, override]}");
			return;
		}
		let layered = false;
		let reactive = false;
		const read: Node[] = [];
		for (const layer of sv.elements) {
			if (isLayered(layer)) { layered = true; }
			if (layer.kind !== NodeKind.ObjectLiteral) {
				if (isLiveValue(layer)) { reactive = true; }
				read.push(isAccessorTyped(layer) ? readOf(layer) : layer);
				continue;
			}
			const fields: Node[] = [];
			for (const fv of layer.properties) {
				if (isLiveValue(fv)) { reactive = true; }
				fields.push(isAccessorTyped(fv) ? readOf(fv) : fv);
			}
			read.push(ownStyle(record(layer.keys, fields, layer)));
		}
		const lead = [ident("_host$", ln, col), ident(nodeVar, ln, col)];
		if (reactive || layered) {
			const merged = read.length === 1 && isLayered(read[0]) && !reactive ? read[0] : boundCall(boundLayerStyles, [list(read, sv)], ln, col);
			push(into, reactive ? boundCall(boundBindStyleAll, [...lead, thunk(merged)], ln, col) : boundCall(boundApplyStaticStyle, [...lead, merged], ln, col));
			return;
		}
		const mergedKeys: string[] = [];
		const mergedValues: Node[] = [];
		for (const layer of sv.elements) {
			for (let i = 0; i < layer.keys.length; i = i + 1) {
				const fv = layer.properties[i];
				if (fv.kind === NodeKind.NullLiteral) { continue; }
				const at = mergedKeys.indexOf(layer.keys[i]);
				if (at >= 0) { mergedValues[at] = fv; } else { mergedKeys.push(layer.keys[i]); mergedValues.push(fv); }
			}
		}
		pushSetStyle(into, { kind: NodeKind.ObjectLiteral, line: ln, column: col, properties: mergedValues, keys: mergedKeys }, nodeVar, ln, col);
	}
	function isLiveValue(v: Node): boolean {
		return isAccessorTyped(v) || (isReactiveExpr(v.kind === NodeKind.SpreadExpr ? childAt(v, 0) : v) && !isFixed(v, false));
	}
	function isConstName(n: Node): boolean {
		const sym = n.resolvedSym;
		if (sym === null || sym.symbolKind !== SymbolKind.Variable) { return false; }
		const decl = getImpl(n);
		if (decl === null) { return false; }
		return decl.kind === NodeKind.VariableDecl ? decl.declKind === DeclKind.Const : decl.kind === NodeKind.DestructuringDecl && decl.destrIsConst;
	}
	function isPlainType(t: Node | null): boolean {
		if (t === null) { return false; }
		const kinds: string[] = [];
		attributeKinds(t as Node, kinds, 0);
		return !kinds.includes("other");
	}
	function isFixed(v: Node, butForSignals: boolean): boolean {
		const n = peelHidden(v);
		const k = n.kind;
		if (k === NodeKind.StringLiteral || k === NodeKind.NumberLiteral || k === NodeKind.BooleanLiteral || k === NodeKind.NullLiteral) { return true; }
		const signal = isAccessorTyped(n) ? n : k === NodeKind.CallExpr ? accessorRead(n) : null;
		if (signal !== null) { return butForSignals && peelHidden(signal).kind === NodeKind.Identifier && isConstName(peelHidden(signal)); }
		if (k === NodeKind.Identifier) { return isConstName(n) && isPlainType(n.nodeType); }
		if (k !== NodeKind.BinaryExpr && k !== NodeKind.UnaryExpr && k !== NodeKind.ConditionalExpr && k !== NodeKind.TypeAssertion
			&& k !== NodeKind.ArrayLiteral && k !== NodeKind.ObjectLiteral) { return false; }
		for (let i = 0; i < childCount(n); i = i + 1) { if (!isFixed(childAt(n, i), butForSignals)) { return false; } }
		return true;
	}
	function liveFieldOverlaps(sv: Node): boolean {
		for (let i = 0; i < sv.keys.length; i = i + 1) {
			if (!isLiveValue(sv.properties[i])) { continue; }
			for (let j = 0; j < sv.keys.length; j = j + 1) {
				if (j !== i && stylesOverlap(sv.keys[i], sv.keys[j])) { return true; }
			}
		}
		return false;
	}
	function styleFields(): Node {
		if (styleShape === null) { styleShape = objectType(getType(bindSym("_Style") as Node)); }
		return styleShape as Node;
	}
	function namesStyleFields(sv: Node): boolean {
		for (const key of sv.keys) { if (!styleFields().typExprFieldNames.includes(key)) { return false; } }
		return true;
	}
	// A field that holds an object, such as a grid template, is no value a host is given on its own.
	function hasMovingObjectField(sv: Node): boolean {
		for (const v of sv.properties) { if (!isFixed(v, false) && !isPlainType(v.nodeType)) { return true; } }
		return false;
	}
	// One live field, held to its own type where the style is a tag's. The type is written out to its members, since a name
	// written as text is lost when the expansion goes through another macro.
	function styleField(name: string, given: Node, typed: boolean): Node {
		const value = isAccessorTyped(given) ? readOf(given) : given;
		if (!typed) { return thunk(value); }
		const members: string[] = [];
		attributeKinds(slotOf(styleFields(), name) as Node, members, 0);
		let fieldType = "";
		for (const m of members) { fieldType = fieldType + (fieldType === "" ? "" : " | ") + (m.startsWith("lit:") ? "\"" + m.slice(4) + "\"" : m); }
		return thunk({ kind: NodeKind.BlockStmt, line: value.line, column: value.column, statements: [
			{ kind: NodeKind.VariableDecl, line: value.line, column: value.column, declKind: DeclKind.Const, declName: "_f$", declType: fieldType, initializer: value },
			{ kind: NodeKind.ReturnStmt, line: value.line, column: value.column, argument: ident("_f$", value.line, value.column) },
		] });
	}
	function pushStyleObject(into: Node[], sv: Node, nodeVar: string, tempName: string, ln: int32, col: int32, typed: boolean): void {
		let live = false;
		let together = false;
		for (const v of sv.properties) {
			if (isLiveValue(v)) { live = true; }
			if (!isFixed(v, true)) { together = true; }
		}
		const layered = isLayered(sv);
		if (!layered && (!live || (typed && !namesStyleFields(sv)))) {
			pushSetStyle(into, sv, nodeVar, ln, col);
			return;
		}
		if (layered || liveFieldOverlaps(sv) || hasMovingObjectField(sv)) {
			pushStyleLayers(into, list([sv], sv), nodeVar, ln, col);
			return;
		}
		for (let i = 0; i < sv.keys.length; i = i + 1) {
			if (sv.keys.indexOf(sv.keys[i]) !== i) { error("a style sets '" + sv.keys[i] + "' twice", sv.properties[i]); }
		}
		const staticKeys: string[] = [];
		const staticProps: Node[] = [];
		const names: string[] = [];
		const values: Node[] = [];
		for (let i = 0; i < sv.keys.length; i = i + 1) {
			const v = sv.properties[i];
			if (isLiveValue(v) || !isFixed(v, true)) {
				names.push(sv.keys[i]);
				values.push(v);
			} else {
				staticKeys.push(sv.keys[i]);
				staticProps.push(v);
			}
		}
		const fixed: Node = staticKeys.length === 0 ? boundCall(boundEmptyStyle, [], ln, col)
			: boundCall(boundStyleOf, [{ kind: NodeKind.ObjectLiteral, line: ln, column: col, properties: staticProps, keys: staticKeys }], ln, col);
		pushConst(into, tempName, fixed);
		pushSetStyle(into, ident(tempName, ln, col), nodeVar, ln, col);
		const lead = [ident("_host$", ln, col), ident(nodeVar, ln, col), ident(tempName, ln, col)];
		if (together && names.length > 1) {
			const listed: Node[] = [];
			const reads: Node[] = [];
			for (let i = 0; i < names.length; i = i + 1) {
				listed.push(strLit(names[i], ln, col));
				reads.push(styleField(names[i], values[i], typed));
			}
			push(into, boundCall(boundBindStyleFields, [...lead, { kind: NodeKind.ArrayLiteral, line: ln, column: col, elements: listed }, { kind: NodeKind.ArrayLiteral, line: ln, column: col, elements: reads }], ln, col));
			return;
		}
		for (let i = 0; i < names.length; i = i + 1) {
			push(into, boundCall(boundBindStyleProp, [...lead, strLit(names[i], ln, col), styleField(names[i], values[i], typed)], ln, col));
		}
	}
	function isNodeType(t: Node): boolean {
		return t.kind === NodeKind.TypeFunction && sameType(t, nodeTypeOfNeon);
	}
	function nodeSlot(t: Node): boolean {
		const direct = peelTypeRef(t);
		if (isNodeType(direct)) { return true; }
		if (direct.kind !== NodeKind.TypeUnion) { return false; }
		let hasNode = false;
		for (const member of direct.typExprMembers) {
			if (isNodeType(peelTypeRef(member))) { hasNode = true; }
			else if (!(member.kind === NodeKind.Identifier && member.name === "null")) { return false; }
		}
		return hasNode;
	}
	function componentWithProps(value: Node, fn: Node): Node {
		if (fn.typExprParams.length !== 0) { return value; }
		return {
			kind: NodeKind.ArrowFunction, line: value.line, column: value.column,
			arrowParams: ["__slotProps"], arrowParamTypes: ["{}"], arrowFlags: "", arrowReturnType: "",
			arrowBody: {
				kind: NodeKind.CallExpr, line: value.line, column: value.column,
				callee: value, arguments: [],
			},
		};
	}
	function pathName(n: Node): string {
		const p = peelHidden(n);
		if (p.kind === NodeKind.Identifier) { return p.name; }
		if (p.kind === NodeKind.MemberExpr) {
			const head = pathName(p.object);
			return head === "" ? "" : head + "." + p.property;
		}
		return "";
	}
	function lowerNodeSlot(value: Node): Node {
		const source = peelHidden(value);
		if (isJsx(source)) {
			return {
				kind: NodeKind.MacroInvocation, line: value.line, column: value.column,
				macroName: "element", macroArgs: [source],
			};
		}
		const metadata = source.nodeType;
		if (metadata === null) { return value; }
		const fn = peelTypeRef(metadata as Node);
		if (fn.kind !== NodeKind.TypeFunction || isNodeType(fn)) { return value; }
		if (markedReturn(fn) !== null && pathName(source) !== "") {
			return { kind: NodeKind.MacroInvocation, line: value.line, column: value.column, macroName: "element",
				macroArgs: [{ kind: NodeKind.JSXElement, line: value.line, column: value.column, jsxTag: pathName(source), jsxAttrs: [], jsxChildren: [], jsxSelfClosing: true }] };
		}
		if (!isNodeType(peelTypeRef(fn.typExprReturn))) { return value; }
		for (let i = 1; i < fn.typExprParams.length; i = i + 1) {
			if (!unionHasNull(peelTypeRef(fn.typExprParams[i]))) {
				error("a node slot component requires another parameter: pass an element with props instead", value);
				return value;
			}
		}
		if (fn.typExprParams.length > 0) {
			const props = objectType(fn.typExprParams[0]);
			if (props === null) {
				error("a node slot component needs object props the macro can inspect: pass an element with props instead", value);
				return value;
			}
			for (let i = 0; i < props.typExprFieldNames.length; i = i + 1) {
				if (!unionHasNull(peelTypeRef(props.typExprFieldTypes[i]))) {
					error("a node slot component requires prop '" + props.typExprFieldNames[i] + "': pass an element with props instead", value);
					return value;
				}
			}
		}
		return {
			kind: NodeKind.CallExpr, line: value.line, column: value.column,
			callee: boundCreateComponent,
			arguments: [
				componentWithProps(value, fn),
				{ kind: NodeKind.ObjectLiteral, line: value.line, column: value.column, keys: [], properties: [] },
			],
		};
	}
	function isNodeArrayTyped(n: Node): boolean {
		const t = peelHidden(n).nodeType;
		if (t === null) { return false; }
		if (t.kind === NodeKind.TypeArray) { return isNodeType(t.typExprElement); }
		if (t.kind !== NodeKind.TypeGeneric || t.typExprArgs.length !== 1) { return false; }
		const arg = t.typExprArgs[0];
		if (arg.kind === NodeKind.TypeArray) { return isNodeType(arg.typExprElement); }
		return false;
	}
	function isNodeTyped(n: Node): boolean {
		const t = peelHidden(n).nodeType;
		return t !== null && isNodeType(t as Node);
	}
	function isNullableNodeTyped(n: Node): boolean {
		const t = peelHidden(n).nodeType;
		if (t === null || t.kind !== NodeKind.TypeUnion) { return false; }
		let hasNull = false;
		let hasNode = false;
		for (const m of t.typExprMembers) {
			if (m.kind === NodeKind.Identifier && m.name === "null") { hasNull = true; }
			else if (isNodeType(m)) { hasNode = true; }
			else { return false; }
		}
		return hasNull && hasNode;
	}
	function isNodeValued(n: Node): boolean {
		return isNodeTyped(n) || isNodeArrayTyped(n) || isNullableNodeTyped(n);
	}
	function declaredCount(names: string[]): int32 {
		let k = 0;
		for (const p of names) {
			if (!p.startsWith("__msPad")) { k = k + 1; }
		}
		return k;
	}
	function rowArity(n: Node): int32 {
		if (n.kind === NodeKind.ArrowFunction) { return declaredCount(n.arrowParams); }
		if (n.kind === NodeKind.FunctionExpr) { return declaredCount(n.funcExprParams); }
		const t = peelHidden(n).nodeType;
		if (t !== null && t.kind === NodeKind.TypeFunction) { return t.typExprParams.length; }
		return 0;
	}
	function readsName(n: Node, name: string): boolean {
		if (n.kind === NodeKind.Identifier && n.name === name) { return true; }
		const c = childCount(n);
		for (let i = 0; i < c; i = i + 1) {
			if (readsName(childAt(n, i), name)) { return true; }
		}
		return false;
	}
	function rowUsesIndex(row: Node): boolean {
		const r = peelHidden(row);
		if (r.kind !== NodeKind.ArrowFunction) { return true; }
		let declared: string[] = [];
		for (const p of r.arrowParams) {
			if (!p.startsWith("__msPad")) { declared.push(p); }
		}
		if (declared.length < 2) { return false; }
		return readsName(r.arrowBody, declared[1]);
	}
	function isFunctionValued(n: Node): boolean {
		if (n.kind === NodeKind.ArrowFunction || n.kind === NodeKind.FunctionExpr) { return true; }
		const t = peelHidden(n).nodeType;
		return t !== null && t.kind === NodeKind.TypeFunction;
	}
	function isRawChild(n: Node): boolean {
		return isFunctionValued(n);
	}
	function isReactiveSelection(n: Node): boolean {
		const p = peelHidden(n);
		if (p.kind === NodeKind.ConditionalExpr) { return isReactiveExpr(p.ternaryCondition); }
		if (p.kind === NodeKind.BinaryExpr && (p.operator === "&&" || p.operator === "||" || p.operator === "??")) {
			return isReactiveExpr(p.left);
		}
		return false;
	}
	function isNullableAccessor(n: Node): boolean {
		const t = peelHidden(n).nodeType;
		return t !== null && t.kind === NodeKind.TypeUnion && accessorSlot(t as Node) === 1;
	}
	function conditionOf(n: Node): Node {
		const p = peelHidden(n);
		if (p.kind === NodeKind.BinaryExpr && (p.operator === "&&" || p.operator === "||")) {
			return { kind: NodeKind.BinaryExpr, line: p.line, column: p.column, operator: p.operator, left: conditionOf(p.left), right: conditionOf(p.right) };
		}
		if (p.kind === NodeKind.UnaryExpr && p.unaryOp === "!") {
			return { kind: NodeKind.UnaryExpr, line: p.line, column: p.column, unaryOp: "!", operand: conditionOf(p.operand) };
		}
		if (!isNullableAccessor(p)) { return n; }
		return {
			kind: NodeKind.BinaryExpr, line: p.line, column: p.column, operator: "&&",
			left: { kind: NodeKind.BinaryExpr, line: p.line, column: p.column, operator: "!==", left: p, right: { kind: NodeKind.NullLiteral, line: p.line, column: p.column } },
			right: { kind: NodeKind.CallExpr, line: p.line, column: p.column, callee: p, arguments: [] },
		};
	}
	function showOf(when: Node, child: Node, fallback: Node | null, ln: int32, col: int32): Node {
		let attrs: Node[] = [{ kind: NodeKind.JSXAttribute, line: ln, column: col, jsxAttrName: "when", jsxAttrValue: conditionOf(when) }];
		if (fallback !== null) {
			attrs.push({ kind: NodeKind.JSXAttribute, line: ln, column: col, jsxAttrName: "fallback", jsxAttrValue: fallback as Node });
		}
		return { kind: NodeKind.JSXElement, line: ln, column: col, jsxTag: "Show", typeExpr: flowTag("Show"), jsxAttrs: attrs, jsxChildren: [child], jsxSelfClosing: false };
	}
	function forOf(each: Node, row: Node, ln: int32, col: int32): Node {
		return {
			kind: NodeKind.JSXElement, line: ln, column: col, jsxTag: "For", typeExpr: flowTag("For"),
			jsxAttrs: [{ kind: NodeKind.JSXAttribute, line: ln, column: col, jsxAttrName: "each", jsxAttrValue: each }],
			jsxChildren: [{ kind: NodeKind.JSXExpressionContainer, line: ln, column: col, jsxExpr: row }],
			jsxSelfClosing: false,
		};
	}
	function isJsx(n: Node): boolean {
		return n.kind === NodeKind.JSXElement || n.kind === NodeKind.JSXFragment;
	}
	function typedBase(n: Node): string {
		const t = peelHidden(n).nodeType;
		if (t === null) { return ""; }
		const g = peelTypeRef(t as Node);
		if (g.kind !== NodeKind.TypeGeneric) { return ""; }
		const base = g.typExprBase;
		return base.kind === NodeKind.Identifier ? base.name : "";
	}
	function isFunctionNode(n: Node): boolean {
		return n.kind === NodeKind.ArrowFunction || n.kind === NodeKind.FunctionExpr || n.kind === NodeKind.FunctionDecl;
	}
	function isJsxNode(n: Node): boolean {
		const k = n.kind;
		return k === NodeKind.JSXElement || k === NodeKind.JSXFragment || k === NodeKind.JSXText
			|| k === NodeKind.JSXExpressionContainer || k === NodeKind.JSXAttribute || k === NodeKind.JSXSpreadAttribute;
	}
	function accessorRead(call: Node): Node | null {
		const f = peelHidden(call.callee);
		if (typedBase(f) === "Accessor") { return f; }
		if (f.kind === NodeKind.MemberExpr && f.property === "valueOf" && typedBase(f.object) === "Accessor") { return f.object; }
		if (f.kind === NodeKind.Identifier && f.name === "valueOf" && call.arguments.length > 0 && typedBase(call.arguments[0]) === "Accessor") { return call.arguments[0]; }
		return null;
	}
	function isStoreRead(call: Node): boolean {
		const f = peelHidden(call.callee);
		return f.kind === NodeKind.Identifier && f.name.startsWith("proxy") && f.resolvedSym !== null && f.resolvedSym.modulePath.indexOf("/std/core/proxy/") >= 0;
	}
	function bodyMayRead(n: Node): boolean {
		for (let i = 0; i < childCount(n); i = i + 1) { if (mayRead(childAt(n, i))) { return true; } }
		return false;
	}
	function mayRead(n: Node): boolean {
		if (n === null || isFunctionNode(n) || isJsxNode(n) || n.kind === NodeKind.MacroInvocation) { return false; }
		if (n.kind !== NodeKind.CallExpr) { return bodyMayRead(n); }
		if (accessorRead(n) !== null || isStoreRead(n)) { return true; }
		const f = peelHidden(n.callee);
		const name = f.kind === NodeKind.Identifier ? f.name : "";
		const home = f.resolvedSym === null ? "" : f.resolvedSym.modulePath;
		if (name === "untrack" && home === boundAccessor.resolvedSym.modulePath) { return false; }
		return calleeMayRead(n, f, name, home) || bodyMayRead(n);
	}
	function calleeMayRead(call: Node, f: Node, name: string, home: string): boolean {
		if (isFunctionNode(f)) { return bodyMayRead(f); }
		if (isNodeTyped(f)) { return false; }
		if (home.indexOf("/std/") >= 0) {
			for (const a of call.arguments) { if (isFunctionNode(peelHidden(a)) && bodyMayRead(peelHidden(a))) { return true; } }
			return false;
		}
		if (readsNothing.includes(name) && (home.startsWith(neonSource + "core/") || home.startsWith(neonSource + "render/"))) { return false; }
		const sym = f.resolvedSym;
		if (sym === null || (sym.symbolKind !== SymbolKind.Function && sym.symbolKind !== SymbolKind.Variable)) { return !inComponent; }
		const key = home + "#" + name;
		if (followed.includes(key)) { return false; }
		followed.push(key);
		const impl = getImpl(f);
		if (impl === null) { return !inComponent; }
		const decl = impl as Node;
		const body = decl.kind === NodeKind.VariableDecl && decl.declKind === DeclKind.Const && childCount(decl) > 0 ? childAt(decl, 0) : decl;
		if (!isFunctionNode(body)) { return !inComponent; }
		const outer = inComponent;
		if (name.charAt(0) >= "A" && name.charAt(0) <= "Z") { inComponent = true; }
		const reads = bodyMayRead(body);
		inComponent = outer;
		return reads;
	}
	function liveNodes(n: Node, ln: int32, col: int32): Node | null {
		if (!isNodeValued(n) || !isReactiveExpr(n) || isReactiveSelection(n)) { return null; }
		while (followed.length > 0) { followed.pop(); }
		if (!mayRead(n)) { return null; }
		return {
			kind: NodeKind.JSXElement, line: ln, column: col, jsxTag: isNodeArrayTyped(n) ? "LiveNodes" : "LiveNode", typeExpr: flowTag(isNodeArrayTyped(n) ? "LiveNodes" : "LiveNode"),
			jsxAttrs: [{ kind: NodeKind.JSXAttribute, line: ln, column: col, jsxAttrName: "of", jsxAttrValue: n }],
			jsxChildren: [], jsxSelfClosing: true,
		};
	}
	function isStoreMap(call: Node): boolean {
		const f = peelHidden(call.callee);
		return f.kind === NodeKind.Identifier && f.name === "proxyMap" && isNodeArrayTyped(call) && isFunctionValued(peelHidden(call.arguments[call.arguments.length - 1]));
	}
	const mapIndexRowMsg = "a .map row that takes an index is written <For each={xs}>{(x, i) => …}</For>, where the index is an Accessor<number> that follows the row";
	function storeRows(call: Node): Node {
		const row = peelHidden(call.arguments[call.arguments.length - 1]);
		if (rowArity(row) > 1) { errNodes.push(row); errMsgs.push(mapIndexRowMsg); }
		const args: Node[] = [];
		for (let i = 0; i < call.arguments.length - 1; i = i + 1) { args.push(call.arguments[i]); }
		args.push({ kind: NodeKind.ArrowFunction, line: call.line, column: call.column, arrowParams: ["item"], arrowParamTypes: [""], arrowBody: ident("item", call.line, call.column), arrowFlags: "", arrowReturnType: "" });
		return forOf({ kind: NodeKind.CallExpr, line: call.line, column: call.column, callee: call.callee, arguments: args }, row, call.line, call.column);
	}
	const reactiveNodeMsg = "a NeonNode child picked by a reactive condition would mount once and never switch — use <Show> or a JSX branch: {cond() ? <A/> : <B/>}";
	function lowerFlowTree(elNode: Node): Node {
		let kids: Node[] = [];
		for (const c of kidsOf(elNode)) {
			let lowered: Node | null = null;
			if (isJsx(c)) {
				lowered = lowerFlowTree(c);
			} else if (c.kind === NodeKind.JSXExpressionContainer) {
				const ex = peelHidden(c.jsxExpr);
				if (ex.kind === NodeKind.BinaryExpr && ex.operator === "&&") {
					const rhs = peelHidden(ex.right);
					if (isJsx(rhs)) { lowered = showOf(ex.left, lowerFlowTree(rhs), null, c.line, c.column); }
				} else if (ex.kind === NodeKind.BinaryExpr && ex.operator === "??") {
					const rhs = peelHidden(ex.right);
					if (isJsx(rhs)) {
						if (isReactiveExpr(ex.left)) { errNodes.push(ex.left); errMsgs.push(reactiveNodeMsg); }
						const present: Node = { kind: NodeKind.BinaryExpr, line: c.line, column: c.column, operator: "!==", left: ex.left, right: { kind: NodeKind.NullLiteral, line: c.line, column: c.column } };
						const held: Node = { kind: NodeKind.JSXExpressionContainer, line: c.line, column: c.column, jsxExpr: ex.left };
						lowered = showOf(present, held, lowerFlowTree(rhs), c.line, c.column);
					}
				} else if (ex.kind === NodeKind.ConditionalExpr) {
					const yes = peelHidden(ex.ternaryConsequent);
					const no = peelHidden(ex.ternaryAlternate);
					if (isJsx(yes) && isJsx(no)) {
						lowered = showOf(ex.ternaryCondition, lowerFlowTree(yes), lowerFlowTree(no), c.line, c.column);
					} else if (isJsx(yes) && no.kind === NodeKind.NullLiteral) {
						lowered = showOf(ex.ternaryCondition, lowerFlowTree(yes), null, c.line, c.column);
					} else if (yes.kind === NodeKind.NullLiteral && isJsx(no)) {
						const not: Node = { kind: NodeKind.UnaryExpr, line: c.line, column: c.column, unaryOp: "!", operand: ex.ternaryCondition };
						lowered = showOf(not, lowerFlowTree(no), null, c.line, c.column);
					}
				} else if (ex.kind === NodeKind.CallExpr && isStoreMap(ex)) {
					lowered = storeRows(ex);
				} else if (ex.kind === NodeKind.CallExpr && ex.arguments.length === 1) {
					const callee = peelHidden(ex.callee);
					const row = peelHidden(ex.arguments[0]);
					if (callee.kind === NodeKind.MemberExpr && callee.property === "map" && isFunctionValued(row)) {
						if (rowArity(row) > 1) { errNodes.push(row); errMsgs.push(mapIndexRowMsg); }
						lowered = forOf(peelHidden(callee.object), row, c.line, c.column);
					}
				}
			}
			if (lowered === null && c.kind === NodeKind.JSXExpressionContainer) { lowered = liveNodes(c.jsxExpr, c.line, c.column); }
			if (lowered !== null) { const picked = lowered as Node; kids.push(picked); } else { kids.push(c); }
		}
		if (elNode.kind === NodeKind.JSXFragment) {
			return { kind: NodeKind.JSXFragment, line: elNode.line, column: elNode.column, jsxFragChildren: kids };
		}
		return { kind: NodeKind.JSXElement, line: elNode.line, column: elNode.column, jsxTag: elNode.jsxTag, typeExpr: elNode.typeExpr, jsxAttrs: elNode.jsxAttrs, jsxChildren: kids, jsxSelfClosing: elNode.jsxSelfClosing };
	}
	node = flattenFragments(lowerFlowTree(node));

	const keyedMsg = "<For keyed> takes true, false or a key function, written in place: the row's parameters differ in each case, so a computed value cannot choose between them";
	function forByKeyed(c: Node): Node {
		if (!isFlow(c, "For")) { return c; }
		let at = -1;
		for (let i = 0; i < c.jsxAttrs.length; i = i + 1) {
			const a = c.jsxAttrs[i];
			if (a.kind === NodeKind.JSXAttribute && a.jsxAttrName === "keyed") { at = i; }
		}
		if (at < 0) { return c; }
		const keyed = c.jsxAttrs[at];
		const value = peelHidden(keyed.jsxAttrValue);
		let tag = "For";
		let keep = false;
		if (value.kind === NodeKind.BooleanLiteral) {
			if (!value.boolValue) { tag = "ForUnkeyed"; }
		} else if (isFunctionValued(value)) {
			tag = "ForKeyedBy";
			keep = true;
		} else {
			error(keyedMsg, keyed);
		}
		let attrs: Node[] = [];
		for (let i = 0; i < c.jsxAttrs.length; i = i + 1) {
			if (i !== at || keep) { attrs.push(c.jsxAttrs[i]); }
		}
		return { kind: NodeKind.JSXElement, line: c.line, column: c.column, jsxTag: tag, typeExpr: flowTag(tag), jsxAttrs: attrs, jsxChildren: c.jsxChildren, jsxSelfClosing: c.jsxSelfClosing };
	}
	let showIdx = 0;
	function flowItem(made: Node, base: string): Node {
		if (base === "Show") { return made; }
		return { kind: NodeKind.CallExpr, line: made.line, column: made.column, callee: made.arguments[0], arguments: [made.arguments[1]] };
	}
	const matchWhenMsg = "<Match> takes no 'when': Solid's <Match when> is <Case when> here, so write <Match fallback={…}><Case when={…}>…</Case></Match>";
	const matchChildMsg = "<Match> holds only <Case> branches: write the branch as <Case when={…}>…</Case>";
	const strayCaseMsg = "<Case> is only a direct child of <Match>: write <Match><Case when={…}>…</Case></Match>, or <Show when={…}> for a single condition";
	function matchCall(c: Node): Node {
		const ln = c.line;
		const col = c.column;
		let bad = false;
		let attrs: Node[] = [];
		for (const a of c.jsxAttrs) {
			if (a.kind === NodeKind.JSXAttribute && a.jsxAttrName === "when") {
				error(matchWhenMsg, a);
				bad = true;
			} else {
				attrs.push(a);
			}
		}
		let arms: Node[] = [];
		for (const k of c.jsxChildren) {
			if (k.kind === NodeKind.JSXText && cleanJsxText(k.jsxText) === "") { continue; }
			if (k.kind === NodeKind.JSXElement && isFlow(k, "Case")) {
				arms.push(whenFlow(k, "Case"));
			} else {
				error(matchChildMsg, k);
				bad = true;
			}
		}
		if (bad) { return { kind: NodeKind.NullLiteral, line: ln, column: col }; }
		attrs.push({ kind: NodeKind.JSXAttribute, line: ln, column: col, jsxAttrName: "cases", jsxAttrValue: { kind: NodeKind.ArrayLiteral, line: ln, column: col, elements: arms } });
		return componentOf({ kind: NodeKind.JSXElement, line: ln, column: col, jsxTag: "Match", typeExpr: flowTag("Match"), jsxAttrs: attrs, jsxChildren: [], jsxSelfClosing: true });
	}
	function whenFlow(c: Node, base: string): Node {
		const showKeyedMsg = "<" + base + " keyed> takes true or false, written in place: a function child receives an Accessor of the value, or the value itself when keyed, so a computed value cannot choose between them";
		const showArityMsg = "a <" + base + "> function child takes one parameter, the narrowed value";
		let whenAt = -1;
		let keyedAt = -1;
		for (let i = 0; i < c.jsxAttrs.length; i = i + 1) {
			const a = c.jsxAttrs[i];
			if (a.kind !== NodeKind.JSXAttribute) { continue; }
			if (a.jsxAttrName === "when") { whenAt = i; }
			if (a.jsxAttrName === "keyed") { keyedAt = i; }
		}
		if (whenAt < 0) {
			error("<" + base + "> requires the 'when' prop", c);
			return flowItem(componentOf(c), base);
		}
		let keyed = false;
		if (keyedAt >= 0) {
			const k = peelHidden(c.jsxAttrs[keyedAt].jsxAttrValue);
			if (k.kind === NodeKind.BooleanLiteral) { keyed = k.boolValue; } else { error(showKeyedMsg, c.jsxAttrs[keyedAt]); }
		}
		let significant: Node[] = [];
		for (const k of c.jsxChildren) {
			if (!(k.kind === NodeKind.JSXText && cleanJsxText(k.jsxText) === "")) { significant.push(k); }
		}
		let withValue = false;
		if (significant.length === 1 && significant[0].kind === NodeKind.JSXExpressionContainer) {
			const only = significant[0].jsxExpr;
			if (isFunctionValued(only) && !isNodeTyped(only)) {
				const arity = rowArity(only);
				if (arity > 1) { error(showArityMsg, only); }
				withValue = arity === 1;
			}
		}
		const ln = c.line;
		const col = c.column;
		const given = c.jsxAttrs[whenAt].jsxAttrValue;
		const source: Node = isAccessorTyped(given)
			? { kind: NodeKind.CallExpr, line: ln, column: col, callee: given, arguments: [] }
			: given;
		const name = "_s$" + showIdx.toString();
		showIdx = showIdx + 1;
		const read: Node = { kind: NodeKind.CallExpr, line: ln, column: col, callee: ident(name, ln, col), arguments: [] };
		function truthy(of: Node): Node {
			return {
				kind: NodeKind.ConditionalExpr, line: ln, column: col, ternaryCondition: of,
				ternaryConsequent: { kind: NodeKind.BooleanLiteral, line: ln, column: col, boolValue: true },
				ternaryAlternate: { kind: NodeKind.BooleanLiteral, line: ln, column: col, boolValue: false },
			};
		}
		function attr(attrName: string, value: Node): Node {
			return { kind: NodeKind.JSXAttribute, line: ln, column: col, jsxAttrName: attrName, jsxAttrValue: value };
		}
		function unwrapped(of: Node): Node {
			return { kind: NodeKind.TypeAssertion, line: ln, column: col, asExpr: of, asType: "!" };
		}
		const plain = !keyed && !withValue;
		let tag = base;
		let attrs: Node[] = [];
		for (let i = 0; i < c.jsxAttrs.length; i = i + 1) {
			if (i === whenAt) { attrs.push(attr("when", truthy(plain ? source : read))); }
			else if (i !== keyedAt) { attrs.push(c.jsxAttrs[i]); }
		}
		if (keyed && !withValue) { tag = base + "Keyed"; }
		if (!keyed && withValue) { tag = base + "With"; attrs.push(attr("value", unwrapped(read))); }
		if (keyed && withValue) { tag = base + "KeyedWith"; attrs.push(attr("value", unwrapped(read))); }
		const inner = flowItem(componentOf({ kind: NodeKind.JSXElement, line: ln, column: col, jsxTag: tag, typeExpr: flowTag(tag), jsxAttrs: attrs, jsxChildren: c.jsxChildren, jsxSelfClosing: c.jsxSelfClosing }), base);
		if (plain) { return inner; }
		return {
			kind: NodeKind.CallExpr, line: ln, column: col, callee: base === "Show" ? boundShowWhen : boundCaseWhen,
			arguments: [
				{ kind: NodeKind.ArrowFunction, line: ln, column: col, arrowParams: [], arrowParamTypes: [], arrowBody: source, arrowFlags: "", arrowReturnType: "" },
				{ kind: NodeKind.ArrowFunction, line: ln, column: col, arrowParams: [name], arrowParamTypes: [""], arrowBody: inner, arrowFlags: "", arrowReturnType: "" },
			],
		};
	}
	function contextProvider(given: Node): Node {
		let valued = false;
		for (const a of given.jsxAttrs) {
			if (a.kind === NodeKind.JSXAttribute && a.jsxAttrName === "value") { valued = true; }
		}
		if (!valued) {
			error("<" + given.jsxTag + "> needs a value prop: a context provider without one has nothing to provide", given);
		}
		return { kind: NodeKind.JSXElement, line: given.line, column: given.column, jsxTag: given.jsxTag + ".provider", jsxAttrs: given.jsxAttrs, jsxChildren: given.jsxChildren, jsxSelfClosing: given.jsxSelfClosing };
	}
	function componentFn(c: Node): Node | null {
		if (c.jsxTag.indexOf(".") >= 0) { return null; }
		const tag = c.typeExpr;
		const sym = tag !== null && tag.resolvedSym !== null ? tag : bindSym(c.jsxTag);
		if (sym === null) { return null; }
		const impl = getImpl(sym);
		if (impl === null) { return null; }
		const decl = impl as Node;
		componentHome = sym.resolvedSym.modulePath;
		if (decl.kind === NodeKind.FunctionDecl) { return decl; }
		if (decl.kind !== NodeKind.VariableDecl || childCount(decl) === 0) { return null; }
		const init = childAt(decl, 0);
		return init.kind === NodeKind.ArrowFunction || init.kind === NodeKind.FunctionExpr ? init : null;
	}
	function isComputeArg(call: Node, at: int32): boolean {
		const f = peelHidden(call.callee);
		if (f.kind !== NodeKind.Identifier || f.resolvedSym === null || !f.resolvedSym.modulePath.startsWith(neonSource)) { return false; }
		const name = f.name.startsWith("_") ? f.name.slice(1) : f.name;
		if (name === "createMemo" || name === "createAsyncMemo" || name === "createEffect" || name === "createRenderEffect") { return at === 0; }
		return name === "bindText" || name === "bindAttr" || name === "bindStyleAll" || name === "bindStyleProp";
	}
	function givesOwnedWrite(call: Node): boolean {
		if (call.arguments.length < 2) { return false; }
		const options = peelHidden(call.arguments[1]);
		if (options.kind === NodeKind.NullLiteral) { return false; }
		if (options.kind !== NodeKind.ObjectLiteral) { return true; }
		for (let i = 0; i < options.keys.length; i = i + 1) {
			if (options.keys[i] !== "ownedWrite") { continue; }
			const v = peelHidden(options.properties[i]);
			return !(v.kind === NodeKind.BooleanLiteral && !v.boolValue);
		}
		return false;
	}
	function plainSetter(f: Node): boolean {
		if (f.kind !== NodeKind.Identifier) { return false; }
		const impl = getImpl(f);
		if (impl === null || impl.kind !== NodeKind.DestructuringDecl) { return false; }
		const pattern = impl.destrPattern;
		const init = peelHidden(impl.destrInit);
		if (pattern.kind !== NodeKind.ArrayPattern || childCount(pattern) !== 2 || init.kind !== NodeKind.CallExpr) { return false; }
		const setter = childAt(pattern, 1);
		return setter.kind === NodeKind.Identifier && setter.name === f.name && pathName(init.callee) === "createSignal" && !givesOwnedWrite(init);
	}
	function liveReadIn(n: Node): Node | null {
		if (isFunctionNode(n) || isJsxNode(n) || n.kind === NodeKind.MacroInvocation) { return null; }
		if (n.kind === NodeKind.CallExpr) {
			const read = accessorRead(n);
			if (read !== null) { return read; }
			if (isStoreRead(n)) { return n; }
		}
		for (let i = 0; i < childCount(n); i = i + 1) {
			const found = liveReadIn(childAt(n, i));
			if (found !== null) { return found; }
		}
		return null;
	}
	function refuseFrozenProp(c: Node, name: string, slot: Node, given: Node): void {
		const read = typedBase(given) === "Accessor" && !isFunctionSlot(slot) ? given : liveReadIn(given);
		if (read === null) { return; }
		const value = pathName(read as Node);
		error("[STRICT_READ_UNTRACKED] Reactive value " + (value === "" ? "" : "\"" + value + "\" ") + "given to the prop '" + name + "' of <" + c.jsxTag + "> will not update: the prop is not declared Accessor<…>. Declare it Accessor<…>, or read the value once inside untrack(() => ...).", read as Node);
	}
	function isFunctionSlot(t: Node): boolean {
		const d = peelTypeRef(t);
		if (d.kind !== NodeKind.TypeUnion) { return d.kind === NodeKind.TypeFunction; }
		for (const m of d.typExprMembers) { if (peelTypeRef(m).kind === NodeKind.TypeFunction) { return true; } }
		return false;
	}
	function refuseReactiveMisuse(c: Node): void {
		const fn = componentFn(c);
		if (fn === null) { return; }
		// .inbox/compiler/2026-10-15-macro-diagnostic-on-a-getimpl-node-names-the-expanding-file.md
		const home = componentHome === expansionFile() ? "" : " (<" + c.jsxTag + "> is declared in " + componentHome + ")";
		let awaited = false;
		function scan(n: Node, mode: int32): void {
			if (n.kind === NodeKind.ClassDecl || n.kind === NodeKind.MethodDecl || n.kind === NodeKind.MacroInvocation || isJsxNode(n)) { return; }
			const inner = isFunctionNode(n) ? 2 : mode;
			if (n.kind === NodeKind.CallExpr) {
				const f = peelHidden(n.callee);
				if (mode === 0) {
					const read = accessorRead(n);
					if (read !== null) {
						const name = pathName(read as Node);
						error("[STRICT_READ_UNTRACKED] Reactive value " + (name === "" ? "" : "\"" + name + "\" ") + "read directly in <" + c.jsxTag + "> will not update. Move it into a tracking scope (JSX, a memo, or an effect's compute function), or read it once inside untrack(() => ...)." + home, read as Node);
					}
				}
				if (mode === 1 && !awaited && typedBase(f) === "Setter" && plainSetter(f)) {
					error("[REACTIVE_WRITE_IN_OWNED_SCOPE] Writing to reactive state with \"" + pathName(f) + "\" inside a computation of <" + c.jsxTag + "> is not allowed. Move the write into an event handler or an effect's second function, or set the `ownedWrite` option on the signal if this is intentional." + home, f);
				}
				scan(n.callee, mode);
				for (let i = 0; i < n.arguments.length; i = i + 1) {
					const arg = n.arguments[i];
					if (isComputeArg(n, i) && isFunctionNode(arg)) {
						const was = awaited;
						awaited = false;
						for (let j = 0; j < childCount(arg); j = j + 1) { scan(childAt(arg, j), 1); }
						awaited = was;
					} else {
						scan(arg, mode);
					}
				}
				return;
			}
			for (let i = 0; i < childCount(n); i = i + 1) { scan(childAt(n, i), inner); }
			if (n.kind === NodeKind.AwaitExpr) { awaited = true; }
		}
		for (let i = 0; i < childCount(fn as Node); i = i + 1) { scan(childAt(fn as Node, i), 0); }
	}
	function componentCall(given: Node): Node {
		if (hostTagOf(given) !== null) { return heldCall(given); }
		if (isFlow(given, "Match")) { return matchCall(given); }
		if (isFlow(given, "Case")) {
			error(strayCaseMsg, given);
			return { kind: NodeKind.NullLiteral, line: given.line, column: given.column };
		}
		const c = isContextTag(given) ? contextProvider(given) : given;
		if (isFlow(c, "Show")) { return whenFlow(c, "Show"); }
		refuseReactiveMisuse(c);
		return componentOf(forByKeyed(c));
	}
	function significantKids(el: Node): Node[] {
		const out: Node[] = [];
		for (const k of el.jsxChildren) { if (!(k.kind === NodeKind.JSXText && cleanJsxText(k.jsxText) === "")) { out.push(k); } }
		return out;
	}

	// A value that gives the same whenever it is read; any other is read when the tag is made, as a call's argument is.
	function stays(n: Node): boolean {
		const v = peelHidden(n);
		const k = v.kind;
		if (k === NodeKind.NullLiteral || isLiteral(v) || isFunctionNode(v)) { return true; }
		if (k === NodeKind.Identifier) { return v.name.startsWith("_v$") || isConstName(v) || (v.resolvedSym !== null && v.resolvedSym.symbolKind === SymbolKind.Function); }
		if (k === NodeKind.JSXElement || k === NodeKind.JSXFragment) { return tagStays(v); }
		if (k === NodeKind.MacroInvocation) { return v.macroArgs.length === 1 && stays(v.macroArgs[0]); }
		if (k === NodeKind.CallExpr && (v.callee === boundCreateComponent || v.callee === boundAccessor || v.callee === boundShowWhen || v.callee === boundCaseWhen)) {
			for (const a of v.arguments) { if (!stays(a)) { return false; } }
			return true;
		}
		if (k !== NodeKind.ObjectLiteral && k !== NodeKind.ArrayLiteral && k !== NodeKind.TypeAssertion) { return false; }
		for (let i = 0; i < childCount(v); i = i + 1) { if (!stays(childAt(v, i))) { return false; } }
		return true;
	}
	// A lowercase tag reads its attributes when it is mounted, whenever it is made.
	function tagStays(el: Node): boolean {
		if (el.kind === NodeKind.JSXElement && startsUpper(el.jsxTag)) {
			for (const a of el.jsxAttrs) { if (a.kind !== NodeKind.JSXAttribute || !stays(a.jsxAttrValue)) { return false; } }
		}
		for (const k of kidsOf(el)) {
			if (k.kind === NodeKind.JSXElement && !tagStays(k)) { return false; }
			if (k.kind === NodeKind.JSXExpressionContainer && isNodeValued(k.jsxExpr) && !stays(k.jsxExpr)) { return false; }
		}
		return true;
	}
	// A function among the values of a condition has no type of its own there, so the condition goes through a function that says it.
	function picksFunction(n: Node): boolean {
		const v = peelHidden(n);
		if (v.kind === NodeKind.CallExpr || isFunctionNode(v)) { return false; }
		for (let i = 0; i < childCount(v); i = i + 1) { if (isFunctionNode(peelHidden(childAt(v, i))) || picksFunction(childAt(v, i))) { return true; } }
		return false;
	}
	function made(v: Node): Node {
		if (!early || stays(v)) { return v; }
		madeValues.push(v);
		return ident("_v$" + (madeValues.length - 1).toString(), v.line, v.column);
	}
	function awaits(n: Node): boolean {
		if (n.kind === NodeKind.AwaitExpr) { return true; }
		if (isFunctionNode(n)) { return false; }
		for (let i = 0; i < childCount(n); i = i + 1) { if (awaits(childAt(n, i))) { return true; } }
		return false;
	}
	// Each value is an argument of its own. One that is awaited after another cannot stand in the arrow of the first, so then all
	// are read into one object.
	function withMade(node: Node): Node {
		let out = node;
		let values = madeValues;
		const names: string[] = [];
		let together = false;
		for (let i = 0; i < madeValues.length; i = i + 1) {
			names.push("v" + i.toString());
			if (i > 0 && awaits(madeValues[i])) { together = true; }
		}
		if (together) { values = names.map((name: string): Node => member(ident("_v$", node.line, node.column), name, node)); }
		for (let i = values.length - 1; i >= 0; i = i - 1) { out = call(boundGiven, [values[i], arrow(["_v$" + i.toString()], out, values[i])], values[i]); }
		return together ? call(boundGiven, [record(names, madeValues, node), arrow(["_v$"], out, node)], node) : out;
	}
	function arrow(params: string[], body: Node, at: Node): Node {
		const types: string[] = [];
		for (const p of params) { types.push(""); }
		return { kind: NodeKind.ArrowFunction, line: at.line, column: at.column, arrowParams: params, arrowParamTypes: types, arrowFlags: "", arrowReturnType: "", arrowBody: body };
	}
	function sourceOf(into: Node[], v: Node): Node {
		const source = made(v);
		if (peelHidden(source).kind !== NodeKind.CallExpr) { return source; }
		const name = "_o$" + optIdx.toString();
		optIdx = optIdx + 1;
		pushConst(into, name, source);
		return ident(name, v.line, v.column);
	}

	function isLiteral(v: Node): boolean {
		const k = v.kind;
		return k === NodeKind.StringLiteral || k === NodeKind.NumberLiteral || k === NodeKind.BooleanLiteral;
	}
	// Each prop a tag declares has its function in components/props.ms, so one that is declared and not written cannot build.
	// A name two tags give another type, such as a Switch's value beside a TextInput's, has the tag's own before the shared one.
	function propFunction(name: string, wire: string, at: Node): Node {
		const own = bindSym("_" + wire + "_" + name);
		const found = own === null ? bindSym("_" + name) : own;
		if (found === null) { error("prop '" + name + "' has no function in components/props.ms", at); }
		return found === null ? at : found as Node;
	}
	function propCall(name: string, wire: string, value: Node): Node {
		return call(propFunction(name === "class" ? "className" : name, wire, value), [value], value);
	}
	function propLead(elVar: string, a: Node): Node[] {
		const wire = a.jsxAttrName === "tabIndex" ? "focusable" : a.jsxAttrName === "android_ripple" ? "androidRipple" : a.jsxAttrName;
		return [ident("_host$", a.line, a.column), ident(elVar, a.line, a.column), strLit(wire, a.line, a.column)];
	}
	function attrNamed(attrs: Node[], name: string): Node | null {
		for (const a of attrs) { if (a.kind === NodeKind.JSXAttribute && a.jsxAttrName === name) { return a; } }
		return null;
	}
	function yieldsToTabIndex(a: Node, attrs: Node[]): boolean { return a.jsxAttrName === "focusable" && attrNamed(attrs, "tabIndex") !== null; }
	function pushTagProp(into: Node[], elVar: string, wire: string, a: Node, otherwise: Node[]): void {
		const v = a.jsxAttrValue;
		const name = a.jsxAttrName;
		const lead = propLead(elVar, a);
		if (presentKind(v) === "accessor") {
			const present = "_o$" + optIdx.toString();
			optIdx = optIdx + 1;
			const sure: Node = { kind: NodeKind.TypeAssertion, line: a.line, column: a.column, asExpr: ident(present, v.line, v.column), asType: "!" };
			pushIfPresent(into, present, made(v), call(boundBindAttr, [...lead, thunk(propCall(name, wire, readOf(sure)))], a), otherwise, a.line, a.column);
		} else if (isAccessorTyped(v)) {
			const source = sourceOf(into, v);
			push(into, call(boundBindAttr, [...lead, thunk(propCall(name, wire, readOf(source)))], a));
		} else if (isLiteral(v) || !isReactiveExpr(v) || isFixed(v, false)) {
			const said = propCall(name, wire, v);
			push(into, call(unionHasNull(getType(said.callee).typExprReturn) ? boundWriteAttr : boundSetAttr, [...lead, said], a));
		} else {
			push(into, call(boundBindAttr, [...lead, thunk(propCall(name, wire, v))], a));
		}
	}
	// The props a tag declares, each checked by name; a live handler would stay the first one, so it is refused.
	function tagAttrs(c: Node, held: boolean): Node[] {
		const tag = hostTagOf(c) as Node;
		const taken = hasHeld(c);
		const out: Node[] = [];
		const inside = significantKids(c).length > 0;
		if (!held && attrNamed(c.jsxAttrs, "children") !== null && inside) { error("<" + c.jsxTag + "> is given children twice: as a prop and between its tags", c); }
		if (!held && tag.elements[6].boolValue && (inside || attrNamed(c.jsxAttrs, "children") !== null)) { error("<" + c.jsxTag + "> takes no children", c); }
		for (const a of c.jsxAttrs) {
			if (a.kind !== NodeKind.JSXAttribute || a.jsxAttrName === "children" || (taken && holds(tag, a.jsxAttrName)) !== held) { continue; }
			const slot = tagSlot(tag, a.jsxAttrName);
			if (slot === null) {
				error("<" + c.jsxTag + "> has no prop '" + a.jsxAttrName + "'", a);
				continue;
			}
			if (accessorSlot(slot as Node) === 0 && a.jsxAttrName !== "ref") { refuseFrozenProp(c, a.jsxAttrName, slot as Node, a.jsxAttrValue); }
			out.push(a);
		}
		return out;
	}
	// `own` turns a handler that takes something else than the event into one that takes it.
	function pushEvent(into: Node[], elVar: string, a: Node, own: Node | null): void {
		const name = a.jsxAttrName;
		const given = a.jsxAttrValue;
		if (given.kind === NodeKind.NullLiteral) { return; }
		const lead = eventLead(elVar, name, a.line, a.column);
		const present = presentKind(given) !== "";
		if (own === null && name === "onChangeText") {
			if (present) {
				errNodes.push(given);
				errMsgs.push(optChangeTextMsg);
				return;
			}
			push(into, call(eventCallee(name), [...lead, arrow(["__msCte"], call(made(given), [member(ident("__msCte", a.line, a.column), "value", a)], a), a)], given));
			return;
		}
		const typed = !picksFunction(given) ? given : own === null ? call(boundHandlerOf, [given], given) : call(boundTakenBy, [own as Node, given], given);
		const handler = made(present || typed === given ? typed : { kind: NodeKind.TypeAssertion, line: given.line, column: given.column, asExpr: typed, asType: "!" });
		if (!present) {
			push(into, call(eventCallee(name), [...lead, own === null ? handler : call(own as Node, [handler], given)], given));
			return;
		}
		const held = "_o$" + optIdx.toString();
		optIdx = optIdx + 1;
		const sure = ident(held, a.line, a.column);
		pushIfPresent(into, held, handler, call(eventCallee(name), [...lead, own === null ? sure : call(own as Node, [sure], given)], given), [], a.line, a.column);
	}
	function pushStyle(into: Node[], elVar: string, a: Node, typed: boolean): void {
		const sv = a.jsxAttrValue;
		const temp = "_s$" + styleIdx.toString();
		styleIdx = styleIdx + 1;
		const lead = [ident("_host$", sv.line, sv.column), ident(elVar, sv.line, sv.column)];
		if (sv.kind === NodeKind.ObjectLiteral) {
			pushStyleObject(into, sv, elVar, temp, sv.line, sv.column, typed);
		} else if (sv.kind === NodeKind.ArrayLiteral) {
			pushStyleLayers(into, sv, elVar, sv.line, sv.column);
		} else if (!isReactiveExpr(sv) && presentKind(sv) !== "") {
			pushWhenPresent(into, presentKind(sv) === "accessor" ? boundBindStyleAll : boundApplyStaticStyle, lead, made(sv), [], sv.line, sv.column);
		} else if (isAccessorTyped(sv)) {
			const source = sourceOf(into, sv);
			push(into, call(boundBindStyleAll, [...lead, thunk(readOf(source))], sv));
		} else if (isReactiveExpr(sv)) {
			push(into, call(boundBindStyleAll, [...lead, thunk(sv)], sv));
		} else {
			// Bind the style expr to a temp before the call: BUGS.md §2 call-result
			// arg at an address-taken position (same reason as the _e child temps).
			pushConst(into, temp, sv);
			push(into, call(boundApplyStaticStyle, [...lead, ident(temp, sv.line, sv.column)], sv));
		}
	}
	// Everything an element is given but its children; gives back its ref, read in its turn, for when the element stands. A
	// template's skeleton already holds the string literals of an HTML tag.
	function pushAttrs(into: Node[], el: Node, elVar: string, place: string): Node | null {
		const isTag = hostTagOf(el) !== null;
		const attrs = isTag ? tagAttrs(el, false) : el.jsxAttrs;
		const last: Node[] = [];
		let style: Node | null = null;
		let take: Node | null = null;
		for (const a of attrs) {
			if (a.kind !== NodeKind.JSXAttribute) { continue; }
			const v = a.jsxAttrValue;
			if (a.jsxAttrName === "ref") {
				if (isTag) { take = refOf(into, a, place === "held"); }
			} else if (a.jsxAttrName === "style" && isTag) {
				style = a;
			} else if (a.jsxAttrName === "style" && v.kind !== NodeKind.StringLiteral) {
				pushStyle(into, elVar, a, false);
			} else if (isEventName(a.jsxAttrName)) {
				pushEvent(into, elVar, a, isTag ? bindSym("_" + a.jsxAttrName) : null);
			} else if (isTag) {
				if (yieldsToTabIndex(a, attrs)) { continue; }
				if (writtenLast.includes(a.jsxAttrName)) { last.push(a); continue; }
				const instead: Node[] = [];
				const focusable = a.jsxAttrName === "tabIndex" ? attrNamed(attrs, "focusable") : null;
				if (focusable !== null) { pushTagProp(instead, elVar, wireTag(el), focusable as Node, []); }
				pushTagProp(into, elVar, wireTag(el), a, instead);
			} else {
				pushHtmlAttr(into, elVar, a, place === "template");
			}
		}
		for (const name of writtenLast) {
			for (const a of last) { if (a.jsxAttrName === name) { pushTagProp(into, elVar, wireTag(el), a, []); } }
		}
		if (style !== null) { pushStyle(into, elVar, style as Node, true); }
		return take;
	}
	function refOf(into: Node[], a: Node, elsewhere: boolean): Node {
		const source = refSource(a.jsxAttrValue);
		const typed = a.jsxAttrValue.kind === NodeKind.ArrayLiteral || picksFunction(source) ? call(boundViewRefOf, [source], a) : source;
		const taken = made(typed);
		if (elsewhere || early || stays(typed)) { return taken; }
		const name = "_o$" + optIdx.toString();
		optIdx = optIdx + 1;
		pushConst(into, name, typed);
		return ident(name, a.line, a.column);
	}
	function pushHtmlAttr(into: Node[], elVar: string, a: Node, inTemplate: boolean): void {
		const v = a.jsxAttrValue;
		const lead = [ident("_host$", a.line, a.column), ident(elVar, a.line, a.column), strLit(a.jsxAttrName, a.line, a.column)];
		if (v.kind === NodeKind.StringLiteral) {
			if (!inTemplate) { push(into, call(boundSetAttr, [...lead, v], a)); }
		} else if (presentKind(v) === "accessor") {
			const otherwise: Node[] = [];
			if (inTemplate) { push(otherwise, call(boundRemoveAttr, lead, a)); }
			pushAttrWhenPresent(into, elVar, a.jsxAttrName, v, otherwise, a.line, a.column);
		} else if (!isReactiveExpr(v) && !isAccessorTyped(v)) {
			push(into, call(boundWriteAttr, [...lead, v], a));
		} else {
			push(into, call(boundBindAttr, [...lead, thunk(v)], a));
		}
	}
	function pushHtmlRef(into: Node[], el: Node, elVar: string): void {
		const a = attrNamed(el.jsxAttrs, "ref");
		if (a !== null) { pushRef(into, el.jsxTag, elVar, a.jsxAttrValue, el.line, el.column); }
	}
	function pushTagRef(into: Node[], el: Node, elVar: string, take: Node | null): void {
		if (take === null) { return; }
		push(into, call(propFunction(isFunctionNode(take as Node) ? "ref" : "refOrNone", "", take as Node), [ident("_host$", el.line, el.column), ident(elVar, el.line, el.column), take as Node], take as Node));
	}

	// A Text of one string, fixed or live, gives it to the host as it is; any other content is a node of its own, which a
	// host that draws a Text as one paragraph takes whole.
	function isText(el: Node): boolean { return hostTagOf(el) !== null && wireTag(el) === "text"; }
	function isLiveSpot(e: Node): boolean { return !isNodeValued(e) && (isReactiveExpr(e) || isAccessorTyped(e)); }
	function isWord(k: Node): boolean {
		if (k.kind === NodeKind.JSXText) { return true; }
		if (k.kind !== NodeKind.JSXExpressionContainer || isNodeValued(k.jsxExpr) || isFunctionValued(k.jsxExpr)) { return false; }
		if (isLiveSpot(k.jsxExpr) || isNumberTyped(k.jsxExpr)) { return true; }
		const t = peelHidden(k.jsxExpr).nodeType;
		return t !== null && t.kind === NodeKind.Identifier && t.name === "string";
	}
	function onlyWord(el: Node): Node | null {
		const kids = significantKids(el);
		return kids.length === 1 && isWord(kids[0]) ? kids[0] : null;
	}
	function wordOf(k: Node): Node { return k.kind === NodeKind.JSXText ? strLit(cleanJsxText(k.jsxText), k.line, k.column) : asText(k.jsxExpr); }
	function pushText(into: Node[], el: Node, elVar: string): void {
		const lead = [ident("_host$", el.line, el.column), ident(elVar, el.line, el.column)];
		const word = onlyWord(el);
		if (word === null) {
			const kids = childrenOf(el, true);
			push(into, call(boundMountText, [...lead, kids === null ? nil(el) : kids as Node], kids === null ? el : kids as Node));
		} else if (word.kind === NodeKind.JSXExpressionContainer && isLiveSpot(word.jsxExpr)) {
			push(into, call(boundBindContent, [...lead, thunk(wordOf(word))], word));
		} else {
			push(into, call(boundSetText, [...lead, wordOf(word as Node)], word as Node));
		}
	}
	// The children as one node, or null: a node value as it is, a single tag or component, or the list as a fragment.
	function childrenOf(c: Node, isSlot: boolean): Node | null {
		const given = attrNamed(c.jsxAttrs, "children");
		const kids = significantKids(c);
		if (kids.length === 0) { return given === null || given.jsxAttrValue.kind === NodeKind.NullLiteral || hostTagOf(c) === null ? null : made(lowerNodeSlot(given.jsxAttrValue)); }
		if (kids.length === 1 && kids[0].kind === NodeKind.JSXExpressionContainer && isRawChild(kids[0].jsxExpr)) {
			const only = kids[0].jsxExpr;
			if (isNodeTyped(only) && isReactiveSelection(only)) { errNodes.push(only); errMsgs.push(reactiveNodeMsg); }
			return made(isSlot ? lowerNodeSlot(only) : only);
		}
		const one = kids.length === 1 && kids[0].kind === NodeKind.JSXElement;
		const whole: Node = {
			kind: NodeKind.MacroInvocation, line: one ? kids[0].line : c.line, column: one ? kids[0].column : c.column, macroName: "element",
			macroArgs: [one ? kids[0] : { kind: NodeKind.JSXFragment, line: c.line, column: c.column, jsxFragChildren: c.jsxChildren }],
		};
		return one ? made(whole) : whole;
	}
	function propValue(slot: Node, name: string, given: Node, at: Node): Node {
		if (accessorSlot(slot) === 0 || isAccessorTyped(given) || presentKind(given) === "accessor") { return nodeSlot(slot) ? lowerNodeSlot(given) : given; }
		return call(boundAccessor, [{ kind: NodeKind.ArrowFunction, line: at.line, column: at.column, arrowParams: [], arrowParamTypes: [], arrowBody: given, arrowFlags: "", arrowReturnType: "" }], at);
	}
	// A style or a ref for a function that takes it as one value.
	function whole(a: Node): Node {
		const given = a.jsxAttrValue;
		if (a.jsxAttrName === "ref") { return refSource(given); }
		if (a.jsxAttrName !== "style") { return given; }
		// WORKAROUND.md N8.
		if (given.kind === NodeKind.ArrayLiteral) { return { kind: NodeKind.CallExpr, line: a.line, column: a.column, callee: boundLayerStyles, arguments: [given] }; }
		return given.kind === NodeKind.ObjectLiteral ? ownStyle(given) : given;
	}
	function wireArrow(statements: Node[], at: Node): Node {
		return { kind: NodeKind.ArrowFunction, line: at.line, column: at.column, arrowParams: ["_host$", "_r$"], arrowParamTypes: ["", ""], arrowFlags: "", arrowReturnType: "void", arrowBody: { kind: NodeKind.BlockStmt, line: at.line, column: at.column, statements: statements } };
	}
	// A tag with props that need each other: its own function builds the element and calls the rest in.
	function heldCall(c: Node): Node {
		const tag = hostTagOf(c) as Node;
		const keys: string[] = [];
		const values: Node[] = [];
		for (const a of tagAttrs(c, true)) {
			keys.push(a.jsxAttrName);
			const isRefList = a.jsxAttrName === "ref" && a.jsxAttrValue.kind === NodeKind.ArrayLiteral;
			values.push(isRefList ? whole(a) : propValue(tagSlot(tag, a.jsxAttrName) as Node, a.jsxAttrName, whole(a), a));
		}
		const wired: Node[] = [];
		const taken: Node[] = [];
		pushTagRef(taken, c, "_r$", pushAttrs(wired, c, "_r$", "held"));
		const was = early;
		early = false;
		const kids = childrenOf(c, true);
		early = was;
		return call(tag.elements[1], [
			wireName(c), record(keys, values, c), wireArrow(wired, c), kids === null ? nil(c) : kids as Node, taken.length === 0 ? nil(c) : wireArrow(taken, c),
		], c);
	}
	function componentOf(c: Node): Node {
		let keys: string[] = [];
		let values: Node[] = [];
		const declared = declaredProps(c);
		for (const a of c.jsxAttrs) {
			if (a.kind === NodeKind.JSXAttribute) {
				if (declared === null) { continue; }
				let slot: Node | null = null;
				for (let i = 0; i < declared.typExprFieldNames.length; i = i + 1) {
					if (declared.typExprFieldNames[i] === a.jsxAttrName) { slot = declared.typExprFieldTypes[i]; }
				}
				if (slot === null) {
					error("<" + c.jsxTag + "> has no prop '" + a.jsxAttrName + "'", a as Node);
					continue;
				}
				const reactive = accessorSlot(slot as Node);
				if (reactive < 0) {
					error("prop '" + a.jsxAttrName + "' of <" + c.jsxTag + "> mixes Accessor with another type: declare it Accessor<…> | null or a plain type", a as Node);
					continue;
				}
				keys.push(a.jsxAttrName);
				const given = whole(a);
				if (reactive === 0 && a.jsxAttrName !== "ref" && !isFlow(c, "Match") && !nodeSlot(slot as Node)) { refuseFrozenProp(c, a.jsxAttrName, slot as Node, given); }
				values.push(propValue(slot as Node, a.jsxAttrName, given, a));
			}
		}
		const tag = c.jsxTag;
		const kids = childrenOf(c, declared !== null && slotOf(declared, "children") !== null && nodeSlot(slotOf(declared, "children") as Node));
		if (kids !== null) {
			keys.push("children");
			values.push(kids as Node);
		}
		const flow = flowName(c);
		if (flow === "For" || flow === "ForKeyedBy") {
			let written = false;
			let rowAt = -1;
			for (let i = 0; i < keys.length; i = i + 1) {
				if (keys[i] === "usesIndex") { written = true; }
				if (keys[i] === "children") { rowAt = i; }
			}
			if (!written && rowAt >= 0) {
				keys.push("usesIndex");
				values.push({ kind: NodeKind.BooleanLiteral, line: c.line, column: c.column, boolValue: rowUsesIndex(values[rowAt]) });
			}
		}
		// A dotted tag (Palettes.tone) resolves through member access, not a flat
		// name: fold the parts so the checker sees Palettes.tone and types the call
		// through the field's declared component type.
		let tagRef: Node = { kind: NodeKind.Identifier, line: c.line, column: c.column, name: tag };
		for (const ours of ownTags) { if (ours.resolvedSym.name === flow) { tagRef = ours; } }
		if (tag.indexOf(".") >= 0) { tagRef = tagPath(tag.split("."), c); }
		const fn = componentType(c);
		if (fn !== null) { tagRef = componentWithProps(tagRef, fn); }
		return {
			kind: NodeKind.CallExpr, line: c.line, column: c.column,
			callee: boundCreateComponent,
			arguments: [
				tagRef,
				{ kind: NodeKind.ObjectLiteral, line: c.line, column: c.column, properties: values, keys: keys },
			],
		};
	}
	if (node.kind === NodeKind.JSXElement && isComponentTag(node)) {
		early = hostTagOf(node) !== null;
		const made = componentCall(node);
		if (errNodes.length > 0) { error(errMsgs[0], errNodes[0]); }
		return withMade(made);
	}

	// ---- D4 template mode ----
	// A subtree of nothing but lowercase elements, text, attrs, events and style
	// has a STATIC skeleton: build it once, duplicate it per mount, and walk to
	// the dynamic spots along a path computed here at compile time. Component
	// tags and regions change structure at runtime, so a subtree containing one
	// keeps the D3 flat emission below, unchanged.
	function isPureSubtree(el: Node): boolean {
		for (const c of el.jsxChildren) {
			if (c.kind === NodeKind.JSXExpressionContainer && isNodeValued(c.jsxExpr)) { return false; }
			if (c.kind === NodeKind.JSXElement) {
				if (startsUpper(c.jsxTag)) { return false; }
				if (!isPureSubtree(c)) { return false; }
			}
		}
		return true;
	}

	// Does this element need a runtime handle in the instance (as opposed to
	// living entirely inside the template)? Only handles get walk steps.
	function needsHandle(el: Node): boolean {
		for (const a of el.jsxAttrs) {
			if (a.kind === NodeKind.JSXAttribute) {
				if (isEventName(a.jsxAttrName) || a.jsxAttrName === "ref") { return true; }
				if (a.jsxAttrValue.kind !== NodeKind.StringLiteral) { return true; }
			}
		}
		for (const c of el.jsxChildren) {
			if (c.kind === NodeKind.JSXExpressionContainer) { return true; }
			if (c.kind === NodeKind.JSXElement && needsHandle(c)) { return true; }
		}
		return false;
	}

	// A -d:server build writes markup in document order (src/render/ssr.ms), and a
	// template fills its holes after the skeleton is built, so the server keeps the
	// flat emission below.
	if (define("server") === "" && node.kind === NodeKind.JSXElement && !startsUpper(node.jsxTag) && isPureSubtree(node)) {
		let bStmts: Node[] = [];
		let wStmts: Node[] = [];
		let bIdx = 0;
		let pIdx = 1;

		// Skeleton: elements, static attrs, and a placeholder for every dynamic
		// slot. A dynamic attr keeps its SOURCE position with an empty value —
		// the per-instance effect upserts it, so markup order matches tree
		// emission (probe/tmplShape.ms "attr order" is the red-proof).
		function emitBuild(el: Node): string {
			const rName = "_r$" + bIdx.toString();
			bIdx = bIdx + 1;
			bStmts.push({
				kind: NodeKind.VariableDecl, line: el.line, column: el.column,
				declName: rName, declType: "", declKind: DeclKind.Const,
				initializer: hostCall("h", "createElement", [tagName(el.jsxTag, el.line, el.column)], el.line, el.column),
			});
			for (const a of el.jsxAttrs) {
				if (a.kind === NodeKind.JSXAttribute) {
					if (isEventName(a.jsxAttrName)) { continue; }
					if (a.jsxAttrName === "ref") { continue; }
					if (a.jsxAttrName === "style" && a.jsxAttrValue.kind !== NodeKind.StringLiteral) { continue; }
					const v = a.jsxAttrValue.kind === NodeKind.StringLiteral ? a.jsxAttrValue : strLit("", a.line, a.column);
					bStmts.push({
						kind: NodeKind.ExprStmt, line: a.line, column: a.column,
						expr: boundCall(boundSetAttr, [ident("h", a.line, a.column), ident(rName, a.line, a.column), strLit(a.jsxAttrName, a.line, a.column), v], a.line, a.column),
					});
				}
			}
			for (const c of el.jsxChildren) {
				if (c.kind === NodeKind.JSXText) {
					const cleaned = cleanJsxText(c.jsxText);
					if (cleaned !== "") {
						bStmts.push({
							kind: NodeKind.ExprStmt, line: c.line, column: c.column,
							expr: hostCall("h", "append", [ident(rName, c.line, c.column), hostCall("h", "createText", [strLit(cleaned, c.line, c.column)], c.line, c.column)], c.line, c.column),
						});
					}
				} else if (c.kind === NodeKind.JSXExpressionContainer) {
					bStmts.push({
						kind: NodeKind.ExprStmt, line: c.line, column: c.column,
						expr: hostCall("h", "append", [ident(rName, c.line, c.column), hostCall("h", "createText", [strLit("", c.line, c.column)], c.line, c.column)], c.line, c.column),
					});
				} else if (c.kind === NodeKind.JSXElement) {
					const kid = emitBuild(c);
					bStmts.push({
						kind: NodeKind.ExprStmt, line: c.line, column: c.column,
						expr: hostCall("h", "append", [ident(rName, c.line, c.column), ident(kid, c.line, c.column)], c.line, c.column),
					});
				}
			}
			return rName;
		}

		// Per-instance wiring: dynamic attrs (one effect each), events, style,
		// then the walk into children that carry dynamic spots.
		function emitWire(el: Node, elVar: string): void {
			pushAttrs(wStmts, el, elVar, "template");
			let lastVar = "";
			let lastIdx = 0 - 1;
			let slot = 0;
			for (const c of el.jsxChildren) {
				let occupies = true;
				let wants = false;
				if (c.kind === NodeKind.JSXText) {
					occupies = cleanJsxText(c.jsxText) !== "";
				} else if (c.kind === NodeKind.JSXExpressionContainer) {
					wants = true;
				} else if (c.kind === NodeKind.JSXElement) {
					wants = needsHandle(c);
				} else {
					occupies = false;
				}
				if (!occupies) { continue; }
				if (wants) {
					let curVar = lastVar;
					let k = lastIdx;
					if (lastVar === "") {
						curVar = "_p$" + pIdx.toString();
						pIdx = pIdx + 1;
						wStmts.push({
							kind: NodeKind.VariableDecl, line: c.line, column: c.column,
							declName: curVar, declType: "", declKind: DeclKind.Const,
							initializer: {
								kind: NodeKind.CallExpr, line: c.line, column: c.column,
								callee: boundChildOf,
								arguments: [ident("_host$", c.line, c.column), ident(elVar, c.line, c.column)],
							},
						});
						k = 0;
					}
					while (k < slot) {
						const nextVar = "_p$" + pIdx.toString();
						pIdx = pIdx + 1;
						wStmts.push({
							kind: NodeKind.VariableDecl, line: c.line, column: c.column,
							declName: nextVar, declType: "", declKind: DeclKind.Const,
							initializer: {
								kind: NodeKind.CallExpr, line: c.line, column: c.column,
								callee: boundSiblingOf,
								arguments: [ident("_host$", c.line, c.column), ident(curVar, c.line, c.column)],
							},
						});
						curVar = nextVar;
						k = k + 1;
					}
					lastVar = curVar;
					lastIdx = slot;
					if (c.kind === NodeKind.JSXExpressionContainer) {
						wStmts.push({
							kind: NodeKind.ExprStmt, line: c.line, column: c.column,
							expr: !isReactiveExpr(c.jsxExpr) && !isAccessorTyped(c.jsxExpr) ? hostCall("_host$", "setText", [ident(curVar, c.line, c.column), asText(c.jsxExpr)], c.line, c.column) : {
								kind: NodeKind.CallExpr, line: c.line, column: c.column,
								callee: boundBindText,
								arguments: [
									ident("_host$", c.line, c.column),
									ident(curVar, c.line, c.column),
									{
										kind: NodeKind.ArrowFunction, line: c.line, column: c.column,
										arrowParams: [], arrowParamTypes: [], arrowFlags: "", arrowReturnType: "",
										arrowBody: asText(c.jsxExpr),
									},
								],
							},
						});
					} else {
						emitWire(c, curVar);
					}
				}
				slot = slot + 1;
			}

			pushHtmlRef(wStmts, el, elVar);
		}

		const tplRoot = emitBuild(node);
		emitWire(node, "_p$0");
		if (errNodes.length > 0) { error(errMsgs[0], errNodes[0]); }
		bStmts.push({
			kind: NodeKind.ReturnStmt, line: L, column: C,
			argument: { kind: NodeKind.Identifier, line: L, column: C, name: tplRoot },
		});

		const tplName = "_tpl" + L.toString() + "_" + C.toString();
		return {
			kind: NodeKind.SpliceMany, line: L, column: C,
			spliceNodes: [
				{
					kind: NodeKind.VariableDecl, line: L, column: C,
					flags: (0 as BitSet<NodeFlag>).incl(NodeFlag.StaticStorage),
					declName: tplName, declType: "", declKind: DeclKind.Const,
					nameLocation: { line: L, column: C },
					initializer: {
						kind: NodeKind.CallExpr, line: L, column: C,
						callee: boundCreateTemplate,
						arguments: [{
							kind: NodeKind.ArrowFunction, line: L, column: C,
							arrowParams: ["h"], arrowParamTypes: [""], arrowFlags: "", arrowReturnType: "",
							arrowBody: { kind: NodeKind.BlockStmt, line: L, column: C, statements: bStmts },
						}],
					},
				},
				{
					kind: NodeKind.CallExpr, line: L, column: C,
					callee: boundMountTemplate,
					arguments: [
						{ kind: NodeKind.Identifier, line: L, column: C, name: tplName },
						{
							kind: NodeKind.ArrowFunction, line: L, column: C,
							arrowParams: ["_host$", "_p$0"], arrowParamTypes: ["", ""], arrowFlags: "", arrowReturnType: "void",
							arrowBody: { kind: NodeKind.BlockStmt, line: L, column: C, statements: wStmts },
						},
					],
				},
			],
		};
	}

	let stmts: Node[] = [];
	let rIdx = 0;
	let tIdx = 0;
	let kIdx = 0;

	function pushInsert(parentVar: string, child: Node, atRoot: boolean, ln: int32, col: int32): void {
		stmts.push({
			kind: NodeKind.ExprStmt, line: ln, column: col,
			expr: atRoot ? {
				kind: NodeKind.CallExpr, line: ln, column: col,
				callee: boundPlace,
				arguments: [ident("_host$", ln, col), ident(parentVar, ln, col), child, ident("_before$", ln, col)],
			} : hostCall("_host$", "append", [ident(parentVar, ln, col), child], ln, col),
		});
	}

	let inTag = false;
	function givenKids(v: Node): Node[] {
		if (v.kind === NodeKind.NullLiteral) { return []; }
		return [v.kind === NodeKind.JSXElement ? v : { kind: NodeKind.JSXExpressionContainer, line: v.line, column: v.column, jsxExpr: v }];
	}
	function emitKids(kids: Node[], parentVar: string, atRoot: boolean): void {
		for (const c of kids) {
			const beforeArg: Node = atRoot ? ident("_before$", c.line, c.column) : { kind: NodeKind.NullLiteral, line: c.line, column: c.column };
			if (c.kind === NodeKind.JSXText) {
				const cleaned = cleanJsxText(c.jsxText);
				if (cleaned !== "") {
					pushInsert(parentVar, hostCall("_host$", "createText", [strLit(cleaned, c.line, c.column)], c.line, c.column), atRoot, c.line, c.column);
				}
			} else if (c.kind === NodeKind.JSXExpressionContainer) {
				if (inTag && isFunctionValued(c.jsxExpr) && !isNodeTyped(c.jsxExpr)) {
					push(stmts, call(boundMountChild, [ident("_host$", c.line, c.column), ident(parentVar, c.line, c.column), beforeArg, made(lowerNodeSlot(c.jsxExpr))], c));
					continue;
				}
				const nodeValued = isNodeValued(c.jsxExpr);
				if (nodeValued && isReactiveSelection(c.jsxExpr)) { errNodes.push(c.jsxExpr); errMsgs.push(reactiveNodeMsg); }
				const liveSpot = !nodeValued && (isReactiveExpr(c.jsxExpr) || isAccessorTyped(c.jsxExpr));
				if (isNullableNodeTyped(c.jsxExpr)) {
					pushWhenPresent(stmts, boundMountChild, [ident("_host$", c.line, c.column), ident(parentVar, c.line, c.column), beforeArg], c.jsxExpr, [], c.line, c.column);
					continue;
				}
				if (!liveSpot) {
					stmts.push({
						kind: NodeKind.ExprStmt, line: c.line, column: c.column,
						expr: {
							kind: NodeKind.CallExpr, line: c.line, column: c.column,
							callee: boundMountChild,
							arguments: [ident("_host$", c.line, c.column), ident(parentVar, c.line, c.column), beforeArg, isNodeTyped(c.jsxExpr) ? made(c.jsxExpr) : nodeValued ? c.jsxExpr : asText(c.jsxExpr)],
						},
					});
					continue;
				}
				const tName = "_t$" + tIdx.toString();
				tIdx = tIdx + 1;
				stmts.push({
					kind: NodeKind.VariableDecl, line: c.line, column: c.column,
					declName: tName, declType: "", declKind: DeclKind.Const,
					initializer: hostCall("_host$", "createText", [strLit("", c.line, c.column)], c.line, c.column),
				});
				stmts.push({
					kind: NodeKind.ExprStmt, line: c.line, column: c.column,
					expr: {
						kind: NodeKind.CallExpr, line: c.line, column: c.column,
						callee: boundBindText,
						arguments: [
							ident("_host$", c.line, c.column),
							ident(tName, c.line, c.column),
							{
								kind: NodeKind.ArrowFunction, line: c.line, column: c.column,
								arrowParams: [], arrowParamTypes: [], arrowFlags: "", arrowReturnType: "",
								arrowBody: asText(c.jsxExpr),
							},
						],
					},
				});
				pushInsert(parentVar, ident(tName, c.line, c.column), atRoot, c.line, c.column);
			} else if (c.kind === NodeKind.JSXElement && isComponentTag(c)) {
				const kName = "_k$" + kIdx.toString();
				kIdx = kIdx + 1;
				stmts.push({
					kind: NodeKind.VariableDecl, line: c.line, column: c.column,
					declName: kName, declType: "", declKind: DeclKind.Const,
					initializer: made(componentCall(c)),
				});
				stmts.push({
					kind: NodeKind.ExprStmt, line: c.line, column: c.column,
					expr: {
						kind: NodeKind.CallExpr, line: c.line, column: c.column,
						callee: ident(kName, c.line, c.column),
						arguments: [ident("_host$", c.line, c.column), ident(parentVar, c.line, c.column), beforeArg],
					},
				});
			} else if (c.kind === NodeKind.JSXElement) {
				const el = c;
				const rName = "_r$" + rIdx.toString();
				rIdx = rIdx + 1;
				const tag = hostTagOf(el);
				pushConst(stmts, rName, hostCall("_host$", "createElement", [tag === null ? tagName(el.jsxTag, el.line, el.column) : wireName(el)], el.line, el.column));
				if (tag !== null && tag.elements[4].kind !== NodeKind.NullLiteral) { push(stmts, call(tag.elements[4], [ident("_host$", el.line, el.column), ident(rName, el.line, el.column)], el)); }
				const take = pushAttrs(stmts, el, rName, "");
				if (isText(el)) {
					if (significantKids(el).length > 0 || attrNamed(el.jsxAttrs, "children") !== null) { pushText(stmts, el, rName); }
				} else {
					const wasEarly = early;
					const wasInTag = inTag;
					early = early && tag !== null && significantKids(el).length <= 1;
					inTag = tag !== null;
					const given = tag === null || significantKids(el).length > 0 ? null : attrNamed(el.jsxAttrs, "children");
					emitKids(given === null ? el.jsxChildren : givenKids(given.jsxAttrValue), rName, false);
					early = wasEarly;
					inTag = wasInTag;
				}
				if (!atRoot) { pushInsert(parentVar, ident(rName, el.line, el.column), atRoot, el.line, el.column); }
				if (tag === null) { pushHtmlRef(stmts, el, rName); } else { pushTagRef(stmts, el, rName, take); }
				if (atRoot) { pushInsert(parentVar, ident(rName, el.line, el.column), atRoot, el.line, el.column); }
			}
		}
	}

	early = node.kind === NodeKind.JSXElement && hostTagOf(node) !== null;
	emitKids(node.kind === NodeKind.JSXFragment ? node.jsxFragChildren : [node], "_parent$", true);
	if (errNodes.length > 0) { error(errMsgs[0], errNodes[0]); }

	return withMade({
		kind: NodeKind.CallExpr, line: L, column: C, callee: boundNodeOf,
		arguments: [{
			kind: NodeKind.ArrowFunction, line: L, column: C,
			arrowParams: ["_host$", "_parent$", "_before$"], arrowParamTypes: ["", "", ""], arrowFlags: "", arrowReturnType: "void",
			arrowBody: { kind: NodeKind.BlockStmt, line: L, column: C, statements: stmts },
		}],
	});
}
