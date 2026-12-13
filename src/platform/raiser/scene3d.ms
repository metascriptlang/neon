import { ParticleEffect } from "../../../../void/src/particles/asset";
import { AtlasTile } from "../../../../void/src/void3d/billboard";
import { FontWeight, FontStyle } from "../../render/style";
import { GltfLoad, GltfMaterialEdit, GltfMaterialInfo, GltfNodeEdit, packEdits, packNodes, packNodeNames, unpackInfos } from "../../components/scene3d/gltfEdit";
import { Accessor, untrack, accessor } from "../../core/signal";
import { createRenderEffect } from "../../core/effect";
import { Cleanup } from "../../core/types";
import { onCleanup } from "../../core/cleanup";
import { createContext, useContext } from "../../render/context";
import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import { place } from "../../render/reconcile";
import { VoidSpace, useVoidSpace } from "../../render/voidScope";
import { Vec3, Quat } from "../../../../void/src/math/math3d";
import { Vec4 } from "../../../../void/src/math/vec4";
import { MeshData } from "../../../../void/src/void3d/meshData";
import { Color } from "../../../../void/src/void2d/color";
import { MaterialKind } from "../../../../void/src/void3d/materialKind";
import { MaterialDescription } from "../../../../void/src/void3d/materialDescription";
import { ShadowSamplingKind } from "../../../../void/src/void3d/shadowSamplingKind";
import { CameraProjection, ProjectionKind } from "../../../../void/src/void3d/camera";
import { GuestScene, Pointer3DEvent, openScene, mountScene, closeScene, sendProp, sendText, sendMesh, addEvent3D } from "./guest";
import { PropKind, DESCRIPTION_HEAD, MESH_HAS_UVS, MESH_HAS_TANGENTS, MESH_HAS_UV_B, MESH_HAS_SKIN, MESH_WIDE_INDICES } from "./wire";

export { useFrame } from "../../render/voidClock";
export { Pointer3DEvent } from "./guest";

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
	children?: NeonNode | null;
}

export struct TextureRef {
	path: string;
}

export struct GltfRef {
	path: string;
	pbr: boolean;
	edits: GltfMaterialEdit[];
}

extern function uiGltfMaterials(path: string, pbr: boolean): number[] from "ui.gltfMaterials";

export interface MaterialProps {
	unlit?: Accessor<boolean> | null;
	kind?: Accessor<MaterialKind> | null;
	doubleSided?: Accessor<boolean> | null;
	castShadow?: Accessor<boolean> | null;
	receiveShadow?: Accessor<boolean> | null;
	texture?: Accessor<TextureRef> | null;
	color?: Accessor<Color> | null;
	alphaKill?: Accessor<float32> | null;
	metalness?: Accessor<float32> | null;
	roughness?: Accessor<float32> | null;
	emissive?: Accessor<Color> | null;
	emissiveIntensity?: Accessor<float32> | null;
	description?: Accessor<MaterialDescription> | null;
}

export interface GltfProps extends PointerProps {
	data: Accessor<GltfRef>;
	nodes?: Accessor<GltfNodeEdit[]> | null;
}

export interface MeshProps extends PointerProps {
	geometry?: Accessor<MeshData> | null;
	material?: Accessor<MaterialProps> | null;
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
	material: Accessor<MaterialProps>;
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

const inScene = createContext<boolean>(false);

function same(a: number[], b: number[]): boolean {
	if (a.length !== b.length) { return false; }
	for (let i = 0; i < a.length; i += 1) {
		if (a[i] !== b[i]) { return false; }
	}
	return true;
}

function follow<T>(node: HostNode, name: string, kind: PropKind, read: Accessor<T> | null, pack: (value: T) => number[]): void {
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

function real(node: HostNode, name: string, read: Accessor<float32> | null): void {
	num<float32>(node, name, read, (value: float32): number => value as number);
}

function whole(node: HostNode, name: string, read: Accessor<int32> | null): void {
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

function colorProp(node: HostNode, name: string, read: Accessor<Color> | null): void {
	follow<Color>(node, name, PropKind.Vec4, read, (c: Color): number[] => [c.r, c.g, c.b, c.a]);
}

function kindProp(node: HostNode, name: string, read: Accessor<MaterialKind> | null): void {
	num<MaterialKind>(node, name, read, (kind: MaterialKind): number => (kind as int32) as number);
}

function textureProp(node: HostNode, name: string, read: Accessor<TextureRef> | null): void {
	if (read === null) { return; }
	const get = read as () => TextureRef;
	textProp(node, name, accessor((): string => get().path));
}

function projectionProp(node: HostNode, read: Accessor<CameraProjection> | null): void {
	follow<CameraProjection>(node, "projection", PropKind.Vec4, read, (p: CameraProjection): number[] => {
		if (p.kind == ProjectionKind.Perspective) { return [p.kind as number, p.fovY, 0, 0]; }
		return [p.kind as number, p.worldPerTexel, p.snap ? 1 : 0, 0];
	});
}

function textProp(node: HostNode, name: string, read: Accessor<string> | null): void {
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
	if (handler !== null) { addEvent3D(node, name, handler as (e: Pointer3DEvent) => void); }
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

function element3D(tag: string, bind: (node: HostNode) => void, children: NeonNode | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		if (!useContext(inScene)) { throw new Error(`<${tag}> mounts inside a <Scene3D>`); }
		const node = host.createElement(tag);
		bind(node);
		if (children !== null) { (children as NeonNode)(host, node, null); }
		place(host, parent, node, before);
	};
}

export function useTexture(path: string): Accessor<TextureRef> {
	const texture: TextureRef = { path };
	return accessor((): TextureRef => texture);
}

export function useGltf(path: string, load: GltfLoad = {}): GltfRef {
	return { path, pbr: load.pbr === true, edits: [] };
}

export function gltfMaterials(model: GltfRef): GltfMaterialInfo[] {
	return unpackInfos(uiGltfMaterials(model.path, model.pbr));
}

export function editGltf(model: GltfRef, edits: GltfMaterialEdit[]): GltfRef {
	return { path: model.path, pbr: model.pbr, edits: model.edits.concat(edits) };
}

export function createMaterial(props: MaterialProps): Accessor<MaterialProps> {
	return accessor((): MaterialProps => props);
}

export function describedMaterial(description: Accessor<MaterialDescription>): Accessor<MaterialProps> {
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
	if (props.description !== null) {
		descriptionProps(node, props.description as Accessor<MaterialDescription>);
		return;
	}
	flag(node, "material.unlit", props.unlit);
	kindProp(node, "material.kind", props.kind);
	flag(node, "material.doubleSided", props.doubleSided);
	flag(node, "material.castShadow", props.castShadow);
	flag(node, "material.receiveShadow", props.receiveShadow);
	textureProp(node, "material.texture", props.texture);
	colorProp(node, "material.color", props.color);
	real(node, "material.alphaKill", props.alphaKill);
	real(node, "material.metalness", props.metalness);
	real(node, "material.roughness", props.roughness);
	colorProp(node, "material.emissive", props.emissive);
	real(node, "material.emissiveIntensity", props.emissiveIntensity);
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
		const children = props.children;
		if (children !== null) {
			inScene.provider({ value: accessor((): boolean => true), children: children as NeonNode })(scene.host, region, null);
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
	return element3D("gltf", (node: HostNode): void => {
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
	}, props.children);
}
