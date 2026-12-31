import { Node, NodeKind, getType, getTypeImpl, error } from "std/meta";

// One <tag> per prop it declares and per sample written for that prop's name or type. A prop with no sample does not build.
export macro everyProp(tag: Node, samples: Node, kid: Node): Node {
	const L = tag.line;
	const C = tag.column;
	function peel(t: Node): Node {
		let cur = t;
		while (cur.kind === NodeKind.TypeGeneric && cur.typExprBase.kind === NodeKind.Identifier
			&& (cur.typExprBase.name === "Ref" || cur.typExprBase.name === "Borrow" || cur.typExprBase.name === "Accessor")) { cur = peel(cur.typExprArgs[0]); }
		if (cur.kind !== NodeKind.TypeUnion) { return cur; }
		const kept: Node[] = [];
		for (const m of cur.typExprMembers) { if (!(m.kind === NodeKind.Identifier && m.name === "null")) { kept.push(m); } }
		return kept.length === 1 ? peel(kept[0]) : cur;
	}
	function keyOf(t: Node): string {
		const p = peel(t);
		if (p.kind === NodeKind.Identifier) { return p.name; }
		if (p.kind === NodeKind.TypeFunction) { return p.typExprReturn.kind === NodeKind.Identifier && p.typExprReturn.name === "boolean" ? "asks" : "handler"; }
		if (p.kind === NodeKind.TypeArray) { return keyOf(p.typExprElement) + "List"; }
		return "union";
	}
	function made(prop: string, form: string, value: Node | null): Node {
		const attrs: Node[] = value === null ? [] : [{ kind: NodeKind.JSXAttribute, line: L, column: C, jsxAttrName: prop, jsxAttrValue: value }];
		const element: Node = { kind: NodeKind.JSXElement, line: L, column: C, jsxTag: tag.name, jsxAttrs: attrs, jsxChildren: kid.kind === NodeKind.NullLiteral ? [] : [{ kind: NodeKind.JSXExpressionContainer, line: L, column: C, jsxExpr: kid }], jsxSelfClosing: kid.kind === NodeKind.NullLiteral };
		return { kind: NodeKind.ObjectLiteral, line: L, column: C, keys: ["name", "make"], properties: [
			{ kind: NodeKind.StringLiteral, line: L, column: C, value: tag.name + "." + prop + "." + form },
			{ kind: NodeKind.ArrowFunction, line: L, column: C, arrowParams: [], arrowParamTypes: [], arrowFlags: "", arrowReturnType: "NeonNode", arrowBody: element },
		] };
	}
	const declared = peel(getType(tag) as Node);
	const props = getTypeImpl(declared.kind === NodeKind.TypeGeneric ? declared.typExprArgs[1] : declared.typExprParams[0]) as Node;
	const out: Node[] = [made("", "", null)];
	for (let i = 0; i < props.typExprFieldNames.length; i = i + 1) {
		const prop = props.typExprFieldNames[i];
		if (prop === "children") { continue; }
		const key = keyOf(props.typExprFieldTypes[i]);
		let at = samples.keys.indexOf(prop);
		if (at < 0) { at = samples.keys.indexOf(key); }
		if (at < 0) { error("no sample for the prop '" + prop + "' of <" + tag.name + ">, of type " + key + ": add one named '" + prop + "' or '" + key + "'", tag); continue; }
		const forms = samples.properties[at];
		for (let j = 0; j < forms.keys.length; j = j + 1) { out.push(made(prop, forms.keys[j], forms.properties[j])); }
	}
	return { kind: NodeKind.ArrayLiteral, line: L, column: C, elements: out };
}
