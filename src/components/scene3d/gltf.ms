import { Accessor, accessor, createSignal } from "../../core/signal";
import { createContext } from "../../render/context";
import { createRenderEffect } from "../../core/effect";
import { Show } from "../../macros/ui/flow";
import { Cleanup } from "../../core/types";
import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import {
	Scene3D as VoidScene3D, NodeId3D, NO_NODE_ID, Transform3D, SceneMorph, addGroup, remove, insertBefore, findByName,
	setMorphWeights, setLocal, setCastShadows, setReceiveShadows, setRenderOrder, NodeKind,
} from "../../../../void/src/void3d/scene";
import { GltfNodeEdit } from "./gltfEdit";
import { GltfData, GltfDiagnostic, describe, validateGltfGraph } from "../../../../void/src/void3d/gltf";
import {
	GltfAssets, GltfMaterialSetup, GltfSceneError, addGltfAssets, addGltfBoundNodes, closeGltfAssets,
} from "../../../../void/src/void3d/gltfScene";
import { RenderState } from "../../../../void/src/gpu/state";
import { PointerProps, bindPointer } from "./pointer";
import { mountOwned, requireScene, localOf, bindNode, ownNode, mountNodeChildren, whiteMaterialBlock } from "./core";

// The imported subtree of one Gltf; `root` changes on every reload, so a reader inside an effect follows it.
export interface GltfGraph {
	root: Accessor<NodeId3D>;
	find: (name: string) => NodeId3D | null;
	morph: (name: string) => GltfMorph;
}

// The morph targets of one named node of a Gltf; it follows the node across reloads.
export interface GltfMorph {
	targets: () => int32;
	setWeights: (weights: number[]) => void;
}

export interface GltfProps extends PointerProps {
	data: Accessor<GltfData>;
	setup?: Accessor<GltfMaterialSetup> | null;
	assets?: Accessor<GltfAssets> | null;
	graph?: ((graph: GltfGraph) => void) | null;
	nodes?: Accessor<GltfNodeEdit[]> | null;
}

export interface GltfMount {
	data: GltfData;
	root: NodeId3D;
	nodes: Vec<NodeId3D>;
	morphs: Vec<SceneMorph | null>;
}

export interface GltfScope {
	mount: Accessor<GltfMount | null>;
}

export const gltfScope = createContext<GltfScope | null>(null);

export function gltfData(loaded: Result<GltfData, GltfDiagnostic>): GltfData {
	if (!loaded.ok) { throw new Error("Gltf: " + loaded.error.describe()); }
	return loaded.value;
}

function sceneFailure(call: string, error: GltfSceneError, data: GltfData): Error {
	let detail = error.toString();
	if (error === GltfSceneError.InvalidData) {
		const graph = validateGltfGraph(data);
		if (!graph.ok) { detail = detail + " (" + graph.error.toString() + ")"; }
	}
	return new Error("Gltf: " + call + " failed: " + detail);
}

function mountGraph(scene: VoidScene3D, parent: NodeId3D, data: GltfData, assets: GltfAssets): GltfMount {
	const staging = addGroup(scene, parent, Transform3D.identity());
	const mounted = addGltfBoundNodes(scene, staging, data, assets.bindings);
	if (!mounted.ok) {
		remove(scene, staging);
		throw sceneFailure("addGltfBoundNodes", mounted.error, data);
	}
	return { data: data, root: staging, nodes: mounted.value.nodes, morphs: mounted.value.morphs };
}

function ownedGraph(scene: VoidScene3D, parent: NodeId3D, data: GltfData, setup: GltfMaterialSetup): GltfMount {
	const added = addGltfAssets(scene.context, data, setup);
	if (!added.ok) { throw sceneFailure("addGltfAssets", added.error, data); }
	try {
		return mountGraph(scene, parent, data, added.value);
	} finally { closeGltfAssets(added.value); }
}

function borrowedGraph(scene: VoidScene3D, parent: NodeId3D, data: GltfData, assets: GltfAssets): GltfMount {
	if (assets.closed) { throw new Error("Gltf: borrowed assets were closed by their owner"); }
	if (assets.context !== scene.context) { throw new Error("Gltf: borrowed assets belong to another Scene3D context"); }
	return mountGraph(scene, parent, data, assets);
}

