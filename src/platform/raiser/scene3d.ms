import { ParticleEffect } from "../../../../void/src/particles/asset";
import { AtlasTile } from "../../../../void/src/void3d/billboard";
import { FontWeight, FontStyle } from "../../render/style";
import { GltfLoad, GltfMaterialEdit, GltfMaterialInfo, GltfNodeEdit, packEdits, packNodes, packNodeNames, unpackInfos } from "../../components/scene3d/gltfEdit";
import { Accessor, untrack, accessor, createSignal } from "../../core/signal";
import { createRenderEffect } from "../../core/effect";
import { Cleanup } from "../../core/types";
import { onCleanup } from "../../core/cleanup";
import { createAsyncMemo } from "../../core/memo";
import { sleepAsync } from "std/core/promise";
import { ownLoads } from "../../render/assetHolder";
import { createContext, useContext } from "../../render/context";
import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import { place } from "../../render/reconcile";
import { Show } from "../../macros/ui/flow";
import { VoidSpace, useVoidSpace } from "../../render/voidScope";
import { NeonEvent } from "../../render/event";
import { Vec3, Quat, vec3 } from "../../../../void/src/math/math3d";
import { Ray } from "../../../../void/src/void3d/ray";
import { Vec4 } from "../../../../void/src/math/vec4";
import { MeshData, Uv } from "../../../../void/src/void3d/meshData";
import { Color } from "../../../../void/src/void2d/color";
import { MaterialKind } from "../../../../void/src/void3d/materialKind";
import { MaterialDescription } from "../../../../void/src/void3d/materialDescription";
import { ShadowSamplingKind } from "../../../../void/src/void3d/shadowSamplingKind";
import { NO_TEXTURE, TextureId } from "../../../../void/src/void3d/texture";
import { FilterMode, Wrap } from "../../../../void/src/gpu/state";
import { AppMaterialFamily } from "../../../../void/src/void3d/appMaterial";
import { uniformSize, writeUniform } from "../../../../void/src/shader/uniform";
import { CameraProjection, ProjectionKind } from "../../../../void/src/void3d/camera";
import { GuestScene, openScene, mountScene, closeScene, sendProp, sendText, sendMesh, addEvent3D } from "./guest";
import { PropKind, WireEvent, DESCRIPTION_HEAD, MESH_HAS_UVS, MESH_HAS_TANGENTS, MESH_HAS_UV_B, MESH_HAS_SKIN, MESH_WIDE_INDICES } from "./wire";

export { useFrame } from "../../render/voidClock";

export interface Pointer3DEvent extends NeonEvent {
	point: Vec3;
	distance: float32;
	ray: Ray;
	uv: Uv | null;
}

export interface TransformProps {
	position?: Accessor<Vec3> | null;
	rotation?: Accessor<Quat> | null;
	scale?: Accessor<Vec3> | null;
}

export interface NodeProps extends TransformProps {
	visible?: Accessor<boolean> | null;
	pickable?: Accessor<boolean> | null;
	layers?: Accessor<uint32> | null;
	renderOrder?: Accessor<int32> | null;
	name?: Accessor<string> | null;
	children?: NeonNode | null;
}

export interface PointerProps extends NodeProps {
	onPress?: ((e: Pointer3DEvent) => void) | null;
	onPressIn?: ((e: Pointer3DEvent) => void) | null;
	onPressOut?: ((e: Pointer3DEvent) => void) | null;
	onLongPress?: ((e: Pointer3DEvent) => void) | null;
	onHoverIn?: ((e: Pointer3DEvent) => void) | null;
	onHoverOut?: ((e: Pointer3DEvent) => void) | null;
	onPointerMove?: ((e: Pointer3DEvent) => void) | null;
	onWheel?: ((e: Pointer3DEvent) => void) | null;
}

export interface Scene3DProps {
	ambient?: Accessor<Vec3> | null;
	background?: Accessor<Vec4> | null;
	hdr?: Accessor<boolean> | null;
	exposure?: Accessor<float32> | null;
	outlineBlend?: Accessor<float32> | null;
	renderScale?: Accessor<float32> | null;
	precompile?: Accessor<boolean> | null;
	precompileBudgetMs?: float64 | null;
	onPrecompile?: ((progress: float64) => void) | null;
	children?: NeonNode | null;
}

export interface TextureOptions {
	filter?: FilterMode | null;
	wrap?: Wrap | null;
}

