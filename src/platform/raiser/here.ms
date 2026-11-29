import { Node, NodeKind, expansionFile } from "std/meta";

// The root of the Neon checkout the calling module was compiled from: its file, cut before src/.
export macro builtNeonRoot(): Node {
	const file = expansionFile();
	const at = file.lastIndexOf("/src/");
	if (at < 0) { throw new Error(`builtNeonRoot() expanded in ${file}, which is not under a Neon src/ directory`); }
	return { kind: NodeKind.StringLiteral, line: 0, column: 0, value: file.substring(0, at) };
}
