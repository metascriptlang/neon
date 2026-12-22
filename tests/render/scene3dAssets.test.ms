import { Accessor, accessor } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { sleepAsync } from "std/core/promise";
import { Loading, Errored } from "../../src/macros/ui/flow";
import { loadImage, releaseImage } from "../../../void/src/assets/imageLoad";
import { createRoot } from "../../src/core/owner";
import { Dispose } from "../../src/core/types";
import { element } from "../../src/macros/ui/element";
import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { NeonNode, Host } from "../../src/render/hostTypes";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Group, useTexture, useGltf, assetScope, assetUrlScope, AssetRead, AssetUrl } from "../../src/components/scene3d";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { GltfData } from "../../../void/src/void3d/gltf";
import { findByName, nodeIdAt } from "../../../void/src/void3d/scene";
import { isTexture } from "../../../void/src/void3d/texture";

const GLB = "../void/tests/fixtures/gltf/texturedScene.glb";

function reading(seen: string[]): AssetRead {
	return (path: string): Buffer => {
		seen.push(path);
		return readFileBytes(path);
	};
}

const TILE = "examples/windowsNative/tile.png";

function scene(children: NeonNode): Mounted {
	let handle: Scene3DHandle = null as unknown as Scene3DHandle;
	const cleanup = render(element(<Void><Scene3D ref={(value: Scene3DHandle): void => { handle = value; }}>{children}</Scene3D></Void>),
		mockHost(), mockNode("root") as unknown as HostNode);
	flush();
	return { handle, cleanup };
}

interface Mounted {
	handle: Scene3DHandle;
	cleanup: Dispose;
}

function has(m: Mounted, name: string): boolean {
	return m.handle.scene.findByName(m.handle.scene.nodeIdAt(m.handle.scene.root), name).ok;
}

async function settled(url: string): Promise<void> {
	const entry = loadImage(url);
	try { await entry.loaded; } catch (error) {}
	entry.releaseImage();
	await sleepAsync(1);
	flush();
}

test "useTexture reads its file by the URL its scope names, mounts at once, and the Loading above waits for the image" {
	const asked: string[] = [];
	const urls: AssetUrl = (path: string): string => { asked.push(path); return TILE; };
	const Tiled: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		const texture = useTexture("tile");
		assert texture().isTexture(), "the texture is there at once";
		element(<Group name={"tiled"} />)(host, parent, before);
	};
	const within = (child: NeonNode): NeonNode => assetUrlScope.provider({ value: accessor((): AssetUrl => urls), children: child });
	const waiting = scene(within(Loading({ fallback: element(<Group name={"fallback"} />), children: Tiled })));
	const bare = scene(within(Tiled));
	assert has(waiting, "fallback") && !has(waiting, "tiled"), "the fallback shows while the image loads";
	assert has(bare, "tiled"), "without a Loading the scene mounts at once";
	assert asked.join(",") === "tile,tile", asked.join(",");
	await settled(TILE);
	assert !has(waiting, "fallback") && has(waiting, "tiled"), "the content shows once the image arrived";
	waiting.cleanup();
	bare.cleanup();
}

test "useTexture of a file that does not decode reaches the Errored above it, naming the path" {
	let said = "";
	const Probe: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => { useTexture(GLB); };
	const m = scene(Errored({
		fallback: (error: Accessor<Error>, reset: () => void): NeonNode => { said = error().message; return element(<Group name={"failed"} />); },
		children: Probe,
	}));
	await settled(GLB);
	assert has(m, "failed") && said.startsWith(`useTexture: ${GLB}: `), said;
	m.cleanup();
}

test "useGltf reads its file through the asset scope it mounts under" {
	const seen: string[] = [];
	const loaded: GltfData[] = [];
	const Probe: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => { loaded.push(useGltf(GLB)); };
	createRoot((dispose: Dispose): void => {
		assetScope.provider({ value: accessor((): AssetRead => reading(seen)), children: Probe })(
			mockHost(), mockNode("root") as unknown as HostNode, null,
		);
		dispose();
	});
	assert seen.length === 1 && seen[0] === GLB, seen.join(",");
	assert loaded.length === 1 && loaded[0].nodes.length > 0, "the glTF parsed into nodes";
}