// A guest's useTexture hands back a Void TextureId, as the host's does, so the author's code is one source; its index
// names a row of this table, which the material prop sends to the host's own useTexture.
struct GuestTexture {
	path: string;
	filter: FilterMode;
	wrap: Wrap;
}

const GUEST_TEXTURE_STORE: int32 = 1;
const guestTextures: GuestTexture[] = [];

const NO_GUEST_TEXTURE: GuestTexture = { path: "", filter: FilterMode.Linear, wrap: Wrap.Clamp };

function guestTextureOf(id: TextureId, prop: string): GuestTexture {
	if (id.store === NO_TEXTURE.store && id.index === NO_TEXTURE.index && id.generation === NO_TEXTURE.generation) { return NO_GUEST_TEXTURE; }
	if (id.store !== GUEST_TEXTURE_STORE || id.generation !== 1 || id.index < 0 || id.index >= (guestTextures.length as int32)) {
		throw new Error(`${prop}: the TextureId {${id.store}, ${id.index}, ${id.generation}} is not one this guest's useTexture made`);
	}
	return guestTextures[id.index];
}

export struct GltfRef {
	path: string;
	pbr: boolean;
	edits: GltfMaterialEdit[];
}

const ASK_EVERY_MS = 16;

extern function uiGltfMaterials(path: string, pbr: boolean): number[] from "ui.gltfMaterials";
extern function uiRowsFromTop(): boolean from "ui.rowsFromTop";

export interface MaterialProps {
	// Set by RenderTexture alone, in the material of its handle: the picture the host drew under this number.
	picture?: Accessor<int32> | null;
	unlit?: Accessor<boolean> | null;
	kind?: Accessor<MaterialKind> | null;
	doubleSided?: Accessor<boolean> | null;
	depthTest?: Accessor<boolean> | null;
	castShadow?: Accessor<boolean> | null;
	receiveShadow?: Accessor<boolean> | null;
	texture?: Accessor<TextureId> | null;
	color?: Accessor<Color> | null;
	alphaKill?: Accessor<float32> | null;
	metalness?: Accessor<float32> | null;
	roughness?: Accessor<float32> | null;
	emissive?: Accessor<Color> | null;
	emissiveIntensity?: Accessor<float32> | null;
	description?: Accessor<MaterialDescription> | null;
	appMaterial?: AppSegments | null;
}

// The guest's half of an appMaterial (components/scene3d/material.ms AppSegments): the family as void3d/appMaterial
// declares it under --target=raiser, the block's words and the textures its segments declare, which the host links
// and draws as it draws its own.
export struct AppSegments {
	family: AppMaterialFamily;
	words: () => Vec<float32>;
	textures: Accessor<Vec<TextureId>> | null;
}

export function appSegments<T>(family: AppMaterialFamily, block: Accessor<T>, textures: Accessor<Vec<TextureId>> | null = null): AppSegments {
	return {
		family,
		textures,
		words: (): Vec<float32> => {
			let values: Vec<float32> = [];
			for (let i: int32 = 0; i < uniformSize<T>() / 4; i += 1) { values.push(0.0); }
			const value = block();
			writeUniform<T>(values, 0, value);
			return values;
		},
	};
}

const FIELD = "\u001e";

function appProps(node: HostNode, app: AppSegments | null): void {
	if (app === null) { return; }
	const segments = app as AppSegments;
	const family = segments.family;
	sendText(node, "material.app.name", family.name);
	sendText(node, "material.app.rows", family.rows.join(FIELD));
	sendText(node, "material.app.segments", family.segments.join(FIELD));
	follow<Vec<float32>>(node, "material.app.block", PropKind.List, accessor(segments.words), (words: Vec<float32>): number[] => {
		const out: number[] = [];
		for (const w of words) { out.push(w as number); }
		return out;
	});
	if (segments.textures === null) { return; }
	const read = segments.textures as () => Vec<TextureId>;
	textProp(node, "material.app.textures", accessor((): string => {
		const paths: string[] = [];
		for (const id of read()) { paths.push(guestTextureOf(id, "appMaterial textures").path); }
		return paths.join(FIELD);
	}));
	follow<Vec<TextureId>>(node, "material.app.sampling", PropKind.List, accessor(read), (ids: Vec<TextureId>): number[] => {
		const out: number[] = [];
		for (const id of ids) {
			const row = guestTextureOf(id, "appMaterial textures");
			out.push((row.filter as int32) as number);
			out.push((row.wrap as int32) as number);
		}
		return out;
	});
}

