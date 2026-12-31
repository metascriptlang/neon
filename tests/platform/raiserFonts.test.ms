import { render, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { GuestProgram, GuestSlot, openGuest, loadGuest, openSlot, closeSlot } from "../../src/platform/raiser/native";
import { createVoidHost, createVoidHostWith, VoidHost, VoidNode } from "../../src/platform/void/host";
import { NodeRef, DrawKind, Scene2D, kind, text, numChildren, getChildAt } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { rgba } from "../../../void/src/void2d/types";
import { FontId, DEFAULT_FONT, FontStyle as FaceStyle, addFont, fontFace, registerFace } from "../../../void/src/void2d/font";
import { LoadState } from "../../../void/src/loader/load";
import { RemoteFile, readRemoteFilesWith } from "../../../void/src/loader/file";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { flush } from "../../src/core/runtime";
import { sleepAsync } from "std/core/promise";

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

const FONT = "tests/ios/voidArea/assets/font.ttf";

const HOST_FONT = "../void/assets/font.ttf";
const HOST_FAMILY = "Slot Host";

function hostWithFamily(): VoidHost {
	registerFace(HOST_FONT, HOST_FAMILY, 400, FaceStyle.Normal);
	registerFace(HOST_FONT, HOST_FAMILY, 700, FaceStyle.Normal);
	const font = addFont(HOST_FONT);
	if (!font.ok) { throw new Error(`${HOST_FONT}: ${font.error.toString()}`); }
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), font.value, HOST_FAMILY);
}

// The fonts of every label that draws text at or under a node, each once.
function fontsIn(n: NodeRef, into: FontId[]): FontId[] {
	if (n.kind() === DrawKind.Label && n.text() !== "" && !into.includes(n.textStyle().font)) { into.push(n.textStyle().font); }
	for (let i: int32 = 0; i < n.numChildren(); i += 1) { fontsIn(n.getChildAt(i), into); }
	return into;
}

test "a guest TextInput, one line or many, draws in the family its FontFaces declared, as a Text does" {
	const vh = laidOut("declaredFields");
	assert errors.length === 0, errors.join(" | ");
	const fonts = fontsIn((vh.root as VoidNode).ref, []);
	assert fonts.length === 1 && fonts[0] !== DEFAULT_FONT, `${fonts.length} fonts for a text and two fields of one family`;
}

test "a slot given a font draws its guest's unnamed text in it, and the host and the other slots keep theirs" {
	errors.splice(0, errors.length);
	const vh = hostWithFamily();
	const own = vh.host.createElement("view");
	const other = vh.host.createElement("view");
	vh.host.append(vh.root, own);
	vh.host.append(vh.root, other);
	const slot = openSlot(program(), "plain", [], vh.host, own, null, null, null, FONT);
	const plain = openSlot(program(), "plain", [], vh.host, other, null);
	vh.layout(400.0, 300.0, 1.0);
	assert errors.length === 0, errors.join(" | ");
	const given = fontsIn((own as VoidNode).ref, []);
	const kept = fontsIn((other as VoidNode).ref, []);
	assert given.length > 0 && kept.length > 0, `${given.length} fonts in the slot given one, ${kept.length} in the other`;
	assert !kept.some((f: FontId): boolean => given.includes(f)), "a text of one slot drew in the other's font";
	const after = vh.host.createElement("text") as VoidNode;
	assert after.face === null, "the host's own text took the slot's font";
	closeSlot(slot);
	vh.layout(400.0, 300.0, 1.0);
	assert fontsIn((other as VoidNode).ref, []).every((f: FontId): boolean => kept.includes(f)), "closing the first slot changed the second";
	closeSlot(plain);
}

test "a slot given a font its project does not have names the file" {
	const vh = createVoidHost();
	let refused = "";
	try { openSlot(program(), "plain", [], vh.host, vh.root, null, null, null, "missing/gone.ttf"); } catch (error) { refused = error.message; }
	assert refused.includes("missing/gone.ttf") && refused.includes("cannot be read"), refused;
	assert vh.tree.childrenOf(vh.root as VoidNode).length === 0, "the refused slot left its markers in the tree";
}

class HeldFile extends RemoteFile {
	arrive(path: string): void {
		this.read = readFileBytes(path);
		this.state = LoadState.Ready;
	}

	fail(why: string): void {
		this.error = why;
		this.state = LoadState.Failed;
	}
}

const asked: Map<string, HeldFile> = new Map<string, HeldFile>();
readRemoteFilesWith((url, queued, revalidate, request): RemoteFile => {
	const file = new HeldFile();
	asked.set(url, file);
	return file;
});

async function until(done: () => boolean): Promise<void> {
	for (let turn = 0; turn < 200 && !done(); turn += 1) {
		await sleepAsync(5);
		flush();
	}
}

function hostFace(): int32 {
	const font = addFont(HOST_FONT);
	if (!font.ok) { throw new Error(`${HOST_FONT}: ${font.error.toString()}`); }
	return fontFace(font.value);
}

const LATE_FILE = "../void/tests/fonts/cascadiaSubset.ttf";

function facesIn(n: NodeRef): int32[] { return fontsIn(n, []).map((font: FontId): int32 => fontFace(font)); }

test "a slot given a font still on its way opens in the host's font, and all its unnamed text takes the file once it is in" {
	const url = "https://fonts.test/slot.ttf";
	errors.splice(0, errors.length);
	const vh = hostWithFamily();
	const own = vh.host.createElement("view");
	vh.host.append(vh.root, own);
	const slot = openSlot(program(), "plain", [], vh.host, own, null, null, null, url);
	vh.layout(400.0, 300.0, 1.0);
	const shown = (): int32[] => facesIn((own as VoidNode).ref);
	const before = hostFace();
	assert errors.length === 0, errors.join(" | ");
	assert shown().length > 0 && shown().every((face: int32): boolean => face === before), `before the file: ${shown().join(", ")}, the host's is ${before}`;
	(asked.get(url) as HeldFile).arrive(LATE_FILE);
	await until((): boolean => !shown().includes(before));
	assert shown().length > 0 && !shown().includes(before), `after the file: ${shown().join(", ")}, the host's is ${before}`;
	assert errors.length === 0, errors.join(" | ");
	closeSlot(slot);
}

test "a slot's font that never comes is the program's error naming the file, and its text stays in the host's font" {
	const url = "https://fonts.test/never.ttf";
	errors.splice(0, errors.length);
	const vh = hostWithFamily();
	const own = vh.host.createElement("view");
	vh.host.append(vh.root, own);
	const slot = openSlot(program(), "plain", [], vh.host, own, null, null, null, url);
	vh.layout(400.0, 300.0, 1.0);
	(asked.get(url) as HeldFile).fail("404");
	await until((): boolean => errors.length > 0);
	vh.layout(400.0, 300.0, 1.0);
	assert errors.length === 1 && errors[0].includes(url) && errors[0].includes("404"), errors.join(" | ");
	const shown = facesIn((own as VoidNode).ref);
	assert shown.length > 0 && shown.every((face: int32): boolean => face === hostFace()), `faces ${shown.join(", ")}`;
	closeSlot(slot);
}
