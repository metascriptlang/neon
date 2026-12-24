import { Accessor, accessor, createSignal } from "../../src/core/signal";
import { createAsyncMemo } from "../../src/core/memo";
import { Gate, gated, release } from "../core/asyncClock";
import { flush } from "../../src/core/runtime";
import { sleepAsync } from "std/core/promise";
import { Loading, Errored, Show } from "../../src/macros/ui/flow";
import { imageCache, loadImage, releaseImage } from "../../../void/src/assets/imageLoad";
import { Dispose } from "../../src/core/types";
import { element } from "../../src/macros/ui/element";
import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { NeonNode, Host } from "../../src/render/hostTypes";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Group, Mesh, createMaterial, Gltf, GltfGraph, GltfMaterialEdit, GltfMaterialInfo, useTexture, useGltf, gltfMaterials, editGltf, assetUrlScope, AssetUrl } from "../../src/components/scene3d";
import { findByName, nodeIdAt } from "../../../void/src/void3d/scene";
import { TextureId, isTexture } from "../../../void/src/void3d/texture";
import { MeshData, addPlane } from "../../../void/src/void3d/meshData";
import { vec3 } from "../../../void/src/math/math3d";
import { buryDoomed, hasTexture } from "../../../void/src/void3d/draw";
import { contextGeneration } from "../../../void/src/gpu/door";

when (voidDummy) {
	import { doorSetup } from "../../../void/src/gpu/doorGpu.ms";
	doorSetup(null, null, 2, 0, 1);
}

const GLB = "../void/tests/fixtures/gltf/texturedScene.glb";

const EMISSIVE = "tests/render/fixtures/emissive.glb";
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

test "a texture goes with the last component that uses it, and its image stays for the next" {
	const [first, setFirst] = createSignal(true);
	const [second, setSecond] = createSignal(true);
	const used: TextureId[] = [];
	const Tiled: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => { used.push(useTexture(TILE)()); };
	const m = scene(element(<>
		{Show({ when: accessor((): boolean => first()), children: Tiled })}
		{Show({ when: accessor((): boolean => second()), children: Tiled })}
	</>));
	const context = m.handle.context;
	await settled(TILE);
	assert used[0] == used[1], "one image with one sampling is one texture";
	setFirst(false); flush();
	assert context.hasTexture(used[1]), "the other component still draws it";
	setSecond(false); flush();
	assert !context.hasTexture(used[1]), "the scene kept a texture nothing draws";
	const _buried = buryDoomed(context, contextGeneration());
	const kept = imageCache().peek(TILE);
	assert kept !== null && kept.holders === 0, "the next frame lets its image go, and it stays loaded";
	setFirst(true); flush();
	assert context.hasTexture(used[2]) && context.awaitedImages.length === 0, "the next user draws it at once";
	m.cleanup();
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

async function shows(m: Mounted, name: string): Promise<boolean> {
	for (let turn = 0; turn < 400 && !has(m, name); turn += 1) {
		await sleepAsync(5);
		flush();
	}
	return has(m, name);
}

test "a model mounts once it is in, by the URL its scope names, and its siblings do not wait" {
	const asked: string[] = [];
	const urls: AssetUrl = (path: string): string => { asked.push(path); return GLB; };
	const Board: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		const model = useGltf("board");
		element(<><Group name={"beside"} /><Gltf name={"board"} data={model()} /></>)(host, parent, before);
	};
	const m = scene(assetUrlScope.provider({ value: accessor((): AssetUrl => urls), children: Board }));
	assert has(m, "beside"), "the sibling is there before the model";
	assert !has(m, "cube"), "and the model is not";
	assert await shows(m, "cube"), "the model mounted once it was in";
	assert has(m, "beside") && asked.join(",") === "board", asked.join(",");
	m.cleanup();
}

test "a model hands its graph out once it is in, so a frame may ask it for a morph" {
	let graph: GltfGraph | null = null;
	const Board: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		const model = useGltf(GLB, { pbr: true });
		element(<Gltf data={model()} graph={(given: GltfGraph): void => { graph = given; }} />)(host, parent, before);
	};
	const m = scene(Board);
	assert graph === null, "no graph while the model loads";
	assert await shows(m, "cube"), "the model mounted once it was in";
	assert graph !== null, "the graph came with the model";
	let said = "";
	try { (graph as GltfGraph).morph("cube"); } catch (error) { said = error.message; }
	assert said === `Gltf: morph("cube"): the node's mesh has no morph targets`, said;
	m.cleanup();
}