// The guest's half of the host's GltfGraph (components/scene3d/gltf.ms): the morph targets of a named node, whose
// weights the host sets on its own graph; root and find name host scene rows, which a guest cannot hold.
export interface GltfMorph {
	setWeights: (weights: number[]) => void;
}

export interface GltfGraph {
	morph: (name: string) => GltfMorph;
}

export interface GltfProps extends PointerProps {
	data: Accessor<GltfRef>;
	nodes?: Accessor<GltfNodeEdit[]> | null;
	graph?: ((graph: GltfGraph) => void) | null;
}

struct GuestMorph {
	name: string;
	weights: number[];
}

// Each morph as its weight count, then its weights, in the order of gltf.morphNames.
function packMorphWeights(morphs: GuestMorph[]): number[] {
	const out: number[] = [];
	for (const m of morphs) {
		out.push(m.weights.length);
		for (const w of m.weights) { out.push(w); }
	}
	return out;
}

function guestGraph(node: HostNode, graph: (graph: GltfGraph) => void): void {
	const [morphs, setMorphs] = createSignal<GuestMorph[]>([]);
	textProp(node, "gltf.morphNames", accessor((): string => {
		const names: string[] = [];
		for (const m of morphs()) { names.push(m.name); }
		return names.join(FIELD);
	}));
	follow<GuestMorph[]>(node, "gltf.morphWeights", PropKind.List, morphs, packMorphWeights);
	const withWeights = (name: string, weights: number[] | null): void => {
		const next: GuestMorph[] = [];
		let found = false;
		for (const m of untrack<GuestMorph[]>(morphs)) {
			if (m.name === name) {
				found = true;
				next.push(weights === null ? m : { name, weights: [...(weights as number[])] });
			} else {
				next.push(m);
			}
		}
		if (!found) { next.push({ name, weights: weights === null ? [] : [...(weights as number[])] }); }
		setMorphs(next);
	};
	graph({
		morph: (name: string): GltfMorph => {
			if (name === "" || name.includes(FIELD)) { throw new Error(`Gltf: morph("${name}") is not a node name a guest can send`); }
			withWeights(name, null);
			return { setWeights: (weights: number[]): void => { withWeights(name, weights); } };
		},
	});
}

export interface MeshProps extends PointerProps {
	geometry?: Accessor<MeshData> | null;
	material?: MeshMaterial | null;
	castShadow?: Accessor<boolean> | null;
	receiveShadow?: Accessor<boolean> | null;
}

export interface Camera3DProps {
	position?: Accessor<Vec3> | null;
	yaw?: Accessor<float32> | null;
	pitch?: Accessor<float32> | null;
	nearPlane?: Accessor<float32> | null;
	farPlane?: Accessor<float32> | null;
	projection?: Accessor<CameraProjection> | null;
	active?: Accessor<boolean> | null;
	layers?: Accessor<uint32> | null;
	visible?: Accessor<boolean> | null;
	name?: Accessor<string> | null;
	children?: NeonNode | null;
}

export interface DirectionalLightProps extends NodeProps {
	color?: Accessor<Vec3> | null;
	intensity?: Accessor<float32> | null;
	castShadow?: Accessor<boolean> | null;
	shadowMapSize?: Accessor<int32> | null;
	shadowBias?: Accessor<float32> | null;
	shadowNormalBias?: Accessor<float32> | null;
	shadowRadius?: Accessor<float32> | null;
	shadowOpacity?: Accessor<float32> | null;
	shadowFilter?: Accessor<ShadowSamplingKind> | null;
}

export interface PointLightProps extends NodeProps {
	color?: Accessor<Vec3> | null;
	radius?: Accessor<float32> | null;
	intensity?: Accessor<float32> | null;
	castShadow?: Accessor<boolean> | null;
	shadowMapSize?: Accessor<int32> | null;
	shadowBias?: Accessor<float32> | null;
	shadowNormalBias?: Accessor<float32> | null;
	shadowRadius?: Accessor<float32> | null;
	shadowOpacity?: Accessor<float32> | null;
	shadowFilter?: Accessor<ShadowSamplingKind> | null;
}

export interface ParticlesProps extends NodeProps {
	effect: Accessor<ParticleEffect>;
	material: MeshMaterial;
	frames?: Accessor<Vec<AtlasTile>> | null;
	playing?: Accessor<boolean> | null;
	paused?: Accessor<boolean> | null;
	speed?: Accessor<float64> | null;
	seed?: Accessor<uint32> | null;
}

