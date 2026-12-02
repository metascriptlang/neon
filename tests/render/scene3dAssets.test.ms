import { accessor } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { NeonNode, Host } from "../../src/render/hostTypes";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Gltf, useTexture, useGltf, assetScope, AssetRead } from "../../src/components/scene3d";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { TextureId } from "../../../void/src/void3d/texture";
import { releaseTexture } from "../../../void/src/void3d/draw";

const TILE = "examples/windowsNative/tile.png";
const GLB = "../void/tests/fixtures/gltf/texturedScene.glb";

function reading(seen: string[]): AssetRead {
	return (path: string): Vec<uint8> => {
		seen.push(path);
		return readFileBytes(path);
	};
}

function within(read: AssetRead, body: NeonNode): NeonNode {
	return assetScope.provider({ value: accessor((): AssetRead => read), children: body });
}

function mountError(body: () => void): string {
	try { body(); } catch (error) { return error.message; }
	return "";
}

test "useTexture reads its image through the asset scope, uploads it once and releases it with its owner" {
	const seen: string[] = [];
	const ids: TextureId[] = [];
	const refs: Scene3DHandle[] = [];
	const Probe = (): NeonNode => (host: Host, parent: HostNode, before: HostNode | null): void => {
		ids.push(useTexture(TILE)());
	};
	const dispose = render(element(<Void>
		<Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
			{within(reading(seen), Probe())}
		</Scene3D>
	</Void>), mockHost(), mockNode("root") as unknown as HostNode);
	assert seen.length === 1 && seen[0] === TILE, seen.join(",");
	const context = refs[0].context;
	assert ids.length === 1 && context.textureData[ids[0].index].width > 0, "the texture holds the decoded image";
	dispose();
	assert !releaseTexture(context, ids[0]).ok, "unmounting released the texture";
}

test "useTexture names the path of a file that does not decode" {
	const message = mountError((): void => {
		const Probe = (): NeonNode => (host: Host, parent: HostNode, before: HostNode | null): void => { useTexture(GLB); };
		render(element(<Void><Scene3D>{Probe()}</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	});
	assert message.startsWith(`useTexture: cannot decode ${GLB}`), message;
}

test "useGltf reads its file through the asset scope, and Gltf mounts what it loaded" {
	const seen: string[] = [];
	const refs: Scene3DHandle[] = [];
	const Model = (): NeonNode => {
		const data = useGltf(GLB);
		return element(<Gltf data={data} />);
	};
	const Lazy = (): NeonNode => (host: Host, parent: HostNode, before: HostNode | null): void => { Model()(host, parent, before); };
	const dispose = render(element(<Void>
		<Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
			{within(reading(seen), Lazy())}
		</Scene3D>
	</Void>), mockHost(), mockNode("root") as unknown as HostNode);
	const scene = refs[0].scene;
	assert seen.length === 1 && seen[0] === GLB, seen.join(",");
	assert scene.nodes[scene.root].children.length > 0, "the glTF scene mounted under the root";
	dispose();
}
