import { MeshMaterial } from "./material";
import { Accessor, untrack } from "../../core/signal";
import { runWithOwner } from "../../core/owner";
import { createRenderEffect } from "../../core/effect";
import { createMemo } from "../../core/memo";
import { Cleanup, NotReadyError } from "../../core/types";
import { onCleanup } from "../../core/cleanup";
import { Show } from "../../macros/ui/flow";
import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import { MeshData } from "../../../../void/src/void3d/meshData";
import { MeshId, MaterialId, addMeshData, releaseMesh } from "../../../../void/src/void3d/draw";
import { Material, Phase, ShadowCasting, UniformBlock, withShadows } from "../../../../void/src/void3d/material";
import { Program } from "../../../../void/src/void3d/gpu3d";
import { RenderState } from "../../../../void/src/gpu/state";
import { NodeId3D, addMeshNode, setMeshOf, setMaterialOf, remove } from "../../../../void/src/void3d/scene";
import { PointerProps, bindPointer } from "./pointer";
import { NodeProps, NodeScope, SceneState, SharedGeometry, mountOwned, requireScene, localOf, bindNode, mountNodeChildren, defaultMaterialOf, whiteMaterialBlock, addUniformMaterial, valueOr } from "./core";

export interface MeshProps extends PointerProps {
	geometry?: Accessor<MeshData> | null;
	mesh?: Accessor<MeshId> | null;
	material?: MeshMaterial | null;
	castShadow?: Accessor<boolean> | null;
	receiveShadow?: Accessor<boolean> | null;
}

function shadowMaterialOf(state: SceneState, cast: boolean, receive: boolean): MaterialId {
	if (!cast && !receive) { return defaultMaterialOf(state); }
	const slot = (cast ? 2 : 0) + (receive ? 1 : 0);
	const existing = state.shadowMaterials[slot];
	if (existing !== null) { return existing; }
	const made = addUniformMaterial(state.handle.context, "Mesh", whiteMaterialBlock(), (block: UniformBlock): Material => ({
		...Material.plain(Program.Lit, RenderState.defaults(), Phase.Opaque).withShadows(cast ? ShadowCasting.On : ShadowCasting.Off, receive),
		uniforms: block,
	}));
	state.shadowMaterials[slot] = made;
	return made;
}

export function acquireGeometry(state: SceneState, data: MeshData): SharedGeometry {
	const context = state.handle.context;
	for (const entry of state.geometries) {
		const at = entry.mesh.index;
		if (context.meshData[at].vertices.length === data.vertices.length
			&& context.meshData[at].bounds == data.bounds && context.meshData[at] == data) {
			entry.users += 1;
			return entry;
		}
	}
	const uploaded = addMeshData(context, data);
	if (!uploaded.ok) { throw new Error("Mesh: addMeshData failed: " + uploaded.error.toString()); }
	const entry: SharedGeometry = { mesh: uploaded.value, users: 1 };
	state.geometries.push(entry);
	return entry;
}

export function releaseGeometry(state: SceneState, entry: SharedGeometry): void {
	entry.users -= 1;
	if (entry.users > 0) { return; }
	const last = state.geometries.length - 1;
	for (let i = 0; i <= last; i++) {
		if (state.geometries[i] === entry) {
			state.geometries[i] = state.geometries[last];
			state.geometries.pop();
			break;
		}
	}
	const released = releaseMesh(state.handle.context, entry.mesh);
	if (!released.ok) { throw new Error("Mesh: releaseMesh failed: " + released.error.toString()); }
}

interface Geometry {
	data: Accessor<MeshData>;
	reads: () => int32;
}

// The geometry prop, worked out once for each change of what it reads.
function geometryOf(read: () => MeshData): Geometry {
	let reads: int32 = 0;
	const data = createMemo<MeshData>((prev: MeshData | null): MeshData => { reads += 1; return read(); }, { equals: false });
	return { data, reads: (): int32 => reads };
}

// Asked with no owner: a read of a pending value under one makes the computation around it depend on that value.
function readyNow(read: Accessor<boolean>): boolean {
	try { return runWithOwner(null, (): boolean => read()); } catch (error) {
		if (error instanceof NotReadyError) { return false; }
		throw error;
	}
}