test "edits made from the model's own materials apply once it is in, under a Loading above" {
	const Edited: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		const model = useGltf(EMISSIVE, { pbr: true });
		const strong = (materials: GltfMaterialInfo[]): GltfMaterialEdit[] =>
			materials.map((m: GltfMaterialInfo): GltfMaterialEdit => ({ index: m.index, emissiveStrength: 2 }));
		element(<Gltf name={"edited"} data={editGltf(model(), strong(gltfMaterials(model())))} />)(host, parent, before);
	};
	const m = scene(Loading({ fallback: element(<Group name={"fallback"} />), children: Edited }));
	assert has(m, "fallback") && !has(m, "cube"), "the fallback shows while the model loads";
	assert await shows(m, "cube"), "the edited model mounted";
	assert !has(m, "fallback"), "the fallback left";
	m.cleanup();
}

test "a model that does not load reaches the Errored above it, naming the path" {
	let said = "";
	const Legacy: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		const model = useGltf(EMISSIVE);
		element(<Gltf name={"legacy"} data={model()} />)(host, parent, before);
	};
	const m = scene(Errored({
		fallback: (error: Accessor<Error>, reset: () => void): NeonNode => { said = error().message; return element(<Group name={"failed"} />); },
		children: Legacy,
	}));
	assert await shows(m, "failed"), "the error reached the boundary";
	assert said.startsWith(`useGltf: ${EMISSIVE}: `), said;
	m.cleanup();
}

test "a model whose image is missing still mounts" {
	const Board: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		const model = useGltf("tests/render/fixtures/absentImage.gltf");
		element(<Gltf name={"board"} data={model()} />)(host, parent, before);
	};
	const m = scene(Board);
	assert await shows(m, "cube"), "the model mounted without its image";
	m.cleanup();
}

function square(): MeshData {
	let shape = MeshData.empty();
	const made = addPlane(shape, 1.0, { red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0 });
	if (!made.ok) { throw new Error("square: " + made.error.toString()); }
	return shape;
}

test "an Errored above a Mesh gets the material's refusal, and its reset mounts the Mesh once the material is right" {
	const refs: Scene3DHandle[] = [];
	const caught: string[] = [];
	const [lit, setLit] = createSignal<float32>(0.0);
	let again: (() => void) | null = null;
	const made: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		const paint = createMaterial({ metalness: accessor((): float32 => 0.0), roughness: accessor((): float32 => lit()) });
		element(<Mesh name={"painted"} position={vec3(1.0, 2.0, 3.0)} geometry={square()} material={paint()} />)(host, parent, before);
	};
	const dispose = render(element(<Void><Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
		{Errored({ children: made, fallback: (error: Accessor<Error>, reset: () => void): NeonNode => {
			caught.push(error().message);
			again = reset;
			return element(<Group name={"fallback"} />);
		} })}
	</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	flush();
	const scene = refs[0].scene;
	const top = scene.nodeIdAt(scene.root);
	assert caught.length === 1 && caught[0].includes("createMaterial: roughness 0"), caught.join(" | ");
	assert findByName(scene, top, "fallback").ok && !findByName(scene, top, "painted").ok, "the fallback stands for the refused mesh";
	setLit(0.5); flush();
	(again as () => void)();
	flush();
	const painted = findByName(scene, top, "painted");
	assert painted.ok && !findByName(scene, top, "fallback").ok, "reset mounts the mesh: " + caught.join(" | ");
	if (painted.ok) { assert scene.locals[painted.value.index].position.y === 2.0, "the mesh came back without its place"; }
	dispose();
}

test "a Mesh whose geometry is pending waits behind the Loading above, then mounts at its place" {
	const refs: Scene3DHandle[] = [];
	const gate = new Gate();
	const app: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		const shape = createAsyncMemo((prev: MeshData | null): Promise<MeshData> => gated(gate, square()));
		element(<Void><Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
			{Loading({ fallback: element(<Group name={"fallback"} />), children: element(<Mesh name={"late"} position={vec3(1.0, 2.0, 3.0)} geometry={shape()} />) })}
		</Scene3D></Void>)(host, parent, before);
	};
	const dispose = render(app, mockHost(), mockNode("root") as unknown as HostNode);
	flush();
	const scene = refs[0].scene;
	const top = scene.nodeIdAt(scene.root);
	assert findByName(scene, top, "fallback").ok && !findByName(scene, top, "late").ok, "the fallback shows while the geometry is pending";
	await release(gate);
	flush();
	const late = findByName(scene, top, "late");
	assert late.ok, "the mesh mounts once its geometry is in";
	assert !findByName(scene, top, "fallback").ok, "the fallback leaves as the mesh mounts";
	if (late.ok) { assert scene.locals[late.value.index].position.y === 2.0, "the late mesh lost its place"; }
	dispose();
}