function morphOf(scene: VoidScene3D, mount: GltfMount | null, name: string): SceneMorph {
	if (mount === null) { throw new Error(`Gltf: morph("${name}") before the graph mounted`); }
	const found = scene.findByName((mount as GltfMount).root, name);
	if (!found.ok) { throw new Error(`Gltf: morph("${name}"): the graph has no node of that name`); }
	const nodes = (mount as GltfMount).nodes;
	for (let i = 0; i < nodes.length; i++) {
		if (nodes[i] != found.value) { continue; }
		const morph = (mount as GltfMount).morphs[i];
		if (morph === null) { throw new Error(`Gltf: morph("${name}"): the node's mesh has no morph targets`); }
		return morph as SceneMorph;
	}
	throw new Error(`Gltf: morph("${name}"): the node is not one the glTF file declares`);
}

function graphMorph(scene: VoidScene3D, mount: Accessor<GltfMount | null>, name: string, invalidate: () => void): GltfMorph {
	let at: GltfMount | null = mount();
	let morph = morphOf(scene, at, name);
	const current = (): SceneMorph => {
		const now = mount();
		if (now !== at) {
			morph = morphOf(scene, now, name);
			at = now;
		}
		return morph;
	};
	return {
		targets: (): int32 => current().geometry.data.targetCount,
		setWeights: (weights: number[]): void => {
			const target = current();
			let values: Vec<float32> = [];
			for (const w of weights) { values.push(w as float32); }
			const published = setMorphWeights(target, values);
			if (!published.ok) {
				throw new Error(`Gltf: morph("${name}").setWeights: ${published.error} (${weights.length} weights for ${target.geometry.data.targetCount} targets)`);
			}
			invalidate();
		},
	};
}

function plainSetup(): GltfMaterialSetup {
	return { pass: RenderState.defaults(), block: whiteMaterialBlock() };
}

class ImportedNode {
	id: NodeId3D;
	local: Transform3D;
	cast: boolean;
	receive: boolean;
	order: int32;

	constructor(id: NodeId3D, local: Transform3D, cast: boolean, receive: boolean, order: int32) {
		this.id = id;
		this.local = local;
		this.cast = cast;
		this.receive = receive;
		this.order = order;
	}
}

function importedNode(scene: VoidScene3D, root: NodeId3D, name: string): ImportedNode {
	const found = scene.findByName(root, name);
	if (!found.ok) { throw new Error(`Gltf nodes: ${name} is not a node of the imported model`); }
	const id = found.value;
	const row = scene.nodes[id.index];
	const mesh = row.kind === NodeKind.Mesh;
	return new ImportedNode(
		id, scene.locals[id.index],
		mesh ? !scene.meshes[row.payload].notShadowCaster : true,
		mesh ? !scene.meshes[row.payload].notShadowReceiver : true,
		row.renderOrder,
	);
}

function applyNode(scene: VoidScene3D, node: ImportedNode, edit: GltfNodeEdit | null): void {
	const local = node.local;
	setLocal(scene, node.id, {
		position: edit?.position ?? local.position,
		rotation: edit?.rotation ?? local.rotation,
		scale: edit?.scale ?? local.scale,
	});
	const cast = edit?.castShadows;
	const receive = edit?.receiveShadows;
	const order = edit?.renderOrder;
	if (scene.nodes[node.id.index].kind !== NodeKind.Mesh) {
		if (cast !== undefined || receive !== undefined) {
			throw new Error(`Gltf nodes: ${scene.nodes[node.id.index].name} is not a mesh, so it neither casts nor receives shadows`);
		}
		if (order !== undefined) {
			throw new Error(`Gltf nodes: ${scene.nodes[node.id.index].name} is not a mesh, so it has no draw to order; a renderOrder is not inherited`);
		}
		return;
	}
	setCastShadows(scene, node.id, cast ?? node.cast);
	setReceiveShadows(scene, node.id, receive ?? node.receive);
	setRenderOrder(scene, node.id, order ?? node.order);
}

