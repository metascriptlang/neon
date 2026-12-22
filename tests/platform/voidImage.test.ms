import { element } from "../../src/macros/ui/element";
import { HostNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { NeonEvent } from "../../src/render/event";
import { View } from "../../src/components/primitives";
import { Image } from "../../src/components/image";
import { createVoidHost, sharedImageCount, VoidHost, VoidNode } from "../../src/platform/void/host";
import { imagesLoading } from "../../src/render/imageLoads";
import { accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { AssetUrl, assetUrlScope } from "../../src/render/assetScope";
import { sleepAsync } from "std/core/promise";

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
	return image === null ? "nothing" : image.url;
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

test "an Image whose file cannot be read and that has no onError fails a layout by name" {
	const vh = createVoidHost();
	const dispose = render(element(<Image source={{ uri: MISSING }} style={{ width: 100, height: 100 }} />), vh.host, vh.root as HostNode);
	let message = "none";
	for (let turn = 0; turn < 400 && message === "none"; turn += 1) {
		await sleepAsync(5);
		message = refusal((): void => { vh.layout(200.0, 200.0, 1.0); });
	}
	assert message.includes(`Image source "${MISSING}" did not load`), message;
	dispose();
}

test "a new source leaves the image before it on screen until it arrives, and the Images of one file share its texture" {
	const vh = createVoidHost();
	const [source, setSource] = createSignal<string>(GREEN);
	const loads: string[] = [];
	const held = sharedImageCount();
	const dispose = render(element(<>
		<Image source={{ uri: source() }} style={{ width: 100, height: 100 }} onLoad={(e: NeonEvent): void => { loads.push(source()); }} />
		<Image source={{ uri: GREEN }} style={{ width: 100, height: 100 }} />
	</>), vh.host, vh.root as HostNode);
	assert urlShown(vh) === "nothing" && sharedImageCount() === held + 1, `${urlShown(vh)}, ${sharedImageCount() - held} textures`;
	await laidOutUntil(vh, (): boolean => loads.length > 0);
	assert urlShown(vh) === GREEN, urlShown(vh);
	setSource(TILE);
	flush();
	assert urlShown(vh) === GREEN && loads.length === 1, "the first image stays while the second loads: " + urlShown(vh);
	await laidOutUntil(vh, (): boolean => loads.length > 1);
	assert urlShown(vh) === TILE && loads.join(",") === `${GREEN},${TILE}`, `${urlShown(vh)} after ${loads.join(",")}`;
	dispose();
	assert sharedImageCount() === held, `${sharedImageCount() - held} textures left`;
}

test "an Image removed while its file loads says nothing and holds nothing" {
	const vh = createVoidHost();
	const heard: string[] = [];
	const before = imagesLoading();
	const held = sharedImageCount();
	const dispose = render(element(<Image source={{ uri: "tests/device/assets/removed.png" }} style={{ width: 100, height: 100 }}
		onError={(e: NeonEvent): void => { heard.push(e.value); }} />), vh.host, vh.root as HostNode);
	dispose();
	assert imagesLoading() === before && sharedImageCount() === held, `${imagesLoading() - before} loading, ${sharedImageCount() - held} textures`;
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
	assert refusal((): void => { vh.host.setAttr(image, "resizeMode", "fill"); }) ===
		`void host: Image resizeMode "fill" is not cover, contain, stretch, center or repeat`;
	assert refusal((): void => { vh.host.setAttr(image, "blurRadius", "4"); }) ===
		"void host: Image blurRadius 4 is not drawn in a Void area";
	const view = vh.host.createElement("view");
	assert refusal((): void => { vh.host.setAttr(view, "source", "a.png"); }) ===
		"void host: source belongs on an Image, not a <view>";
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