export interface Label3DProps extends NodeProps {
	text: Accessor<string>;
	size?: Accessor<float32> | null;
	color?: Accessor<Color> | null;
	outlineColor?: Accessor<Color> | null;
	outlineWidth?: Accessor<float32> | null;
	pixelsPerUnit?: Accessor<float32> | null;
	billboard?: Accessor<boolean> | null;
	fontFamily?: Accessor<string> | null;
	fontWeight?: Accessor<FontWeight> | null;
	fontStyle?: Accessor<FontStyle> | null;
}

export enum GuestSpace {
	Outside,
	Scene3D,
	Picture,
	Scene2D,
}

const guestSpace = createContext<GuestSpace>(GuestSpace.Outside);

function same(a: number[], b: number[]): boolean {
	if (a.length !== b.length) { return false; }
	for (let i = 0; i < a.length; i += 1) {
		if (a[i] !== b[i]) { return false; }
	}
	return true;
}

export function follow<T>(node: HostNode, name: string, kind: PropKind, read: Accessor<T> | null, pack: (value: T) => number[]): void {
	if (read === null) { return; }
	const get = read as () => T;
	let sent = pack(untrack(get));
	sendProp(node, name, kind, sent);
	createRenderEffect<number[]>(
		(prev: number[] | null): number[] => pack(get()),
		(values: number[], prev: number[] | null): Cleanup | null => {
			if (same(values, sent)) { return null; }
			sent = values;
			sendProp(node, name, kind, values);
			return null;
		},
	);
}

function num<T>(node: HostNode, name: string, read: Accessor<T> | null, toNumber: (value: T) => number): void {
	follow<T>(node, name, PropKind.Number, read, (value: T): number[] => [toNumber(value)]);
}

export function real(node: HostNode, name: string, read: Accessor<float32> | null): void {
	num<float32>(node, name, read, (value: float32): number => value as number);
}

export function whole(node: HostNode, name: string, read: Accessor<int32> | null): void {
	num<int32>(node, name, read, (value: int32): number => value as number);
}

function bits(node: HostNode, name: string, read: Accessor<uint32> | null): void {
	num<uint32>(node, name, read, (value: uint32): number => value as number);
}

function flag(node: HostNode, name: string, read: Accessor<boolean> | null): void {
	follow<boolean>(node, name, PropKind.Flag, read, (value: boolean): number[] => [value ? 1 : 0]);
}

function vec3Prop(node: HostNode, name: string, read: Accessor<Vec3> | null): void {
	follow<Vec3>(node, name, PropKind.Vec3, read, (v: Vec3): number[] => [v.x, v.y, v.z]);
}

function quatProp(node: HostNode, name: string, read: Accessor<Quat> | null): void {
	follow<Quat>(node, name, PropKind.Quat, read, (q: Quat): number[] => [q.x, q.y, q.z, q.w]);
}

function vec4Prop(node: HostNode, name: string, read: Accessor<Vec4> | null): void {
	follow<Vec4>(node, name, PropKind.Vec4, read, (v: Vec4): number[] => [v.x, v.y, v.z, v.w]);
}

export function colorProp(node: HostNode, name: string, read: Accessor<Color> | null): void {
	follow<Color>(node, name, PropKind.Vec4, read, (c: Color): number[] => [c.r, c.g, c.b, c.a]);
}

function kindProp(node: HostNode, name: string, read: Accessor<MaterialKind> | null): void {
	num<MaterialKind>(node, name, read, (kind: MaterialKind): number => (kind as int32) as number);
}

function textureProp(node: HostNode, name: string, read: Accessor<TextureId> | null): void {
	if (read === null) { return; }
	const get = read as () => TextureId;
	textProp(node, name, accessor((): string => guestTextureOf(get(), name).path));
	num<TextureId>(node, `${name}Filter`, read, (id: TextureId): number => (guestTextureOf(id, name).filter as int32) as number);
	num<TextureId>(node, `${name}Wrap`, read, (id: TextureId): number => (guestTextureOf(id, name).wrap as int32) as number);
}

function projectionProp(node: HostNode, read: Accessor<CameraProjection> | null): void {
	follow<CameraProjection>(node, "projection", PropKind.Vec4, read, (p: CameraProjection): number[] => {
		if (p.kind == ProjectionKind.Perspective) { return [p.kind as number, p.fovY, 0, 0]; }
		return [p.kind as number, p.worldPerTexel, p.snap ? 1 : 0, 0];
	});
}