function bindNodes(scene: VoidScene3D, root: Accessor<NodeId3D>, nodes: Accessor<GltfNodeEdit[]>, invalidate: () => void): void {
	let touched = new Map<string, ImportedNode>();
	let touchedRoot: NodeId3D = NO_NODE_ID;
	createRenderEffect<[NodeId3D, GltfNodeEdit[]]>(
		(prev: [NodeId3D, GltfNodeEdit[]] | null): [NodeId3D, GltfNodeEdit[]] => [root(), nodes()],
		(value: [NodeId3D, GltfNodeEdit[]], prev: [NodeId3D, GltfNodeEdit[]] | null): Cleanup | null => {
			const [at, edits] = value;
			if (at === NO_NODE_ID) { return null; }
			if (at !== touchedRoot) {
				touched = new Map<string, ImportedNode>();
				touchedRoot = at;
			}
			const named = new Set<string>();
			for (const edit of edits) {
				named.add(edit.name);
				let node = touched.get(edit.name);
				if (node === undefined) {
					node = importedNode(scene, at, edit.name);
					touched.set(edit.name, node as ImportedNode);
				}
				applyNode(scene, node as ImportedNode, edit);
			}
			for (const [name, node] of touched) {
				if (!named.has(name)) {
					applyNode(scene, node, null);
					touched.delete(name);
				}
			}
			invalidate();
			return null;
		},
	);
}

export function Gltf(props: GltfProps): NeonNode {
	const data = props.data;
	return Show({ when: accessor((): boolean => { data(); return true; }), children: loadedGltf(props) });
}

function loadedGltf(props: GltfProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = requireScene("Gltf");
		if (props.setup !== null && props.assets !== null) {
			throw new Error("Gltf: provide setup (Gltf uploads its own assets) or assets (borrowed GltfAssets), not both");
		}
		mountOwned((): void => {
			const scene = scope.state.handle.scene;
			const local = localOf(props);
			const wrapper = addGroup(scene, null, local);
			ownNode(scope.state, wrapper);
			bindNode(scope.state, wrapper, props, local);
			bindPointer(scope.state, wrapper, props);
			const [root, setRoot] = createSignal<NodeId3D>(NO_NODE_ID, { ownedWrite: true });
			let imported: NodeId3D | null = null;
			const [mount, setMount] = createSignal<GltfMount | null>(null, { ownedWrite: true });
			const replace = (instance: GltfMount): void => {
				const next = instance.root;
				const previous = imported;
				if (previous !== null) {
					insertBefore(scene, wrapper, next, previous);
					remove(scene, previous);
				}
				imported = next;
				setRoot(next);
				setMount(instance);
				scope.state.invalidate();
			};
			if (props.assets !== null) {
				const assets = props.assets as () => GltfAssets;
				createRenderEffect<[GltfData, GltfAssets]>(
					(prev: [GltfData, GltfAssets] | null): [GltfData, GltfAssets] => [props.data(), assets()],
					(value: [GltfData, GltfAssets], prev: [GltfData, GltfAssets] | null): Cleanup | null => {
						replace(borrowedGraph(scene, wrapper, value[0], value[1]));
						return null;
					},
				);
			} else {
				const setup = props.setup === null ? plainSetup : props.setup as () => GltfMaterialSetup;
				createRenderEffect<[GltfData, GltfMaterialSetup]>(
					(prev: [GltfData, GltfMaterialSetup] | null): [GltfData, GltfMaterialSetup] => [props.data(), setup()],
					(value: [GltfData, GltfMaterialSetup], prev: [GltfData, GltfMaterialSetup] | null): Cleanup | null => {
						replace(ownedGraph(scene, wrapper, value[0], value[1]));
						return null;
					},
				);
			}
			if (props.graph !== null) {
				(props.graph as (graph: GltfGraph) => void)({
					root: root,
					find: (name: string): NodeId3D | null => {
						const from = root();
						if (!scene.isLive(from)) { return null; }
						const found = scene.findByName(from, name);
						return found.ok ? found.value : null;
					},
					morph: (name: string): GltfMorph => graphMorph(scene, mount, name, scope.state.invalidate),
				});
			}
			if (props.nodes !== null) { bindNodes(scene, root, props.nodes as Accessor<GltfNodeEdit[]>, scope.state.invalidate); }
			const provided: GltfScope = { mount };
			gltfScope.provider({
				value: accessor(() => provided),
				children: (h: Host, p: HostNode, b: HostNode | null): void => {
					mountNodeChildren(scope, wrapper, props, h, p, b);
				},
			})(host, parent, before);
		});
	};
}
