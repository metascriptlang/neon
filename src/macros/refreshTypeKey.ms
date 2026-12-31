import { Node, NodeKind, childCount, childAt } from "std/meta";

export macro refreshTypeKey(value: Node): Node {
	let key = "";
	const type = value.nodeType;
	if (type !== null) {
		let stack: Node[] = [type as Node];
		while (stack.length > 0) {
			const m = stack.pop() as Node;
			key = key + "|" + m.kind.toString();
			if (m.kind == NodeKind.Identifier) {
				key = key + ":" + m.name;
			} else if (m.kind == NodeKind.TypeObject) {
				key = key + ":" + m.typExprTypeName + ":" + m.typExprFieldNames.join(",");
			} else if (m.kind == NodeKind.TypeArray) {
				key = key + ":" + m.typExprSize.toString();
			}
			const k = childCount(m);
			for (let i = k - 1; i >= 0; i -= 1) stack.push(childAt(m, i));
		}
	}
	return { kind: NodeKind.StringLiteral, line: value.line, column: value.column, value: key };
}
