import { accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show, For } from "../../src/macros/ui/flow";
import { Host, HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { NeonNode } from "../../src/render/hostTypes";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Gltf, useTexture, useGltf, assetScope, AssetRead } from "../../src/components/scene3d";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { hasTexture } from "../../../void/src/void3d/draw";
import { TextureId, NO_TEXTURE } from "../../../void/src/void3d/texture";
import { FilterMode } from "../../../void/src/gpu/state";
import { gfxSetup } from "../../../void/src/host/gpu";
import { beginScreenPass } from "../../../void/src/gpu/target";
import { endPass, commit } from "../../../void/src/gpu/door";

@include("../../../void/src/host/bridge.h");
extern function voidRun(w: int32, h: int32, init: () => void, frame: () => void): void;

const TILE = "examples/windowsNative/tile.png";
const GLB = "../void/tests/fixtures/gltf/texturedScene.glb";

let handle: Scene3DHandle = null as unknown as Scene3DHandle;
let cleanup: (() => void) | null = null;
let frames: int32 = 0;
let tile = NO_TEXTURE;
const seen: string[] = [];
const [shown, setShown] = createSignal(true);
const [many, setMany] = createSignal(false);
const SHARERS: number[] = [0, 1, 2, 3, 4];
const shared: TextureId[] = [];
let nearest = NO_TEXTURE;
let baseTextures: int32 = 0;
let tileReads: int32 = 0;

function fail(message: string): void {
	console.log("FAIL scene3dAssets device:", message);
	process.exit(1);
}

const read: AssetRead = (path: string): Vec<uint8> => {
	seen.push(path);
	return readFileBytes(path);
};

const Tile: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => { tile = useTexture(TILE)(); };

const SharedTile: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => { shared.push(useTexture(TILE)()); };
const NearestTile: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
	nearest = useTexture(TILE, { filter: FilterMode.Nearest })();
};

function readsOf(path: string): int32 {
	let n = 0 as int32;
	for (const p of seen) { if (p === path) { n += 1; } }
	return n;
}

const Board: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
	const data = useGltf(GLB);
	element(<Gltf data={data} />)(host, parent, before);
};

function init(): void {
	gfxSetup();
	cleanup = render(element(<Void><Scene3D ref={(value: Scene3DHandle): void => { handle = value; }}>
		{assetScope.provider({ value: accessor((): AssetRead => read), children: element(<>
			{Show({ when: accessor((): boolean => shown()), children: Tile })}
			{Board}
			{Show({ when: accessor((): boolean => many()), children: element(<>
				<For each={SHARERS}>{(i: number): NeonNode => SharedTile}</For>
				{NearestTile}
			</>) })}
		</>) })}
	</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
}

function frame(): void {
	const context = handle.context;
	if (frames === 0) {
		if (seen.join(",") !== `${TILE},${GLB}`) { fail("read order " + seen.join(",")); return; }
		const data = context.textureData[tile.index];
		if (data.width !== 8 || data.height !== 8) { fail(`tile uploaded ${data.width}x${data.height}`); return; }
		if (handle.scene.nodes[handle.scene.root].children.length === 0) { fail("the glTF board mounted no node"); return; }
	}
	if (frames === 1) {
		const held: TextureId = tile;
		setShown(false);
		flush();
		if (!context.hasTexture(held)) { fail("hiding the tile released the scene's texture"); return; }
		tileReads = readsOf(TILE);
		setShown(true);
		flush();
		if (readsOf(TILE) !== tileReads) { fail("showing the tile again read its file again"); return; }
		if (tile != held) { fail("showing the tile again uploaded another texture"); return; }
		baseTextures = context.liveTextures();
		setMany(true);
		flush();
		if (readsOf(TILE) !== tileReads + 1) { fail(`five more users of the shown path and one with its own filter read the file ${readsOf(TILE) - tileReads} times, want 1`); return; }
		if (context.liveTextures() !== baseTextures + 1) { fail(`they added ${context.liveTextures() - baseTextures} textures, want 1`); return; }
		for (const id of shared) { if (id != shared[0]) { fail("users of one path got different textures"); return; } }
		if (shared[0] != tile) { fail("the new users of the path got another texture than the tile's"); return; }
		if (nearest == shared[0]) { fail("a different filter shared the linear texture"); return; }
	}
	if (frames === 2) {
		setMany(false);
		flush();
		setShown(false);
		flush();
		if (context.liveTextures() !== baseTextures + 1) { fail(`the scene keeps ${context.liveTextures() - baseTextures} textures past their users, want 1 beside the tile's`); return; }
	}
	beginScreenPass({ x: 0.02, y: 0.04, z: 0.1, w: 1.0 });
	endPass(); commit();
	frames += 1;
	if (frames === 4) {
		const dispose = cleanup;
		if (dispose !== null) { dispose(); }
		console.log("PASS scene3dAssets device: useTexture uploads the 8x8 tile; users of one path and options share one decode and texture, kept until the scene unmounts and released then; useGltf mounts the board; both read through assetScope");
		process.exit(0);
	}
}

voidRun(320, 240, init, frame);
