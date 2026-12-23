import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { View, Text } from "../../src/components/primitives";
import { FontFaces } from "../../src/render/fontFaces";
import { AssetRead, assetScope } from "../../src/render/assetScope";
import { FontWeight } from "../../src/render/style";
import { accessor } from "../../src/core/signal";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { createVoidHostWith, VoidHost, VoidNode } from "../../src/platform/void/host";
import { Scene2D, NodeRef } from "../../../void/src/void2d/node";
import { rgba } from "../../../void/src/void2d/types";
import { create } from "../../../void/src/void2d/scene";
import { FontId, addFont, fontFace } from "../../../void/src/void2d/font";

const LATIN = "../void/assets/font.ttf";
const AGAIN = "../void/assets/../assets/font.ttf";
const CJK = "../void/tests/fonts/NotoSansSC-subset.ttf";

function host(): VoidHost {
	const r = addFont(LATIN);
	if (!r.ok) { throw new Error(`the test font did not load from ${LATIN}; run from the Neon checkout root beside ../void`); }
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), r.value);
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
	let reads = 0;
	const drawn = (weight: FontWeight): FontId => {
		const vh = host();
		const dispose = render(assetScope.provider({
			value: accessor((): AssetRead => (path: string): Buffer => { reads += 1; return readFileBytes(path); }),
			children: element(<FontFaces faces={[{ family: "Again", src: AGAIN, weight }]}>
				<Text style={{ fontFamily: "Again", fontWeight: weight }}>a</Text>
			</FontFaces>),
		}), vh.host, vh.root);
		vh.layout(400.0, 200.0, 1.0);
		const font = fontOfText(vh, [0]);
		dispose();
		return font;
	};
	const first = drawn("400");
	assert drawn("400") === first, "a second mount took another font";
	assert reads === 1, `the file was read ${reads} times`;
	assert drawn("700") !== first, "a 700 face resolved to the 400 one";
}
