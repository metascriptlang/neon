import { element } from "../../src/macros/ui/element";
import { HostNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { NeonEvent } from "../../src/render/event";
import { View } from "../../src/components/primitives";
import { Image } from "../../src/components/image";
import { createVoidHost, sharedImageCount } from "../../src/platform/void/host";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { For } from "../../src/macros/ui/flow";
import { NeonNode } from "../../src/render/hostTypes";
import { accessor } from "../../src/core/signal";
import { AssetRead, assetScope } from "../../src/components/scene3d/assets";

const MISSING = "tests/platform/fixtures/missing.png";

function refusal(run: () => void): string {
	try { run(); } catch (error) { return error.message; }
	return "none";
}

test "an Image whose file cannot be read reports it through onError on the next layout" {
	const vh = createVoidHost();
	const heard: string[] = [];
	const dispose = render(element(<View style={{ width: 200, height: 200 }}>
		<Image source={{ uri: MISSING }} style={{ width: 100, height: 100 }}
			onError={(e: NeonEvent): void => { heard.push(e.value); }} />
	</View>), vh.host, vh.root as HostNode);
	assert heard.length === 0, "the error waits for the layout, as RN's onError is asynchronous";
	vh.layout(200.0, 200.0, 1.0);
	assert heard.length === 1 && heard[0].includes(`Image source "${MISSING}" cannot be read`), heard.join(" | ");
	dispose();
}

test "an Image whose file cannot be read and that has no onError fails the layout by name" {
	const vh = createVoidHost();
	render(element(<Image source={{ uri: MISSING }} style={{ width: 100, height: 100 }} />), vh.host, vh.root as HostNode);
	const message = refusal((): void => { vh.layout(200.0, 200.0, 1.0); });
	assert message.includes(`Image source "${MISSING}" cannot be read`), message;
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

test "an Image reads its file through the assetScope it mounts under, as useTexture does" {
	const vh = createVoidHost();
	const asked: string[] = [];
	const read: AssetRead = (path: string): Vec<uint8> => {
		asked.push(path);
		throw new Error("the scope refuses it");
	};
	const heard: string[] = [];
	const dispose = render(assetScope.provider({ value: accessor((): AssetRead => read), children: element(
		<Image source={{ uri: MISSING }} style={{ width: 100, height: 100 }}
			onError={(e: NeonEvent): void => { heard.push(e.value); }} />
	) }), vh.host, vh.root as HostNode);
	vh.layout(200.0, 200.0, 1.0);
	assert asked.join(",") === MISSING, asked.join(",");
	assert heard.length === 1 && heard[0].includes("the scope refuses it"), heard.join(" | ");
	dispose();
}

const GREEN = "tests/device/assets/green.png";

test "Images of one source share one decode and one texture, which the last of them frees" {
	const vh = createVoidHost();
	const asked: string[] = [];
	const read: AssetRead = (path: string): Vec<uint8> => {
		asked.push(path);
		return readFileBytes(path);
	};
	const [shown, setShown] = createSignal<int32>(3);
	const dispose = render(assetScope.provider({ value: accessor((): AssetRead => read), children: element(
		<View>
			{For({ each: accessor((): int32[] => [0, 1, 2].filter((i: int32): boolean => i < shown())), children: (i: int32): NeonNode => element(
				<Image source={{ uri: GREEN }} style={{ width: 10, height: 10 }} />
			) })}
		</View>
	) }), vh.host, vh.root as HostNode);
	vh.layout(200.0, 200.0, 1.0);
	assert asked.length === 1, `three Images of one source read it ${asked.length} times`;
	assert sharedImageCount() === 1, `${sharedImageCount()} textures for one source`;
	setShown(1);
	flush();
	vh.layout(200.0, 200.0, 1.0);
	assert sharedImageCount() === 1, "the texture outlives the Images that went while one still shows it";
	setShown(0);
	flush();
	vh.layout(200.0, 200.0, 1.0);
	assert sharedImageCount() === 0, "the last Image of a source frees its texture";
	dispose();
}
