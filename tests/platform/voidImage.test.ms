import { element } from "../../src/macros/ui/element";
import { HostNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { NeonEvent } from "../../src/render/event";
import { View } from "../../src/components/primitives";
import { Style } from "../../src/render/style";
import { Image } from "../../src/components/image";
import { createVoidHost, VoidHost, VoidNode } from "../../src/platform/void/host";
import { imageCache, loadImage, releaseImage } from "../../../void/src/assets/imageLoad";
import { ImageTexture } from "../../../void/src/assets/imageTexture";
import { imagesLoading } from "../../src/render/imageLoads";
import { memoryWarnings } from "../../src/api/memoryWarning";
import { accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { AssetUrl, assetUrlScope } from "../../src/render/assetScope";
import { sleepAsync } from "std/core/promise";
import { setAttr } from "../../src/render/hostAttrs";

const MISSING = "tests/platform/fixtures/missing.png";
const GREEN = "tests/device/assets/green.png";
const TILE = "examples/windowsNative/tile.png";

function refusal(run: () => void): string {
	try { run(); } catch (error) { return error.message; }
	return "none";
}

async function laidOutUntil(vh: VoidHost, done: () => boolean): Promise<void> {
	for (let turn = 0; turn < 400 && !done(); turn += 1) {
		await sleepAsync(5);
		vh.layout(200.0, 200.0, 1.0);
	}
}

function urlShown(vh: VoidHost): string {
	const image = vh.tree.childrenOf(vh.root as VoidNode)[0].image;
	return image === null ? "nothing" : image.entry.fileUrl;
}

function holdersOf(url: string): int32 {
	const entry = imageCache().peek(url);
	return entry === null ? 0 : entry.holders;
}

test "an Image whose file cannot be read reports it through onError at a later layout, and counts as loading until then" {
	const vh = createVoidHost();
	const heard: string[] = [];
	const before = imagesLoading();
	const dispose = render(element(<View style={{ width: 200, height: 200 }}>
		<Image source={{ uri: MISSING }} style={{ width: 100, height: 100 }}
			onError={(e: NeonEvent): void => { heard.push(e.value); }} />
	</View>), vh.host, vh.root as HostNode);
	assert heard.length === 0, "the error waits for the layout, as RN's onError is asynchronous";
	assert imagesLoading() === before + 1, `${imagesLoading() - before} images loading after the mount`;
	await laidOutUntil(vh, (): boolean => heard.length > 0);
	assert heard.length === 1 && heard[0].includes(`Image source "${MISSING}" did not load`), heard.join(" | ");
	assert imagesLoading() === before, `${imagesLoading() - before} still loading after the layout reported it`;
	dispose();
}

test "an Image whose file cannot be read and that has no onError keeps its empty box, and the window goes on" {
	const vh = createVoidHost();
	const before = imagesLoading();
	const [width, setWidth] = createSignal<number>(100);
	const dispose = render(element(<View style={{ flexDirection: "row", alignItems: "flex-start" }}>
		<Image source={{ uri: MISSING }} style={{ width: width(), height: 100 }} />
		<View style={{ width: 10, height: 10 }} />
	</View>), vh.host, vh.root as HostNode);
	await laidOutUntil(vh, (): boolean => imagesLoading() === before);
	flush((): void => { setWidth(60); });
	vh.layout(200.0, 200.0, 1.0);
	const beside = vh.describe(vh.tree.childrenOf(vh.tree.childrenOf(vh.root as VoidNode)[0])[1]);
	assert beside.x === 60, `the next layout still runs: ${beside.x}`;
	dispose();
}

test "a new source leaves the image before it on screen until it arrives, and the Images of one file share its texture" {
	const vh = createVoidHost();
	const [source, setSource] = createSignal<string>(GREEN);
	const loads: string[] = [];
	const dispose = render(element(<>
		<Image source={{ uri: source() }} style={{ width: 100, height: 100 }} onLoad={(e: NeonEvent): void => { loads.push(source()); }} />
		<Image source={{ uri: GREEN }} style={{ width: 100, height: 100 }} />
	</>), vh.host, vh.root as HostNode);
	assert urlShown(vh) === "nothing" && loads.length === 0, urlShown(vh);
	await laidOutUntil(vh, (): boolean => loads.length > 0);
	assert urlShown(vh) === GREEN, urlShown(vh);
	const twins = vh.tree.childrenOf(vh.root as VoidNode).map((n: VoidNode): ImageTexture => n.image as ImageTexture);
	const green = twins[0].entry;
	assert green === twins[1].entry && twins[0].texture === twins[1].texture, "two Images of one file at one size hold two textures";
	setSource(TILE);
	flush();
	assert urlShown(vh) === GREEN && loads.length === 1, "the first image stays while the second loads: " + urlShown(vh);
	await laidOutUntil(vh, (): boolean => loads.length > 1);
	assert urlShown(vh) === TILE && loads.join(",") === `${GREEN},${TILE}`, `${urlShown(vh)} after ${loads.join(",")}`;
	const shownTile = (vh.tree.childrenOf(vh.root as VoidNode)[0].image as ImageTexture).entry;
	dispose();
	assert green.holders === 0 && shownTile.holders === 0, `${green.holders} and ${shownTile.holders} holds left`;
}

test "a host that closes lets go of the pictures it shows and awaits, and one that comes later finds nothing to draw on" {
	const vh = createVoidHost();
	const before = imagesLoading();
	const heard: string[] = [];
	const [late, setLate] = createSignal<string>(GREEN);
	const onLoad = (e: NeonEvent): void => { heard.push("shown"); };
	// A size no other test asks for, so neither file is in the cache.
	const size: Style = { width: 37, height: 37 };
	render(element(<>
		<Image source={{ uri: GREEN }} style={size} onLoad={onLoad} />
		<Image source={{ uri: late() }} style={size} onLoad={onLoad} />
	</>), vh.host, vh.root as HostNode);
	await laidOutUntil(vh, (): boolean => heard.length === 2);
	setLate(TILE);
	flush();
	vh.layout(200.0, 200.0, 1.0);
	const [first, second] = vh.tree.childrenOf(vh.root as VoidNode);
	assert first.image !== null && second.awaitedImage !== null, "one picture is shown and one is on its way";
	const shown = (first.image as ImageTexture).entry;
	const awaited = (second.awaitedImage as ImageTexture).entry;
	assert shown.holders > 0 && awaited.holders > 0, `held ${shown.holders} and ${awaited.holders} times`;
	vh.close();
	assert shown.holders === 0 && awaited.holders === 0, `${shown.holders} and ${awaited.holders} holds left`;
	assert imagesLoading() === before, `${imagesLoading() - before} images still count as loading`;
	await sleepAsync(60);
	assert second.image === null, "the late picture was shown on a closed scene";
}

test "an Image removed while its file loads says nothing and holds nothing" {
	const vh = createVoidHost();
	const heard: string[] = [];
	const before = imagesLoading();
	const dispose = render(element(<Image source={{ uri: "tests/device/assets/removed.png" }} style={{ width: 100, height: 100 }}
		onError={(e: NeonEvent): void => { heard.push(e.value); }} />), vh.host, vh.root as HostNode);
	dispose();
	assert imagesLoading() === before && holdersOf("tests/device/assets/removed.png") === 0, `${imagesLoading() - before} loading, held ${holdersOf("tests/device/assets/removed.png")} times`;
	await sleepAsync(40);
	vh.layout(200.0, 200.0, 1.0);
	assert heard.length === 0, heard.join(" | ");
}

test "a remote Image source in a Void area is refused by name" {
	const vh = createVoidHost();
	const message = refusal((): void => {
		render(element(<Image source={{ uri: "https://example.com/a.png" }} />), vh.host, vh.root as HostNode);
	});
	assert message === `void host: Image source "https://example.com/a.png" is a remote URI, and a Void area loads only files; give a path`, message;
}

test "a resizeMode outside React Native's set, a blur and a source on a View are refused by name" {
	const vh = createVoidHost();
	const image = vh.host.createElement("image");
	assert refusal((): void => { setAttr(vh.host, image, "resizeMode", "fill"); }) ===
		`void host: Image resizeMode "fill" is not cover, contain, stretch, center or repeat`;
	assert refusal((): void => { setAttr(vh.host, image, "blurRadius", "4"); }) ===
		"void host: Image blurRadius 4 is not drawn in a Void area";
	const view = vh.host.createElement("view");
	assert refusal((): void => { setAttr(vh.host, view, "source", "a.png"); }) ===
		"void host: source belongs on an Image, not a <view>";
}

test "a picture already loaded that takes a failed one's place says its onLoad too" {
	const ready = loadImage(GREEN);
	await ready.loaded;
	const vh = createVoidHost();
	const before = imagesLoading();
	const [source, setSource] = createSignal(MISSING);
	const loaded: string[] = [];
	const dispose = render(element(<Image source={{ uri: source() }} style={{ width: 100, height: 100 }}
		onError={(e: NeonEvent): void => { setSource(GREEN); }} onLoad={(e: NeonEvent): void => { loaded.push(source()); }} />), vh.host, vh.root as HostNode);
	await laidOutUntil(vh, (): boolean => loaded.length > 0);
	assert loaded.join(",") === GREEN && imagesLoading() === before, `heard ${loaded.length}, ${imagesLoading() - before} still loading`;
	dispose();
	ready.releaseImage();
	imageCache().clearIdle();
}

test "a memory warning frees the images nothing shows, and leaves the shown ones" {
	const vh = createVoidHost();
	const dispose = render(element(<Image source={{ uri: GREEN }} style={{ width: 100, height: 100 }} />), vh.host, vh.root as HostNode);
	await laidOutUntil(vh, (): boolean => imagesLoading() === 0);
	const spare = loadImage(TILE);
	await spare.loaded;
	spare.releaseImage();
	assert imageCache().peek(TILE) !== null, "an image let go stays for a later one";
	memoryWarnings.emit("active");
	assert imageCache().peek(TILE) === null, "the idle image outlived the warning";
	const shown = vh.tree.childrenOf(vh.root as VoidNode)[0].image;
	assert shown !== null && shown.entry.holders > 0 && imageCache().peek(shown.entry.url) !== null, "the shown image went";
	dispose();
}

test "an Image names its file through the assetUrlScope it mounts under, as useTexture does" {
	const vh = createVoidHost();
	const asked: string[] = [];
	const urls: AssetUrl = (path: string): string => {
		asked.push(path);
		throw new Error("the scope refuses it");
	};
	const heard: string[] = [];
	const dispose = render(assetUrlScope.provider({ value: accessor((): AssetUrl => urls), children: element(
		<Image source={{ uri: MISSING }} style={{ width: 100, height: 100 }}
			onError={(e: NeonEvent): void => { heard.push(e.value); }} />
	) }), vh.host, vh.root as HostNode);
	vh.layout(200.0, 200.0, 1.0);
	assert asked.join(",") === MISSING, asked.join(",");
	assert heard.length === 1 && heard[0].includes("the scope refuses it"), heard.join(" | ");
	dispose();
}

function decoded(vh: VoidHost, at: int32): string {
	const image = vh.tree.childrenOf(vh.root as VoidNode)[at].image;
	return image === null ? "nothing" : `${image.entry.width}x${image.entry.height}`;
}

test "an Image is decoded at the size of its box on the screen, and one with no size or stretched is decoded whole" {
	const vh = createVoidHost();
	let loaded = 0;
	const heard = (e: NeonEvent): void => { loaded += 1; };
	const dispose = render(element(<>
		<Image source={{ uri: GREEN }} style={{ width: 4, height: 2 }} onLoad={heard} />
		<Image source={{ uri: GREEN }} resizeMode="contain" style={{ width: 4, height: 2 }} onLoad={heard} />
		<Image source={{ uri: TILE }} resizeMode="stretch" style={{ width: 4, height: 2 }} onLoad={heard} />
		<Image source={{ uri: TILE }} style={{ width: 0, height: 0 }} onLoad={heard} />
	</>), vh.host, vh.root as HostNode);
	await laidOutUntil(vh, (): boolean => loaded === 4);
	const said = [0, 1, 2, 3].map((i: int32): string => decoded(vh, i)).join(" ");
	assert loaded === 4 && said === "4x4 2x2 8x8 8x8", `${loaded} loaded: ${said}`;
	dispose();

	const dense = createVoidHost();
	loaded = 0;
	const drop = render(element(<Image source={{ uri: GREEN }} style={{ width: 3, height: 3 }} onLoad={heard} />), dense.host, dense.root as HostNode);
	for (let turn = 0; turn < 400 && loaded === 0; turn += 1) {
		await sleepAsync(5);
		dense.layout(200.0, 200.0, 2.0);
	}
	assert decoded(dense, 0) === "6x6", "two pixels to a point: " + decoded(dense, 0);
	drop();
}

test "an Image whose box outgrows its picture gets a larger one, keeps the first until then, and says onLoad once" {
	const vh = createVoidHost();
	const [side, setSide] = createSignal<number>(4);
	let loaded = 0;
	const dispose = render(element(
		<Image source={{ uri: GREEN }} style={{ width: side(), height: side() }} onLoad={(e: NeonEvent): void => { loaded += 1; }} />
	), vh.host, vh.root as HostNode);
	await laidOutUntil(vh, (): boolean => loaded === 1);
	assert decoded(vh, 0) === "4x4", decoded(vh, 0);
	setSide(6);
	flush();
	vh.layout(200.0, 200.0, 1.0);
	assert decoded(vh, 0) === "4x4" || decoded(vh, 0) === "6x6", "never blank between the two: " + decoded(vh, 0);
	await laidOutUntil(vh, (): boolean => decoded(vh, 0) === "6x6");
	assert decoded(vh, 0) === "6x6", decoded(vh, 0);
	setSide(7);
	flush();
	vh.layout(200.0, 200.0, 1.0);
	assert decoded(vh, 0) === "6x6" && imagesLoading() === 0, `a box a little larger keeps its picture: ${decoded(vh, 0)}, ${imagesLoading()} loading`;
	assert loaded === 1, `onLoad ran ${loaded} times`;
	dispose();
}

test "a whole picture that is already loaded serves an Image of any size as it mounts" {
	const whole = loadImage(GREEN);
	await whole.loaded;
	const vh = createVoidHost();
	const dispose = render(element(<Image source={{ uri: GREEN }} style={{ width: 4, height: 4 }} />), vh.host, vh.root as HostNode);
	assert decoded(vh, 0) === "8x8", decoded(vh, 0);
	dispose();
	whole.releaseImage();
}