export function textProp(node: HostNode, name: string, read: Accessor<string> | null): void {
	if (read === null) { return; }
	const get = read as () => string;
	let sent = untrack(get);
	sendText(node, name, sent);
	createRenderEffect<string>(
		(prev: string | null): string => get(),
		(value: string, prev: string | null): Cleanup | null => {
			if (value === sent) { return null; }
			sent = value;
			sendText(node, name, value);
			return null;
		},
	);
}

function meshFlags(data: MeshData): int32 {
	let flags: int32 = 0;
	if (data.hasUvs) { flags |= MESH_HAS_UVS; }
	if (data.hasTangents) { flags |= MESH_HAS_TANGENTS; }
	if (data.hasUvB) { flags |= MESH_HAS_UV_B; }
	if (data.hasSkin) { flags |= MESH_HAS_SKIN; }
	if (data.wideIndices !== null) { flags |= MESH_WIDE_INDICES; }
	return flags;
}

function sendMeshData(node: HostNode, name: string, data: MeshData): void {
	const vertices: number[] = [];
	for (const v of data.vertices) { vertices.push(v as number); }
	const indices: number[] = [];
	const wide = data.wideIndices;
	if (wide !== null) {
		for (const i of wide as Vec<uint32>) { indices.push(i as number); }
	} else {
		for (const i of data.indices) { indices.push(i as number); }
	}
	const b = data.bounds;
	sendMesh(node, name, vertices, indices, meshFlags(data), [b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z]);
}

function meshProp(node: HostNode, name: string, read: Accessor<MeshData> | null): void {
	if (read === null) { return; }
	const get = read as () => MeshData;
	let sent = untrack(get);
	sendMeshData(node, name, sent);
	createRenderEffect<MeshData>(
		(prev: MeshData | null): MeshData => get(),
		(data: MeshData, prev: MeshData | null): Cleanup | null => {
			if (data == sent) { return null; }
			sent = data;
			sendMeshData(node, name, data);
			return null;
		},
	);
}

function nodeProps(node: HostNode, props: NodeProps): void {
	vec3Prop(node, "position", props.position);
	quatProp(node, "rotation", props.rotation);
	vec3Prop(node, "scale", props.scale);
	flag(node, "visible", props.visible);
	flag(node, "pickable", props.pickable);
	bits(node, "layers", props.layers);
	whole(node, "renderOrder", props.renderOrder);
	textProp(node, "name", props.name);
}

function on(node: HostNode, name: string, handler: ((e: Pointer3DEvent) => void) | null): void {
	if (handler === null) { return; }
	addEvent3D(node, name, (wire: WireEvent): void => {
		const { origin, direction } = wire.ray;
		const uv = wire.uv;
		const e: Pointer3DEvent = {
			...wire,
			point: vec3(wire.point.x, wire.point.y, wire.point.z),
			ray: { origin: vec3(origin.x, origin.y, origin.z), direction: vec3(direction.x, direction.y, direction.z) },
			uv: uv === null ? null : { u: uv.u, v: uv.v },
		};
		handler(e);
		wire.propagationStopped = e.propagationStopped;
		wire.defaultPrevented = e.defaultPrevented;
	});
}

function pointerProps(node: HostNode, props: PointerProps): void {
	on(node, "onPress", props.onPress);
	on(node, "onPressIn", props.onPressIn);
	on(node, "onPressOut", props.onPressOut);
	on(node, "onLongPress", props.onLongPress);
	on(node, "onHoverIn", props.onHoverIn);
	on(node, "onHoverOut", props.onHoverOut);
	on(node, "onPointerMove", props.onPointerMove);
	on(node, "onWheel", props.onWheel);
}

function shadowProps(
	node: HostNode, cast: Accessor<boolean> | null, mapSize: Accessor<int32> | null, bias: Accessor<float32> | null,
	normalBias: Accessor<float32> | null, radius: Accessor<float32> | null, opacity: Accessor<float32> | null,
	filter: Accessor<ShadowSamplingKind> | null,
): void {
	flag(node, "castShadow", cast);
	whole(node, "shadowMapSize", mapSize);
	real(node, "shadowBias", bias);
	real(node, "shadowNormalBias", normalBias);
	real(node, "shadowRadius", radius);
	real(node, "shadowOpacity", opacity);
	if (filter !== null) {
		const read = filter as Accessor<ShadowSamplingKind>;
		whole(node, "shadowFilter", accessor((): int32 => read() as int32));
	}
}

