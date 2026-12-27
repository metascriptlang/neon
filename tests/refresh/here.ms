import { Node, NodeKind, expansionFile } from "std/meta";
import { projectFile } from "../../src/macros/projectFile";

export macro thisFile(): Node {
	return { kind: NodeKind.StringLiteral, line: 0, column: 0, value: projectFile(expansionFile()) };
}
