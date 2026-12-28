import { element } from "../../src/macros/ui/element";
import { imagesLoading } from "../../src/render/imageLoads";
import { render } from "../../src/render/host";
import { View, Text, TextInput } from "../../src/components/primitives";
import { Errored, Loading } from "../../src/macros/ui/flow";
import { FontFaces } from "../../src/render/fontFaces";
import { FontWeight } from "../../src/render/style";
import { Accessor } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { NeonEvent } from "../../src/render/event";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { createVoidHostWith, VoidHost, VoidNode } from "../../src/platform/void/host";
import { Scene2D, NodeRef, text as labelText } from "../../../void/src/void2d/node";
import { rgba } from "../../../void/src/void2d/types";
import { create } from "../../../void/src/void2d/scene";
import { FontId, addFont, fontFace } from "../../../void/src/void2d/font";
import { LoadState } from "../../../void/src/loader/load";
import { RemoteFile, createObjectURL, readRemoteFilesWith, revokeObjectURL } from "../../../void/src/loader/file";
import { sleepAsync } from "std/core/promise";

const LATIN = "../void/assets/font.ttf";
const MONO = "../void/tests/fonts/cascadiaSubset.ttf";
const CJK = "../void/tests/fonts/NotoSansSC-subset.ttf";

function host(): VoidHost {
	const r = addFont(LATIN);
	if (!r.ok) { throw new Error(`the test font did not load from ${LATIN}; run from the Neon checkout root beside ../void`); }
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), r.value);
}

function hostFace(): int32 {
	const r = addFont(LATIN);
	return r.ok ? fontFace(r.value) : -1;
}

function fontOfText(vh: VoidHost, path: int32[]): FontId {
	let n = vh.root as VoidNode;
	for (const i of path) { n = vh.tree.childrenOf(n)[i]; }
	if (n.para === null) { throw new Error("this node has no paragraph label"); }
	return (n.para as NodeRef).textStyle().font;
}

function refusal(run: () => void): string {
	try { run(); } catch (error) { return error.message; }
	return "none";
}

test "a Text naming a declared family draws with the declared file, and two scopes declaring one family keep their own files" {
	const vh = host();
	const dispose = render(element(<View>
		<FontFaces faces={[{ family: "Card", src: LATIN }]}><Text style={{ fontFamily: "Card" }}>a</Text></FontFaces>
		<FontFaces faces={[{ family: "Card", src: CJK }]}><Text style={{ fontFamily: "Card" }}>b</Text></FontFaces>
	</View>), vh.host, vh.root);
	vh.layout(400.0, 200.0, 1.0);
	const latin = fontOfText(vh, [0, 0]);
	const cjk = fontOfText(vh, [0, 1]);
	assert fontFace(latin) !== fontFace(cjk), "both scopes resolved \"Card\" to one face";
	dispose();
}

test "a declared family keeps its weights apart, and a fallback list mixes declared and registered names" {
	const vh = host();
	const dispose = render(element(<FontFaces faces={[
		{ family: "Stat", src: LATIN, weight: "400" },
		{ family: "Stat", src: CJK, weight: "700" },
	]}>
		<View>
			<Text style={{ fontFamily: "Stat" }}>a</Text>
			<Text style={{ fontFamily: "Stat", fontWeight: "bold" }}>b</Text>
		</View>
	</FontFaces>), vh.host, vh.root);
	vh.layout(400.0, 200.0, 1.0);
	assert fontFace(fontOfText(vh, [0, 0])) !== fontFace(fontOfText(vh, [0, 1])), "regular and bold resolved to one face";
	dispose();
}

test "a face whose file cannot be read is refused at the declaration, naming the face" {
	const vh = host();
	const message = refusal((): void => {
		render(element(<FontFaces faces={[{ family: "Gone", src: "missing/gone.ttf", weight: "600" }]}><View /></FontFaces>), vh.host, vh.root);
	});
	assert message.includes(`FontFaces: face "Gone" 600 normal: src "missing/gone.ttf" cannot be read`), message;
}

test "a family outside every declaration keeps the host's refusal naming the family" {
	const vh = host();
	const message = refusal((): void => {
		render(element(<View>
			<FontFaces faces={[{ family: "Card", src: LATIN }]}><View /></FontFaces>
			<Text style={{ fontFamily: "Card" }}>x</Text>
		</View>), vh.host, vh.root);
		vh.layout(400.0, 200.0, 1.0);
	});
	assert message.includes(`font family "Card" has no registered face`), message;
}