const PLACES: string[] = ["", "a <Scene3D>", "a <RenderTexture> in a guest", "a <Scene2D>"];

export function elementIn(space: GuestSpace, tag: string, bind: (node: HostNode) => void, children: NeonNode | null, within: GuestSpace = space): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		if (useContext(guestSpace) !== space) { throw new Error(`<${tag}> mounts inside ${PLACES[space as int32]}`); }
		const node = host.createElement(tag);
		bind(node);
		if (children !== null) {
			guestSpace.provider({ value: accessor((): GuestSpace => within), children: children as NeonNode })(host, node, null);
		}
		place(host, parent, node, before);
	};
}

function element3D(tag: string, bind: (node: HostNode) => void, children: NeonNode | null): NeonNode {
	return elementIn(GuestSpace.Scene3D, tag, bind, children);
}

export function useTexture(path: string, options: TextureOptions = {}): Accessor<TextureId> {
	const filter = options.filter === null ? FilterMode.Linear : options.filter as FilterMode;
	const wrap = options.wrap === null ? Wrap.Clamp : options.wrap as Wrap;
	let index = -1;
	for (let i = 0; i < guestTextures.length; i += 1) {
		const row = guestTextures[i];
		if (row.path === path && row.filter === filter && row.wrap === wrap) { index = i; }
	}
	if (index < 0) {
		index = guestTextures.length;
		guestTextures.push({ path, filter, wrap });
	}
	const texture: TextureId = { store: GUEST_TEXTURE_STORE, index: index as int32, generation: 1 };
	return accessor((): TextureId => texture);
}

export function useGltf(path: string, load: GltfLoad = {}): Accessor<GltfRef> {
	const model: GltfRef = { path, pbr: load.pbr === true, edits: [] };
	const loads = ownLoads();
	let held = true;
	onCleanup((): void => {
		held = false;
		loads.release();
	});
	loads.add([path], model.pbr);
	if (!loads.pending() && !loads.undrawable()) { return accessor((): GltfRef => model); }
	return createAsyncMemo<GltfRef>(async (prev: GltfRef | null): Promise<GltfRef> => {
		while (held && loads.pending()) { await sleepAsync(ASK_EVERY_MS); }
		if (held && loads.undrawable()) { throw new Error(`useGltf: ${path}: ${loads.failures().join("; ")}`); }
		return model;
	});
}

export function gltfMaterials(model: GltfRef): GltfMaterialInfo[] {
	return unpackInfos(uiGltfMaterials(model.path, model.pbr));
}

export function editGltf(model: GltfRef, edits: GltfMaterialEdit[]): GltfRef {
	return { path: model.path, pbr: model.pbr, edits: model.edits.concat(edits) };
}

// What a Mesh's material prop takes in a guest; components/scene3d/material.ms names the host's.
export type MeshMaterial = Accessor<MaterialProps>;

export function createMaterial(props: MaterialProps): MeshMaterial {
	return accessor((): MaterialProps => props);
}

export function describedMaterial(description: Accessor<MaterialDescription>): MeshMaterial {
	const props: MaterialProps = { description };
	return accessor((): MaterialProps => props);
}

function packDescription(d: MaterialDescription): number[] {
	const out: number[] = [
		(d.program as int32) as number, (d.kind as int32) as number, (d.filter as int32) as number, (d.wrap as int32) as number,
		(d.castShadows as int32) as number, d.receiveShadows ? 1 : 0, d.staticShadows ? 1 : 0, (d.shadowCulling as int32) as number,
	];
	if (out.length !== DESCRIPTION_HEAD) { throw new Error("describedMaterial: the description head and the wire disagree"); }
	for (const u of d.uniforms) { out.push(u as number); }
	return out;
}

function descriptionProps(node: HostNode, read: Accessor<MaterialDescription>): void {
	const get = read as () => MaterialDescription;
	follow<MaterialDescription>(node, "material.description", PropKind.List, read, packDescription);
	textProp(node, "material.description.texture", accessor((): string => {
		const path = get().texture;
		if (path === "") { throw new Error("describedMaterial: texture is an empty path; give a path or null"); }
		return path === null ? "" : path as string;
	}));
}

