import { writeFile, mkdir, realpath } from "std/fs";
import { element } from "../../src/macros/ui/element";
import { HostNode, mockNode, mockHost, render, mockToString } from "../../src/render/host";
import { flush } from "../../src/core/runtime";
import {
	GuestProgram, GuestSlot, openGuest, loadSavedGuest, refreshSavedGuest, saveGuest, closeGuest, Diagnostic,
} from "../../src/platform/raiser/native";

const DIR = "out/raiserRefreshArea";
const errors: string[] = [];

function neonPath(rel: string): string { return `${realpath(".").split("\\").join("/")}/${rel}`; }

function written(path: string, text: string): void {
	const done = writeFile(path, text);
	if (!done.ok) { throw new Error(`${path}: ${done.error.message}`); }
}

function writeApp(label: string): void {
	mkdir("out");
	mkdir(DIR);
	written(`${DIR}/build.ms`, `const config = { deps: { neon: "file:${neonPath("")}" }, globalImports: [{ from: "${neonPath("src/converters")}", modulePass: "refreshPass" }], defines: { refresh: true } };\nexport default config;\n`);
	written(`${DIR}/app.ms`, `import { mountGuest } from "${neonPath("src/platform/raiser/guest")}";
import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Void } from "${neonPath("src/components/primitives")}";
import { Scene3D, Group } from "${neonPath("src/components/scene3d")}";
import { FontFaces } from "${neonPath("src/render/fontFaces")}";
import { Caption } from "./caption";

export { raiserDispatch, raiserDispose } from "${neonPath("src/platform/raiser/guest")}";

export function stage(root: int32): void {
	mountGuest(root, (): NeonNode => <View>
		<Void>
			<Caption />
			<View><FontFaces faces={[]}><Scene3D><Group name={"table"} /></Scene3D></FontFaces></View>
			<Caption />
		</Void>
	</View>);
}
`);
	written(`${DIR}/caption.ms`, `import { NeonNode } from "${neonPath("src/render/hostTypes")}";
import { View, Text } from "${neonPath("src/components/primitives")}";

export function Caption(): NeonNode {
	return <View><Text>${label}</Text></View>;
}
`);
}

function opened(): GuestProgram {
	const made = openGuest({ projectRoot: DIR, refresh: true });
	if (!made.ok) { throw new Error(made.error); }
	const p = made.value;
	p.onError = (message: string): void => { errors.push(message); };
	return p;
}

function bytes(editor: GuestProgram): Uint8Array {
	const saved = saveGuest(editor, `${DIR}/app.ms`);
	if (!saved.ok) { throw new Error(saved.error.map((d: Diagnostic): string => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return saved.value;
}

test "an edit to a component beside a Scene3D in a Void, the scene under a View and FontFaces as in a game, refreshes in place" {
	writeApp("caption v0");
	const editor = opened();
	const shown = opened();
	const first = loadSavedGuest(shown, bytes(editor));
	assert first.ok, first.ok ? "" : first.error.map((d: Diagnostic): string => d.message).join("\n");
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={shown} view="stage" args={[]} />), mockHost(), root as unknown as HostNode);
	flush();
	for (let i = 1; i <= 1; i++) {
		writeApp(`caption v${i}`);
		const refreshed = refreshSavedGuest(shown, bytes(editor));
		assert refreshed.ok, `edit ${i}: ${refreshed.ok ? "" : refreshed.error.map((d: Diagnostic): string => d.message).join("\n")}`;
		flush();
		assert mockToString(root).includes(`caption v${i}`), `edit ${i}: ${mockToString(root)}`;
	}
	assert errors.length === 0, errors.join("\n");
	unmount();
	closeGuest(editor);
	closeGuest(shown);
}