export function Mesh(props: MeshProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = requireScene("Mesh");
		if ((props.geometry === null) === (props.mesh === null)) { throw new Error("Mesh: provide exactly one geometry (MeshData) or mesh (MeshId)"); }
		if ((props.castShadow !== null || props.receiveShadow !== null) && props.material !== null) {
			throw new Error("Mesh: castShadow and receiveShadow need the default material; an app material sets its own with Material.withShadows until Void has per-node shadow flags");
		}
		mountOwned((): void => {
			const geometry = props.geometry === null ? null : geometryOf(props.geometry as () => MeshData);
			const node = meshNode(scope, props, geometry);
			const arrived = createMemo<boolean>((prev: boolean | null): boolean => {
				if (geometry !== null) { (geometry as Geometry).data(); } else { (props.mesh as () => MeshId)(); }
				if (props.material !== null) { (props.material as () => MaterialId)(); }
				return true;
			});
			// What is still loading is read again where a Loading above can wait for it, as Gltf waits for its data.
			if (readyNow(arrived)) { node(host, parent, before); } else { Show({ when: arrived, children: node })(host, parent, before); }
		});
	};
}

function meshNode(scope: NodeScope, props: MeshProps, geometry: Geometry | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const shadowFlags = props.castShadow !== null || props.receiveShadow !== null;
		mountOwned((): void => {
			const scene = scope.state.handle.scene;
			const local = localOf(props);
			const state = scope.state;
			let selected = props.material === null ? defaultMaterialOf(state) : untrack(props.material as () => MaterialId);
			// The node is added here and not in an effect, whose write waits while a boundary above shows its fallback.
			let placed: NodeId3D | null = null;
			onCleanup((): void => {
				if (placed !== null && scene.isLive(placed)) {
					const removed = remove(scene, placed);
					state.invalidate();
				}
				placed = null;
			});
			const place = (mesh: MeshId): NodeId3D => {
				const added = addMeshNode(scene, null, local, mesh, selected);
				if (!added.ok) { throw new Error("Mesh: addMeshNode failed: " + added.error.toString()); }
				placed = added.value;
				state.invalidate();
				return added.value;
			};
			const show = (node: NodeId3D, mesh: MeshId): void => {
				const changed = setMeshOf(scene, node, mesh);
				if (!changed.ok) { throw new Error("Mesh: setMeshOf failed: " + changed.error.toString()); }
				state.invalidate();
			};
			let mounted: NodeId3D;
			if (geometry !== null) {
				const { data, reads } = geometry as Geometry;
				let held = acquireGeometry(state, untrack(data));
				let shown = reads();
				onCleanup((): void => { releaseGeometry(state, held); });
				mounted = place(held.mesh);
				createRenderEffect<MeshData>(
					(prev: MeshData | null): MeshData => data(),
					(value: MeshData, prev: MeshData | null): Cleanup | null => {
						if (reads() === shown) { return null; }
						const next = acquireGeometry(state, value);
						try {
							if (next.mesh !== held.mesh) { show(mounted, next.mesh); }
						} catch (error) {
							releaseGeometry(state, next);
							throw error;
						}
						const previous = held;
						held = next;
						shown = reads();
						releaseGeometry(state, previous);
						return null;
					},
				);
			} else {
				let shown = untrack(props.mesh as () => MeshId);
				mounted = place(shown);
				createRenderEffect<MeshId>(
					(prev: MeshId | null): MeshId => (props.mesh as () => MeshId)(),
					(value: MeshId, prev: MeshId | null): Cleanup | null => {
						if (value === shown) { return null; }
						show(mounted, value);
						shown = value;
						return null;
					},
				);
			}
			if (props.material !== null) {
				createRenderEffect<MaterialId>(
					(prev: MaterialId | null): MaterialId => (props.material as () => MaterialId)(),
					(value: MaterialId, prev: MaterialId | null): Cleanup | null => {
						if (value !== selected) {
							const changed = setMaterialOf(scene, mounted, value);
							if (!changed.ok) {
								throw new Error("Mesh: setMaterialOf failed: " + changed.error.toString());
							}
							selected = value;
							state.invalidate();
						}
						return null;
					},
				);
			}
			if (shadowFlags) {
				let shadowed: MaterialId | null = null;
				createRenderEffect<[boolean, boolean]>(
					(prev: [boolean, boolean] | null): [boolean, boolean] => [
						valueOr<boolean>(props.castShadow, false),
						valueOr<boolean>(props.receiveShadow, false),
					],
					(value: [boolean, boolean], prev: [boolean, boolean] | null): Cleanup | null => {
						const next = shadowMaterialOf(scope.state, value[0], value[1]);
						if (shadowed === null || next !== shadowed) {
							const changed = setMaterialOf(scene, mounted, next);
							if (!changed.ok) { throw new Error("Mesh: setMaterialOf failed: " + changed.error.toString()); }
							shadowed = next;
							scope.state.invalidate();
						}
						return null;
					},
				);
			}
			bindNode(scope.state, mounted, props, local);
			bindPointer(scope.state, mounted, props);
			mountNodeChildren(scope, mounted, props, host, parent, before);
		});
	};
}