test "a family name a family list cannot carry, and one face declared twice, are refused by name" {
	const vh = host();
	const comma = refusal((): void => {
		render(element(<FontFaces faces={[{ family: "A, B", src: LATIN }]}><View /></FontFaces>), vh.host, vh.root);
	});
	assert comma.includes(`FontFaces: family "A, B" has a comma or a quote`), comma;
	const twice = refusal((): void => {
		render(element(<FontFaces faces={[{ family: "A", src: LATIN }, { family: "A", src: CJK, weight: "normal" }]}><View /></FontFaces>), vh.host, vh.root);
	});
	assert twice.includes(`FontFaces: face "A" 400 normal is declared twice`), twice;
}

test "the same declaration mounted again reads its file once and draws with the same font, and another weight of the file does not" {
	const url = createObjectURL(readFileBytes(MONO));
	const drawn = (weight: FontWeight): FontId => {
		const vh = host();
		const dispose = render(element(<FontFaces faces={[{ family: "Again", src: url, weight }]}>
			<Text style={{ fontFamily: "Again", fontWeight: weight }}>a</Text>
		</FontFaces>), vh.host, vh.root);
		vh.layout(400.0, 200.0, 1.0);
		const font = fontOfText(vh, [0]);
		dispose();
		return font;
	};
	const first = drawn("400");
	revokeObjectURL(url);
	assert drawn("400") === first, "a second mount took another font";
	assert drawn("700") !== first, "a 700 face resolved to the 400 one";
}

// A server's file that answers when the test says so.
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

function heldFile(url: string): HeldFile {
	const file = asked.get(url);
	if (file === null) { throw new Error(`nothing asked for ${url}`); }
	return file;
}

async function until(done: () => boolean): Promise<void> {
	for (let turn = 0; turn < 200 && !done(); turn += 1) {
		await sleepAsync(5);
		flush();
	}
}

test "a Text whose family is still on its way draws in the host's font, and is laid out again in its own once the file is in" {
	const url = "https://fonts.test/late.ttf";
	const vh = host();
	let asks = 0;
	vh.onDirty((): void => { asks += 1; });
	const widths: number[] = [];
	const dispose = render(element(<FontFaces faces={[{ family: "Late", src: url }]}>
		<View style={{ alignItems: "flex-start" }}>
			<View onLayout={(e: NeonEvent): void => { widths.push(e.width); }}><Text style={{ fontFamily: "Late" }}>mmmiii</Text></View>
			<Text style={{ fontFamily: "Late, Nowhere" }}>a</Text>
			<Text>plain <Text style={{ fontFamily: "Late" }}>span</Text></Text>
		</View>
	</FontFaces>), vh.host, vh.root);
	vh.layout(400.0, 200.0, 1.0);
	const own = hostFace();
	const shown = (): int32 => fontFace(fontOfText(vh, [0, 0, 0]));
	assert shown() === own, "a pending family draws in the host's font";
	assert fontFace(fontOfText(vh, [0, 1])) === own, "so does a list with a family nobody registered behind it";
	const before = asks;
	heldFile(url).arrive(MONO);
	await until((): boolean => shown() !== own);
	assert shown() !== own && fontFace(fontOfText(vh, [0, 1])) === shown(), "both Texts take the file";
	const span = (vh.tree.childrenOf(vh.tree.childrenOf(vh.root as VoidNode)[0])[2]).runs[1].font;
	assert fontFace(span) === shown(), "so does a span";
	assert asks > before, "the host asks for a frame";
	vh.layout(400.0, 200.0, 1.0);
	flush();
	assert widths.length === 2 && widths[0] !== widths[1], `laid out at ${widths.join(", ")}`;
	dispose();
}

test "a family that comes after its host has closed draws nothing" {
	const url = "https://fonts.test/closed.ttf";
	const vh = host();
	render(element(<FontFaces faces={[{ family: "Closed", src: url }]}><Text style={{ fontFamily: "Closed" }}>a</Text></FontFaces>), vh.host, vh.root);
	vh.layout(400.0, 200.0, 1.0);
	const text = vh.tree.childrenOf(vh.root as VoidNode)[0];
	assert text.awaitedFont !== null, "the Text waits for its family";
	vh.close();
	heldFile(url).arrive(MONO);
	await until((): boolean => text.awaitedFont === null);
	assert text.awaitedFont === null, "the wait ends";
}