function materialProps(node: HostNode, read: Accessor<MaterialProps> | null): void {
	if (read === null) { return; }
	const props = untrack(read as () => MaterialProps);
	if (props.picture !== null) {
		whole(node, "material.picture", props.picture);
		return;
	}
	if (props.description !== null) {
		descriptionProps(node, props.description as Accessor<MaterialDescription>);
		return;
	}
	flag(node, "material.unlit", props.unlit);
	kindProp(node, "material.kind", props.kind);
	flag(node, "material.doubleSided", props.doubleSided);
	flag(node, "material.depthTest", props.depthTest);
	flag(node, "material.castShadow", props.castShadow);
	flag(node, "material.receiveShadow", props.receiveShadow);
	textureProp(node, "material.texture", props.texture);
	colorProp(node, "material.color", props.color);
	real(node, "material.alphaKill", props.alphaKill);
	real(node, "material.metalness", props.metalness);
	real(node, "material.roughness", props.roughness);
	colorProp(node, "material.emissive", props.emissive);
	real(node, "material.emissiveIntensity", props.emissiveIntensity);
	appProps(node, props.appMaterial);
}

export function Scene3D(props: Scene3DProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		if (useVoidSpace() !== VoidSpace.Area) { throw new Error("Scene3D: mount directly within Void, outside another Scene3D"); }
		const marker = host.createText("");
		const scene: GuestScene = openScene(marker);
		onCleanup((): void => { closeScene(scene); });
		const region = scene.region;
		vec3Prop(region, "ambient", props.ambient);
		vec4Prop(region, "background", props.background);
		flag(region, "hdr", props.hdr);
		real(region, "exposure", props.exposure);
		real(region, "outlineBlend", props.outlineBlend);
		real(region, "renderScale", props.renderScale);
		flag(region, "precompile", props.precompile);
		const budget = props.precompileBudgetMs ?? null;
		if (budget !== null) { num<float64>(region, "precompileBudgetMs", accessor((): float64 => budget as float64), (value: float64): number => value as number); }
		const heard = props.onPrecompile ?? null;
		if (heard !== null) { addEvent3D(region, "onPrecompile", (e: WireEvent): void => { (heard as (progress: float64) => void)(parseFloat(e.value) as float64); }); }
		const children = props.children;
		if (children !== null) {
			guestSpace.provider({ value: accessor((): GuestSpace => GuestSpace.Scene3D), children: children as NeonNode })(scene.host, region, null);
		}
		place(host, parent, marker, before);
		mountScene(scene, marker);
	};
}

export function Group(props: PointerProps): NeonNode {
	return element3D("group", (node: HostNode): void => {
		nodeProps(node, props);
		pointerProps(node, props);
	}, props.children);
}

export function Mesh(props: MeshProps): NeonNode {
	return element3D("mesh", (node: HostNode): void => {
		nodeProps(node, props);
		pointerProps(node, props);
		meshProp(node, "geometry", props.geometry);
		materialProps(node, props.material);
		flag(node, "castShadow", props.castShadow);
		flag(node, "receiveShadow", props.receiveShadow);
	}, props.children);
}

export function Camera3D(props: Camera3DProps): NeonNode {
	return element3D("camera3d", (node: HostNode): void => {
		vec3Prop(node, "position", props.position);
		real(node, "yaw", props.yaw);
		real(node, "pitch", props.pitch);
		real(node, "nearPlane", props.nearPlane);
		real(node, "farPlane", props.farPlane);
		projectionProp(node, props.projection);
		flag(node, "active", props.active);
		bits(node, "layers", props.layers);
		flag(node, "visible", props.visible);
		textProp(node, "name", props.name);
	}, props.children);
}

export function DirectionalLight(props: DirectionalLightProps): NeonNode {
	return element3D("directionalLight", (node: HostNode): void => {
		nodeProps(node, props);
		shadowProps(node, props.castShadow, props.shadowMapSize, props.shadowBias, props.shadowNormalBias, props.shadowRadius, props.shadowOpacity, props.shadowFilter);
		vec3Prop(node, "color", props.color);
		real(node, "intensity", props.intensity);
	}, props.children);
}

export function PointLight(props: PointLightProps): NeonNode {
	return element3D("pointLight", (node: HostNode): void => {
		nodeProps(node, props);
		shadowProps(node, props.castShadow, props.shadowMapSize, props.shadowBias, props.shadowNormalBias, props.shadowRadius, props.shadowOpacity, props.shadowFilter);
		vec3Prop(node, "color", props.color);
		real(node, "radius", props.radius);
		real(node, "intensity", props.intensity);
	}, props.children);
}

