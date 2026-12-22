import { render, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { GuestProgram, GuestSlot, openGuest, loadGuest } from "../../src/platform/raiser/native";
import { createVoidHost, VoidHost, VoidNode } from "../../src/platform/void/host";
import { NodeRef } from "../../../void/src/void2d/node";
import { FontId, DEFAULT_FONT } from "../../../void/src/void2d/font";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { MockNode, mockHost, mockNode, mockToString } from "../../src/render/host";

const errors: string[] = [];
let shared: GuestProgram | null = null;

function program(): GuestProgram {
	if (shared !== null) { return shared as GuestProgram; }
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/fonts.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	shared = p;
	return p;
}

function textFont(vh: VoidHost, n: VoidNode): FontId | null {
	if (n.isText && n.para !== null) { return (n.para as NodeRef).textStyle().font; }
	for (const child of vh.tree.childrenOf(n)) {
		const found = textFont(vh, child);
		if (found !== null) { return found; }
	}
	return null;
}

function laidOut(view: string): VoidHost {
	errors.splice(0, errors.length);
	const vh = createVoidHost();
	render(element(<View><GuestSlot program={program()} view={view} /></View>), vh.host, vh.root as HostNode);
	vh.layout(400.0, 300.0, 1.0);
	return vh;
}

test "a guest Text naming a family its FontFaces declared draws in the declared face, read through the program's reader" {
	const vh = laidOut("declared");
	assert errors.length === 0, errors.join(" | ");
	const font = textFont(vh, vh.root as VoidNode);
	assert font !== null && font !== DEFAULT_FONT, "the guest Text kept the host's default face";
}

test "a guest Text naming an undeclared family is the program's error, and the window keeps laying out" {
	laidOut("undeclared");
	assert errors.length === 1 && errors[0].includes(`font family "Nowhere Grotesk" has no registered face`), errors.join(" | ");
}

test "a guest face whose file cannot be read is the program's error at the declaration, naming the face" {
	laidOut("unreadable");
	assert errors.length === 1 && errors[0].includes(`FontFaces: face "Gone" 400 normal: src "missing/gone.ttf" cannot be read`), errors.join(" | ");
}

test "a guest component that asks assetScope for a file itself gets its bytes, with no provider in the guest" {
	errors.splice(0, errors.length);
	const root: MockNode = mockNode("root");
	const unmount = render(element(<GuestSlot program={program()} view="ownRead" />), mockHost(), root as unknown as HostNode);
	assert errors.length === 0, errors.join(" | ");
	const size = readFileBytes("tests/ios/voidArea/assets/font.ttf").length;
	assert mockToString(root).includes(`read ${size}`), mockToString(root);
	unmount();
}
