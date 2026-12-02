import { accessor } from "../../src/core/signal";
import { createRoot } from "../../src/core/owner";
import { Dispose } from "../../src/core/types";
import { element } from "../../src/macros/ui/element";
import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { NeonNode, Host } from "../../src/render/hostTypes";
import { Void } from "../../src/components/primitives";
import { Scene3D, useTexture, useGltf, assetScope, AssetRead } from "../../src/components/scene3d";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { GltfData } from "../../../void/src/void3d/gltf";

const GLB = "../void/tests/fixtures/gltf/texturedScene.glb";

function reading(seen: string[]): AssetRead {
	return (path: string): Vec<uint8> => {
		seen.push(path);
		return readFileBytes(path);
	};
}

function mountError(body: () => void): string {
	try { body(); } catch (error) { return error.message; }
	return "";
}

test "useTexture names the path of a file that does not decode, before it uploads anything" {
	const seen: string[] = [];
	const message = mountError((): void => {
		const Probe: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => { useTexture(GLB); };
		render(element(<Void><Scene3D>
			{assetScope.provider({ value: accessor((): AssetRead => reading(seen)), children: Probe })}
		</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	});
	assert message.startsWith(`useTexture: cannot decode ${GLB}`), message;
	assert seen.length === 1 && seen[0] === GLB, seen.join(",");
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