test "a TextInput takes its family once the file is in" {
	const url = "https://fonts.test/field.ttf";
	const vh = host();
	const dispose = render(element(<FontFaces faces={[{ family: "Field", src: url }]}>
		<TextInput value="a" style={{ fontFamily: "Field" }} />
	</FontFaces>), vh.host, vh.root);
	vh.layout(400.0, 200.0, 1.0);
	const own = hostFace();
	const field = vh.tree.childrenOf(vh.root as VoidNode)[0];
	const shown = (): int32 => fontFace((field.fieldLabel as NodeRef).textStyle().font);
	const high = vh.describe(field).h;
	assert shown() === own, "a pending family draws in the host's font";
	heldFile(url).arrive(CJK);
	await until((): boolean => shown() !== own);
	assert shown() !== own, "the field kept the host's font";
	vh.layout(400.0, 200.0, 1.0);
	assert vh.describe(field).h !== high, `the field is as high as its own font's row: ${high}`;
	dispose();
}

test "a Loading around a declaration shows its fallback until the face is in" {
	const url = "https://fonts.test/awaited.ttf";
	const vh = host();
	const dispose = render(element(<Loading fallback={<Text>wait</Text>}>
		<FontFaces faces={[{ family: "Awaited", src: url }]}><Text style={{ fontFamily: "Awaited" }}>in</Text></FontFaces>
	</Loading>), vh.host, vh.root);
	const shown = (): string => {
		vh.layout(400.0, 200.0, 1.0);
		const texts = vh.tree.childrenOf(vh.root as VoidNode).filter((n: VoidNode): boolean => n.para !== null);
		return texts.map((n: VoidNode): string => (n.para as NodeRef).labelText()).join("|");
	};
	flush();
	assert shown() === "wait", shown();
	heldFile(url).arrive(MONO);
	await until((): boolean => shown() === "in");
	assert shown() === "in", shown();
	dispose();
}

test "a face that fails to arrive is refused by family and URL, to the Errored around it" {
	const url = "https://fonts.test/lost.ttf";
	const vh = host();
	let refused = "";
	const dispose = render(element(<Errored fallback={(err: Accessor<Error>, reset: () => void) => {
		refused = err().message;
		return element(<Text>failed</Text>);
	}}>
		<FontFaces faces={[{ family: "Lost", src: url }]}><Text style={{ fontFamily: "Lost" }}>a</Text></FontFaces>
	</Errored>), vh.host, vh.root);
	vh.layout(400.0, 200.0, 1.0);
	assert refused === "", refused;
	heldFile(url).fail("HTTP 404");
	await until((): boolean => refused !== "");
	assert refused === `FontFaces: face "Lost" 400 normal: src "${url}" cannot be read: HTTP 404`, refused;
	dispose();
}

test "a host that waits for what still loads waits for a late font too, until its text is laid out again, fails or goes" {
	const vh = host();
	const before = imagesLoading();
	const mount = (family: string): (() => void) => {
		const dispose = render(element(<FontFaces faces={[{ family, src: `https://fonts.test/${family}.ttf` }]}>
			<Text style={{ fontFamily: family }}>a</Text>
			<Text>plain</Text>
		</FontFaces>), vh.host, vh.root);
		vh.layout(400.0, 200.0, 1.0);
		return dispose;
	};
	const arrives = mount("Counted");
	assert imagesLoading() === before + 1, `${imagesLoading() - before} waiting beside a font on its way`;
	heldFile("https://fonts.test/Counted.ttf").arrive(MONO);
	await until((): boolean => fontFace(fontOfText(vh, [0])) !== hostFace());
	assert imagesLoading() === before + 1, "it waits until the text is laid out in it";
	vh.layout(400.0, 200.0, 1.0);
	assert imagesLoading() === before, `${imagesLoading() - before} still waiting after that`;
	arrives();

	const goes = mount("Gone");
	assert imagesLoading() === before + 1;
	goes();
	assert imagesLoading() === before, `${imagesLoading() - before} waiting for a text that is gone`;

	const url = "https://fonts.test/Uncounted.ttf";
	const fails = render(element(<Errored fallback={(err: Accessor<Error>, reset: () => void) => element(<Text>failed</Text>)}>
		<FontFaces faces={[{ family: "Uncounted", src: url }]}><Text style={{ fontFamily: "Uncounted" }}>a</Text></FontFaces>
	</Errored>), vh.host, vh.root);
	vh.layout(400.0, 200.0, 1.0);
	assert imagesLoading() === before + 1;
	heldFile(url).fail("HTTP 404");
	await until((): boolean => {
		vh.layout(400.0, 200.0, 1.0);
		return imagesLoading() === before;
	});
	assert imagesLoading() === before, `${imagesLoading() - before} waiting for a font that failed`;
	fails();
}