export function Label3D(props: Label3DProps): NeonNode {
	return element3D("label3d", (node: HostNode): void => {
		nodeProps(node, props);
		textProp(node, "text", props.text);
		real(node, "size", props.size);
		colorProp(node, "color", props.color);
		colorProp(node, "outlineColor", props.outlineColor);
		real(node, "outlineWidth", props.outlineWidth);
		real(node, "pixelsPerUnit", props.pixelsPerUnit);
		flag(node, "billboard", props.billboard);
		textProp(node, "fontFamily", props.fontFamily ?? null);
		textProp(node, "fontWeight", props.fontWeight === null || props.fontWeight === undefined ? null : accessor((): string => (props.fontWeight as Accessor<FontWeight>)()));
		textProp(node, "fontStyle", props.fontStyle === null || props.fontStyle === undefined ? null : accessor((): string => (props.fontStyle as Accessor<FontStyle>)()));
	}, props.children);
}

function packTiles(tiles: Vec<AtlasTile>): number[] {
	const out: number[] = [];
	for (const t of tiles) {
		out.push(t.u as number);
		out.push(t.v as number);
		out.push(t.u2 as number);
		out.push(t.v2 as number);
	}
	return out;
}

// The effect crosses as std's typed JSON, the codec Void pins for ParticleEffect on C and on Raiser
// (void tests/raiser/particleEffectJson.ms).
export function Particles(props: ParticlesProps): NeonNode {
	const effect = props.effect;
	return element3D("particles", (node: HostNode): void => {
		nodeProps(node, props);
		textProp(node, "effect", accessor((): string => JSON.stringify(effect())));
		materialProps(node, props.material);
		const frames = props.frames;
		if (frames !== null && frames !== undefined) { follow<Vec<AtlasTile>>(node, "frames", PropKind.List, frames as Accessor<Vec<AtlasTile>>, packTiles); }
		flag(node, "playing", props.playing ?? null);
		flag(node, "paused", props.paused ?? null);
		const speed = props.speed;
		num<float64>(node, "speed", speed === null || speed === undefined ? null : speed as Accessor<float64>, (value: float64): number => value as number);
		bits(node, "seed", props.seed ?? null);
	}, props.children);
}

export function Gltf(props: GltfProps): NeonNode {
	const data = props.data;
	const model = element3D("gltf", (node: HostNode): void => {
		nodeProps(node, props);
		pointerProps(node, props);
		textProp(node, "src", accessor((): string => data().path));
		flag(node, "gltf.pbr", accessor((): boolean => data().pbr));
		follow<GltfMaterialEdit[]>(node, "gltf.edits", PropKind.List, accessor((): GltfMaterialEdit[] => data().edits), packEdits);
		const nodes = props.nodes;
		if (nodes !== null && nodes !== undefined) {
			const read = nodes as Accessor<GltfNodeEdit[]>;
			textProp(node, "gltf.nodeNames", accessor((): string => packNodeNames(read())));
			follow<GltfNodeEdit[]>(node, "gltf.nodes", PropKind.List, read, packNodes);
		}
		const graph = props.graph;
		if (graph !== null && graph !== undefined) { guestGraph(node, graph as (graph: GltfGraph) => void); }
	}, props.children);
	return Show({ when: accessor((): boolean => { data(); return true; }), children: model });
}

export interface RenderTextureHandle {
	texture: TextureId;
	material: MaterialProps;
	rowsFromTop: boolean;
}

export interface RenderTextureProps {
	width: Accessor<int32>;
	height: Accessor<int32>;
	ref?: ((handle: RenderTextureHandle) => void) | null;
	children?: NeonNode | null;
}

const GUEST_PICTURE_STORE: int32 = 2;
let pictures: int32 = 0;

export function RenderTexture(props: RenderTextureProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const at = pictures;
		pictures += 1;
		const picture = accessor((): int32 => at);
		elementIn(GuestSpace.Scene3D, "renderTexture", (node: HostNode): void => {
			whole(node, "picture", picture);
			whole(node, "width", props.width);
			whole(node, "height", props.height);
		}, props.children, GuestSpace.Picture)(host, parent, before);
		if (props.ref !== null) {
			(props.ref as (handle: RenderTextureHandle) => void)({
				texture: { store: GUEST_PICTURE_STORE, index: at, generation: 1 }, material: { picture }, rowsFromTop: uiRowsFromTop(),
			});
		}
	};
}
