import { createMemo } from "../../core/memo";
import { Particles } from "../../components/scene3d/particles";
import { ParticleEffect } from "../../../../void/src/particles/asset";
import { AtlasTile } from "../../../../void/src/void3d/billboard";
import { Accessor, Setter, accessor, createSignal, untrack } from "../../core/signal";
import { createRenderEffect } from "../../core/effect";
import { getOwner, createOwner } from "../../core/runtime";
import { createContext, setContext, useContext } from "../../render/context";
import { FontFaceScope, fontFaceScope } from "../../render/fontFaceScope";
import { AreaFace, getAreaFaceContext } from "../void/areaFace";
import { FontWeight, FontStyle } from "../../render/style";
import { createRoot, runWithOwner } from "../../core/owner";
import { onCleanup } from "../../core/cleanup";
import { Cleanup, Computation, Dispose } from "../../core/types";
import { Host, HostNode, NeonNode, VoidArea } from "../../render/hostTypes";
import { NeonEvent } from "../../render/event";
import { Style } from "../../render/style";
import { place } from "../../render/reconcile";
import { VoidSpace, getVoidScopeContext, getVoidAreaContext } from "../../render/voidScope";
import { Vec3, Quat, vec3 } from "../../../../void/src/math/math3d";
import { Vec4 } from "../../../../void/src/math/vec4";
import { MeshData } from "../../../../void/src/void3d/meshData";
import { Scene3DHandle } from "../../components/scene3d";
import { sceneWithView } from "../../components/scene3d/scene";
import { Group } from "../../components/scene3d/group";
import { Mesh } from "../../components/scene3d/mesh";
import { Camera3D } from "../../components/scene3d/camera";
import { CameraProjection, ProjectionKind } from "../../../../void/src/void3d/camera";
import { ShadowSamplingKind } from "../../../../void/src/void3d/dirShadowMap";
import { DirectionalLight, PointLight } from "../../components/scene3d/light";
import { Label3D } from "../../components/scene3d/label3d";
import { RenderTexture, RenderTextureHandle } from "../../components/scene3d/renderTexture";
import { Label, Scene2D } from "../../components/scene2d/scene2d";
import { Local2D } from "../../../../void/src/void2d/node";
import { Align } from "../../../../void/src/void2d/textStyle";
import { Gltf, GltfGraph, GltfMorph } from "../../components/scene3d/gltf";
import { Errored } from "../../macros/ui/flow";
import { Pointer3DEvent, eventWithoutHit } from "../../components/scene3d/pointer";
import { AppSegments, createMaterial } from "../../components/scene3d/material";
import { linkAppMaterial } from "../../../../void/src/void3d/appMaterialLink";
import { TextureId } from "../../../../void/src/void3d/texture";
import { describedMaterial } from "../../components/scene3d/describedMaterial";
import { MaterialDescription, ShadowCasting, ShadowCulling } from "../../../../void/src/void3d/materialDescription";
import { Program } from "../../../../void/src/void3d/program";
import { AssetRead, AssetUrl, assetScope, assetUrlScope, useTexture, useGltf, editGltf, gltfMaterials } from "../../components/scene3d/assets";
import { GltfNodeEdit, packInfos, unpackEdits, unpackNodes } from "../../components/scene3d/gltfEdit";
import { GltfData, GltfMaterialImport } from "../../../../void/src/void3d/gltf";
import { gltfCache } from "../../../../void/src/void3d/gltfLoad";
import { MaterialKind } from "../../../../void/src/void3d/material";
import { MaterialId } from "../../../../void/src/void3d/draw";
import { Color } from "../../../../void/src/void2d/types";
import { PropKind, DESCRIPTION_HEAD, MESH_HAS_UVS, MESH_HAS_TANGENTS, MESH_HAS_UV_B, MESH_HAS_SKIN, MESH_WIDE_INDICES } from "./wire";
import { FilterMode, Wrap } from "../../../../void/src/gpu/state";

const MARKER = "#marker";
const SCENE = "scene";
const TAGS: string[] = ["holder", "group", "mesh", "camera3d", "directionalLight", "pointLight", "label3d", "gltf", "particles", "renderTexture", "scene2d", "label"];
const HEARS: string[] = [SCENE, "group", "mesh", "gltf"];

// What the scene's RenderTextures draw, by the number its guest gave each.
const guestPictures = createContext<Map<int32, MaterialId> | null>(null);

class Cell<T> {
	read: Accessor<T>;
	write: Setter<T>;

	constructor(initial: T) {
		const [read, write] = createSignal<T>(initial);
		this.read = read;
		this.write = write;
	}
}

class PropBag {
	numbers: Map<string, Cell<number>> = new Map<string, Cell<number>>();
	vectors: Map<string, Cell<Vec3>> = new Map<string, Cell<Vec3>>();
	quats: Map<string, Cell<Quat>> = new Map<string, Cell<Quat>>();
	vec4s: Map<string, Cell<Vec4>> = new Map<string, Cell<Vec4>>();
	flags: Map<string, Cell<boolean>> = new Map<string, Cell<boolean>>();
	texts: Map<string, Cell<string>> = new Map<string, Cell<string>>();
	meshes: Map<string, Cell<MeshData>> = new Map<string, Cell<MeshData>>();
	lists: Map<string, Cell<number[]>> = new Map<string, Cell<number[]>>();
	handlers: Map<string, (e: Pointer3DEvent) => void> = new Map<string, (e: Pointer3DEvent) => void>();
	given: string[] = [];
	used: string[] = [];
	mounted: boolean = false;

	take(name: string): boolean {
		if (this.given.indexOf(name) < 0) { return false; }
		if (this.used.indexOf(name) < 0) { this.used.push(name); }
		return true;
	}

	real(name: string): Accessor<float32> | null {
		if (!this.take(name)) { return null; }
		const cell = this.numbers.get(name) as Cell<number>;
		return accessor((): float32 => cell.read() as float32);
	}

	atMount(name: string): float64 | null {
		return this.take(name) ? untrack((this.numbers.get(name) as Cell<number>).read) as float64 : null;
	}

	whole(name: string): Accessor<int32> | null {
		if (!this.take(name)) { return null; }
		const cell = this.numbers.get(name) as Cell<number>;
		return accessor((): int32 => cell.read() as int32);
	}

	bits(name: string): Accessor<uint32> | null {
		if (!this.take(name)) { return null; }
		const cell = this.numbers.get(name) as Cell<number>;
		return accessor((): uint32 => cell.read() as uint32);
	}

	vector(name: string): Accessor<Vec3> | null {
		return this.take(name) ? (this.vectors.get(name) as Cell<Vec3>).read : null;
	}

	quat(name: string): Accessor<Quat> | null {
		return this.take(name) ? (this.quats.get(name) as Cell<Quat>).read : null;
	}

	vec4(name: string): Accessor<Vec4> | null {
		return this.take(name) ? (this.vec4s.get(name) as Cell<Vec4>).read : null;
	}

	flag(name: string): Accessor<boolean> | null {
		return this.take(name) ? (this.flags.get(name) as Cell<boolean>).read : null;
	}

	text(name: string): Accessor<string> | null {
		return this.take(name) ? (this.texts.get(name) as Cell<string>).read : null;
	}

	handler(name: string): ((e: Pointer3DEvent) => void) | null {
		if (!this.take(name)) { return null; }
		return this.handlers.get(name) as (e: Pointer3DEvent) => void;
	}

	color(name: string): Accessor<Color> | null {
		if (!this.take(name)) { return null; }
		const cell = this.vec4s.get(name) as Cell<Vec4>;
		return accessor((): Color => {
			const v = cell.read();
			return { r: v.x, g: v.y, b: v.z, a: v.w };
		});
	}

	kind(name: string): Accessor<MaterialKind> | null {
		if (!this.take(name)) { return null; }
		const cell = this.numbers.get(name) as Cell<number>;
		return accessor((): MaterialKind => (cell.read() as int32) as MaterialKind);
	}

	list(name: string): Accessor<number[]> | null {
		return this.take(name) ? (this.lists.get(name) as Cell<number[]>).read : null;
	}

	mesh(name: string): Accessor<MeshData> | null {
		return this.take(name) ? (this.meshes.get(name) as Cell<MeshData>).read : null;
	}
}

function given(bag: PropBag, tag: string, name: string, known: boolean): boolean {
	if (known) { return true; }
	if (bag.mounted) {
		throw new Error(`<${tag}> ${name}: the guest set it after the node mounted without it, and a prop is bound only when the node mounts`);
	}
	bag.given.push(name);
	return false;
}

function setCell<T>(cells: Map<string, Cell<T>>, bag: PropBag, tag: string, name: string, value: T): void {
	const cell = cells.get(name);
	if (given(bag, tag, name, cell !== undefined)) {
		(cell as Cell<T>).write(value);
		return;
	}
	cells.set(name, new Cell<T>(value));
}

function arity(tag: string, name: string, values: number[], count: int32): void {
	if (values.length !== count) {
		throw new Error(`<${tag}> ${name}: the guest sent ${values.length} numbers where ${count} belong`);
	}
}

class Inner {
	host: Host;
	node: HostNode;
	owner: Computation | null;

	constructor(host: Host, node: HostNode, owner: Computation | null) {
		this.host = host;
		this.node = node;
		this.owner = owner;
	}
}

class Proxy3D {
	tag: string;
	bag: PropBag = new PropBag();
	parent: Proxy3D | null = null;
	children: Proxy3D[] = [];
	marker: HostNode | null = null;
	inner: Inner | null = null;
	dispose: Dispose | null = null;
	freed: boolean = false;
	faces: FontFaceScope | null = null;

	constructor(tag: string) {
		this.tag = tag;
	}
}

function proxyOf(node: HostNode, op: string): Proxy3D {
	const p = node as Proxy3D;
	if (p.freed) { throw new Error(`Scene3D: ${op} on a guest node that was removed and freed`); }
	return p;
}

export function setNumbers(node: HostNode, name: string, kind: PropKind, values: number[]): void {
	const p = proxyOf(node, "a prop");
	const bag = p.bag;
	const tag = p.tag;
	if (kind === PropKind.Number) {
		arity(tag, name, values, 1);
		setCell<number>(bag.numbers, bag, tag, name, values[0]);
	} else if (kind === PropKind.Flag) {
		arity(tag, name, values, 1);
		setCell<boolean>(bag.flags, bag, tag, name, values[0] !== 0);
	} else if (kind === PropKind.Vec3) {
		arity(tag, name, values, 3);
		setCell<Vec3>(bag.vectors, bag, tag, name, vec3(values[0] as float32, values[1] as float32, values[2] as float32));
	} else if (kind === PropKind.List) {
		setCell<number[]>(bag.lists, bag, tag, name, values);
	} else if (kind === PropKind.Quat) {
		arity(tag, name, values, 4);
		setCell<Quat>(bag.quats, bag, tag, name, { x: values[0] as float32, y: values[1] as float32, z: values[2] as float32, w: values[3] as float32 });
	} else {
		arity(tag, name, values, 4);
		setCell<Vec4>(bag.vec4s, bag, tag, name, { x: values[0] as float32, y: values[1] as float32, z: values[2] as float32, w: values[3] as float32 });
	}
}

export function setHandler(node: HostNode, name: string, handler: (e: Pointer3DEvent) => void): void {
	const p = proxyOf(node, "addEvent");
	if (HEARS.indexOf(p.tag) < 0) {
		throw new Error(`<${p.tag}> ${name}: only a group, mesh or gltf takes 3D pointer events`);
	}
	if (p.bag.handlers.has(name)) { throw new Error(`<${p.tag}> ${name}: the guest added a second handler`); }
	given(p.bag, p.tag, name, false);
	p.bag.handlers.set(name, handler);
}

export function setText(node: HostNode, name: string, text: string): void {
	const p = proxyOf(node, "a prop");
	setCell<string>(p.bag.texts, p.bag, p.tag, name, text);
}

export function setMesh(node: HostNode, name: string, vertices: number[], indices: number[], flags: int32, bounds: number[]): void {
	const p = proxyOf(node, "a prop");
	arity(p.tag, name, bounds, 6);
	let floats: Vec<float32> = [];
	for (const v of vertices) { floats.push(v as float32); }
	const wide = (flags & MESH_WIDE_INDICES) !== 0;
	let narrow: Vec<uint16> = [];
	let broad: Vec<uint32> = [];
	for (const i of indices) {
		if (wide) { broad.push(i as uint32); } else { narrow.push(i as uint16); }
	}
	const data: MeshData = {
		vertices: floats,
		indices: narrow,
		wideIndices: wide ? broad : null,
		bounds: {
			min: vec3(bounds[0] as float32, bounds[1] as float32, bounds[2] as float32),
			max: vec3(bounds[3] as float32, bounds[4] as float32, bounds[5] as float32),
		},
		hasUvs: (flags & MESH_HAS_UVS) !== 0,
		hasTangents: (flags & MESH_HAS_TANGENTS) !== 0,
		hasUvB: (flags & MESH_HAS_UV_B) !== 0,
		hasSkin: (flags & MESH_HAS_SKIN) !== 0,
	};
	setCell<MeshData>(p.bag.meshes, p.bag, p.tag, name, data);
}

function childrenOf(p: Proxy3D): NeonNode {
	return (host: Host, node: HostNode, before: HostNode | null): void => {
		const inner = new Inner(host, node, getOwner());
		p.inner = inner;
		onCleanup((): void => {
			if (p.inner !== inner) { return; }
			p.inner = null;
			for (const child of p.children) { forgetMount(child); }
		});
		for (const child of p.children.slice(0)) { mountChild(child); }
	};
}

function forgetMount(p: Proxy3D): void {
	p.marker = null;
	p.dispose = null;
}

function checkUsed(p: Proxy3D): void {
	const bag = p.bag;
	for (const name of bag.given) {
		if (bag.used.indexOf(name) < 0) { throw new Error(`<${p.tag}> has no prop ${name} on the native side`); }
	}
	bag.mounted = true;
}

export function gltfMaterialsOf(urls: AssetUrl, path: string, pbr: boolean): number[] {
	const entry = gltfCache(pbr ? GltfMaterialImport.Pbr : GltfMaterialImport.Legacy).peek(urls(path));
	const data = entry === null ? null : entry.data;
	if (data === null) { throw new Error(`gltfMaterials: ${path} is not loaded; give it what useGltf's accessor answers, in a memo or a prop`); }
	return packInfos(gltfMaterials(data as GltfData));
}

const FONT_WEIGHTS: string[] = ["normal", "bold", "100", "200", "300", "400", "500", "600", "700", "800", "900"];

function fontWeightOf(value: string): FontWeight {
	if (FONT_WEIGHTS.indexOf(value) < 0) { throw new Error(`<label3d> fontWeight: ${value} is not a font weight`); }
	return value as FontWeight;
}

function fontStyleOf(value: string): FontStyle {
	if (value !== "normal" && value !== "italic") { throw new Error(`<label3d> fontStyle: ${value} is not a font style`); }
	return value as FontStyle;
}

function unpackTiles(values: number[]): Vec<AtlasTile> {
	if (values.length % 4 !== 0) { throw new Error(`<particles> frames: ${values.length} values are not whole tiles`); }
	let out: Vec<AtlasTile> = [];
	for (let i = 0; i < values.length; i += 4) {
		out.push({ u: values[i] as float32, v: values[i + 1] as float32, u2: values[i + 2] as float32, v2: values[i + 3] as float32 });
	}
	return out;
}

const FIELD = "\u001e";

// The props of a guest's appMaterial, taken when the mesh's props are read so none goes unread.
struct AppWire {
	name: Accessor<string>;
	rows: Accessor<string> | null;
	segments: Accessor<string> | null;
	block: Accessor<number[]> | null;
	textures: Accessor<string> | null;
	sampling: Accessor<number[]> | null;
}

function appWireOf(b: PropBag, name: Accessor<string>): AppWire {
	return {
		name,
		rows: b.text("material.app.rows"),
		segments: b.text("material.app.segments"),
		block: b.list("material.app.block"),
		textures: b.text("material.app.textures"),
		sampling: b.list("material.app.sampling"),
	};
}

// A guest's appMaterial, linked from the family the guest sent (void3d/appMaterialLink.ms) and drawn as the host's own:
// its block follows the guest's words, its textures load as the guest's useTexture named them.
function appSegmentsOf(wire: AppWire): AppSegments {
	if (wire.rows === null || wire.segments === null || wire.block === null) {
		throw new Error("<mesh> appMaterial: the guest sent a family without its rows, segments or block");
	}
	const family = fixedPath("mesh", "material.app.name", wire.name);
	const rows = fixedPath("mesh", "material.app.rows", wire.rows as Accessor<string>);
	const segments = fixedPath("mesh", "material.app.segments", wire.segments as Accessor<string>);
	const linked = linkAppMaterial(family, rows.split(FIELD), segments === "" ? [] : segments.split(FIELD));
	if (!linked.ok) { throw new Error(`<mesh> appMaterial: ${linked.error}`); }
	const words = wire.block as () => number[];
	let textures: Accessor<Vec<TextureId>> | null = null;
	if (wire.textures !== null) {
		if (wire.sampling === null) { throw new Error(`<mesh> appMaterial ${family}: the guest sent textures without their sampling`); }
		const listed = fixedPath("mesh", "material.app.textures", wire.textures as Accessor<string>);
		const sampling = untrack(wire.sampling as () => number[]);
		let ids: Vec<TextureId> = [];
		const each = listed === "" ? [] : listed.split(FIELD);
		for (let i = 0; i < each.length; i += 1) {
			const loaded = useTexture(each[i], { filter: (sampling[2 * i] as int32) as FilterMode, wrap: (sampling[2 * i + 1] as int32) as Wrap });
			ids.push(untrack(loaded));
		}
		textures = accessor((): Vec<TextureId> => ids);
	}
	return {
		family: linked.value,
		textures,
		words: (): Vec<float32> => {
			let out: Vec<float32> = [];
			for (const w of words()) { out.push(w as float32); }
			return out;
		},
	};
}

function fixedWhole(tag: string, name: string, read: Accessor<int32> | null): int32 {
	if (read === null) { throw new Error(`<${tag}> ${name}: the guest sent a texture without its ${name}`); }
	const first = untrack(read as () => int32);
	createRenderEffect<int32>(
		(prev: int32 | null): int32 => (read as () => int32)(),
		(value: int32, prev: int32 | null): Cleanup | null => {
			if (value !== first) { throw new Error(`<${tag}> ${name}: the guest changed it from ${first} to ${value} after the texture loaded`); }
			return null;
		},
	);
	return first;
}

function fixedPath(tag: string, name: string, read: Accessor<string>): string {
	const first = untrack(read as () => string);
	createRenderEffect<string>(
		(prev: string | null): string => (read as () => string)(),
		(path: string, prev: string | null): Cleanup | null => {
			if (path !== first) { throw new Error(`<${tag}> ${name}: the guest changed the path from ${first} to ${path} after it loaded`); }
			return null;
		},
	);
	return first;
}

function descriptionOf(packed: number[], texture: string): MaterialDescription {
	if (packed.length < DESCRIPTION_HEAD) {
		throw new Error(`<mesh> material.description: the guest sent ${packed.length} numbers, fewer than its ${DESCRIPTION_HEAD}-number head`);
	}
	let uniforms: Vec<float32> = [];
	for (let i = DESCRIPTION_HEAD; i < packed.length; i++) { uniforms.push(packed[i] as float32); }
	return {
		program: (packed[0] as int32) as Program, kind: (packed[1] as int32) as MaterialKind,
		texture: texture === "" ? null : texture,
		filter: (packed[2] as int32) as FilterMode, wrap: (packed[3] as int32) as Wrap,
		uniforms, castShadows: (packed[4] as int32) as ShadowCasting, receiveShadows: packed[5] !== 0,
		staticShadows: packed[6] !== 0, shadowCulling: (packed[7] as int32) as ShadowCulling,
	};
}

// Sets the weights a guest's GltfGraph sent (raiser/scene3d.ms packMorphWeights) on the host graph's morphs; a morph
// the guest named but has not weighted yet is left as the file has it.
function guestMorphs(names: Accessor<string>, weights: Accessor<number[]>): (graph: GltfGraph) => void {
	return (graph: GltfGraph): void => {
		const resolved = new Map<string, GltfMorph>();
		createRenderEffect<[string, number[]]>(
			(prev: [string, number[]] | null): [string, number[]] => [names(), weights()],
			(value: [string, number[]], prev: [string, number[]] | null): Cleanup | null => {
				const list = value[0] === "" ? [] : value[0].split(FIELD);
				const packed = value[1];
				let at = 0;
				for (const name of list) {
					if (at >= packed.length) { break; }
					const count = packed[at] as int32;
					const ws = packed.slice(at + 1, at + 1 + count);
					at = at + 1 + count;
					if (count === 0) { continue; }
					let morph = resolved.get(name);
					if (morph === undefined) {
						morph = graph.morph(name);
						resolved.set(name, morph as GltfMorph);
					}
					(morph as GltfMorph).setWeights(ws);
				}
				return null;
			},
		);
	};
}

function pictureShown(number: int32): MaterialId {
	const shown = (useContext(guestPictures) as Map<int32, MaterialId>).get(number);
	if (shown === undefined) { throw new Error("Mesh: its material is a RenderTexture's that is not mounted"); }
	return shown as MaterialId;
}

function materialOf(b: PropBag): (() => Accessor<MaterialId>) | null {
	const picture = b.atMount("material.picture");
	if (picture !== null) {
		return (): Accessor<MaterialId> => {
			const shown = pictureShown(picture as int32);
			return accessor((): MaterialId => shown);
		};
	}
	const described = b.list("material.description");
	if (described !== null) {
		const packed = described as Accessor<number[]>;
		const texture = b.text("material.description.texture") as Accessor<string>;
		return (): Accessor<MaterialId> => describedMaterial(accessor((): MaterialDescription => descriptionOf(packed(), texture())));
	}
	const unlit = b.flag("material.unlit");
	const kind = b.kind("material.kind");
	const doubleSided = b.flag("material.doubleSided");
	const depthTest = b.flag("material.depthTest");
	const castShadow = b.flag("material.castShadow");
	const receiveShadow = b.flag("material.receiveShadow");
	const texture = b.text("material.texture");
	const color = b.color("material.color");
	const alphaKill = b.real("material.alphaKill");
	const metalness = b.real("material.metalness");
	const roughness = b.real("material.roughness");
	const emissive = b.color("material.emissive");
	const emissiveIntensity = b.real("material.emissiveIntensity");
	const textureFilter = b.whole("material.textureFilter");
	const textureWrap = b.whole("material.textureWrap");
	const app = b.text("material.app.name");
	const appWire = app === null ? null : appWireOf(b, app as Accessor<string>);
	if (unlit === null && kind === null && doubleSided === null && depthTest === null && castShadow === null && receiveShadow === null && texture === null && color === null && alphaKill === null
		&& metalness === null && roughness === null && emissive === null && emissiveIntensity === null && app === null) {
		return null;
	}
	return (): Accessor<MaterialId> => {
		const path = texture === null ? "" : fixedPath("mesh", "material.texture", texture as Accessor<string>);
		return createMaterial({
			unlit, kind, doubleSided, depthTest, castShadow, receiveShadow, color, alphaKill, metalness, roughness, emissive, emissiveIntensity,
			appMaterial: appWire === null ? null : appSegmentsOf(appWire as AppWire),
			texture: path === "" ? null : useTexture(path, {
				filter: fixedWhole("mesh", "material.textureFilter", textureFilter) as FilterMode,
				wrap: fixedWhole("mesh", "material.textureWrap", textureWrap) as Wrap,
			}),
		});
	};
}

function filterOf(read: Accessor<int32> | null): Accessor<ShadowSamplingKind> | null {
	if (read === null) { return null; }
	const packed = read as Accessor<int32>;
	return accessor((): ShadowSamplingKind => {
		const v = packed();
		if (v === (ShadowSamplingKind.None as int32)) { return ShadowSamplingKind.None; }
		if (v === (ShadowSamplingKind.Pcf as int32)) { return ShadowSamplingKind.Pcf; }
		if (v === (ShadowSamplingKind.Pcf5 as int32)) { return ShadowSamplingKind.Pcf5; }
		throw new Error(`shadowFilter: ${v} is not a ShadowSamplingKind (None, Pcf, Pcf5)`);
	});
}

function projectionOf(read: Accessor<Vec4> | null): Accessor<CameraProjection> | null {
	if (read === null) { return null; }
	const packed = read as Accessor<Vec4>;
	return accessor((): CameraProjection => {
		const v = packed();
		if (v.x === (ProjectionKind.Perspective as number)) { return { kind: ProjectionKind.Perspective, fovY: v.y }; }
		if (v.x === (ProjectionKind.Orthographic as number)) { return { kind: ProjectionKind.Orthographic, worldPerTexel: v.y, snap: v.z !== 0 }; }
		throw new Error(`<camera3d> projection: kind ${v.x} is neither orthographic nor perspective`);
	});
}

function needed<T>(p: Proxy3D, name: string, read: Accessor<T> | null): Accessor<T> {
	if (read === null) { throw new Error(`<${p.tag}> needs ${name}`); }
	return read as Accessor<T>;
}

function localOfGuest(values: number[]): Local2D {
	arity("label", "local", values, 7);
	return {
		x: values[0] as float32, y: values[1] as float32, scaleX: values[2] as float32, scaleY: values[3] as float32,
		rotation: values[4] as float32, pivotX: values[5] as float32, pivotY: values[6] as float32,
	};
}

function pictureOf(p: Proxy3D, children: NeonNode): NeonNode {
	const b = p.bag;
	const number = b.atMount("picture") as int32;
	const pictures = useContext(guestPictures) as Map<int32, MaterialId>;
	let mine: MaterialId | null = null;
	onCleanup((): void => {
		const shown = pictures.get(number);
		if (shown !== undefined && mine !== null && shown.index === mine.index && shown.generation === mine.generation) { pictures.delete(number); }
	});
	return RenderTexture({
		width: needed<int32>(p, "width", b.whole("width")), height: needed<int32>(p, "height", b.whole("height")), children,
		ref: (made: RenderTextureHandle): void => {
			mine = made.material;
			pictures.set(number, made.material);
		},
	});
}

function labelOf(p: Proxy3D): NeonNode {
	const b = p.bag;
	const align = b.whole("textAlign");
	const local = b.list("local");
	return Label({
		text: needed<string>(p, "text", b.text("text")), size: needed<float32>(p, "size", b.real("size")), color: needed<Color>(p, "color", b.color("color")),
		maxWidth: b.real("maxWidth"),
		textAlign: align === null ? null : accessor((): Align => ((align as () => int32)()) as Align),
		local: local === null ? null : accessor((): Local2D => localOfGuest((local as () => number[])())),
	});
}

function componentOf(p: Proxy3D): NeonNode {
	const b = p.bag;
	const children = childrenOf(p);
	let made: NeonNode;
	if (p.tag === "holder") {
		made = Group({ visible: accessor<boolean>((): boolean => false), children });
	} else if (p.tag === "group") {
		made = Group({
			position: b.vector("position"), rotation: b.quat("rotation"), scale: b.vector("scale"),
			visible: b.flag("visible"), pickable: b.flag("pickable"), layers: b.bits("layers"),
			renderOrder: b.whole("renderOrder"), name: b.text("name"), children,
			onPress: b.handler("onPress"), onPressIn: b.handler("onPressIn"), onPressOut: b.handler("onPressOut"),
			onLongPress: b.handler("onLongPress"), onHoverIn: b.handler("onHoverIn"), onHoverOut: b.handler("onHoverOut"),
			onPointerMove: b.handler("onPointerMove"), onWheel: b.handler("onWheel"),
		});
	} else if (p.tag === "mesh") {
		const position = b.vector("position");
		const rotation = b.quat("rotation");
		const scale = b.vector("scale");
		const visible = b.flag("visible");
		const pickable = b.flag("pickable");
		const layers = b.bits("layers");
		const renderOrder = b.whole("renderOrder");
		const name = b.text("name");
		const geometry = b.mesh("geometry");
		const castShadow = b.flag("castShadow");
		const receiveShadow = b.flag("receiveShadow");
		const material = materialOf(b);
		const onPress = b.handler("onPress");
		const onPressIn = b.handler("onPressIn");
		const onPressOut = b.handler("onPressOut");
		const onLongPress = b.handler("onLongPress");
		const onHoverIn = b.handler("onHoverIn");
		const onHoverOut = b.handler("onHoverOut");
		const onPointerMove = b.handler("onPointerMove");
		const onWheel = b.handler("onWheel");
		made = (host: Host, parent: HostNode, before: HostNode | null): void => {
			Mesh({
				position, rotation, scale, visible, pickable, layers, renderOrder, name, children,
				geometry, castShadow, receiveShadow, material: material === null ? null : (material as () => Accessor<MaterialId>)(),
				onPress, onPressIn, onPressOut, onLongPress, onHoverIn, onHoverOut, onPointerMove, onWheel,
			})(host, parent, before);
		};
	} else if (p.tag === "gltf") {
		const position = b.vector("position");
		const rotation = b.quat("rotation");
		const scale = b.vector("scale");
		const visible = b.flag("visible");
		const pickable = b.flag("pickable");
		const layers = b.bits("layers");
		const renderOrder = b.whole("renderOrder");
		const name = b.text("name");
		const src = b.text("src");
		const pbr = b.flag("gltf.pbr");
		const edits = b.list("gltf.edits");
		const nodeNames = b.text("gltf.nodeNames");
		const nodeValues = b.list("gltf.nodes");
		const nodes = nodeNames === null || nodeValues === null ? null : accessor((): GltfNodeEdit[] =>
			unpackNodes((nodeNames as () => string)(), (nodeValues as () => number[])()));
		const morphNames = b.text("gltf.morphNames");
		const morphWeights = b.list("gltf.morphWeights");
		const graph = morphNames === null || morphWeights === null ? null
			: guestMorphs(morphNames as Accessor<string>, morphWeights as Accessor<number[]>);
		const onPress = b.handler("onPress");
		const onPressIn = b.handler("onPressIn");
		const onPressOut = b.handler("onPressOut");
		const onLongPress = b.handler("onLongPress");
		const onHoverIn = b.handler("onHoverIn");
		const onHoverOut = b.handler("onHoverOut");
		const onPointerMove = b.handler("onPointerMove");
		const onWheel = b.handler("onWheel");
		if (src === null) { throw new Error("<gltf> needs data"); }
		made = (host: Host, parent: HostNode, before: HostNode | null): void => {
			const loaded = useGltf(fixedPath("gltf", "data", src as Accessor<string>), { pbr: pbr === null ? false : untrack(pbr as () => boolean) });
			const data: Accessor<GltfData> = edits === null ? loaded
				: createMemo<GltfData>((prev: GltfData | null): GltfData => editGltf(loaded(), unpackEdits((edits as () => number[])())));
			Gltf({
				position, rotation, scale, visible, pickable, layers, renderOrder, name, children, nodes, graph, data,
				onPress, onPressIn, onPressOut, onLongPress, onHoverIn, onHoverOut, onPointerMove, onWheel,
			})(host, parent, before);
		};
	} else if (p.tag === "particles") {
		const effectText = b.text("effect");
		if (effectText === null) { throw new Error("<particles> needs an effect"); }
		const material = materialOf(b);
		if (material === null) { throw new Error("<particles> needs a material"); }
		const tiles = b.list("frames");
		const effect = createMemo<ParticleEffect>((prev: ParticleEffect | null): ParticleEffect => {
			const parsed = JSON.parse<ParticleEffect>((effectText as () => string)());
			if (!parsed.ok) { throw new Error(`<particles> effect: ${parsed.error}`); }
			return parsed.value;
		});
		const position = b.vector("position");
		const rotation = b.quat("rotation");
		const scale = b.vector("scale");
		const visible = b.flag("visible");
		const layers = b.bits("layers");
		const renderOrder = b.whole("renderOrder");
		const name = b.text("name");
		const playing = b.flag("playing");
		const paused = b.flag("paused");
		const speed = b.real("speed");
		const seed = b.bits("seed");
		made = (host: Host, parent: HostNode, before: HostNode | null): void => {
			Particles({
				position, rotation, scale, visible, layers, renderOrder, name, children, playing, paused, seed,
				speed: speed === null ? null : accessor((): float64 => (speed as () => float32)() as float64),
				effect, material: (material as () => Accessor<MaterialId>)(),
				frames: tiles === null ? null : accessor((): Vec<AtlasTile> => unpackTiles((tiles as () => number[])())),
			})(host, parent, before);
		};
	} else if (p.tag === "camera3d") {
		made = Camera3D({
			position: b.vector("position"), yaw: b.real("yaw"), pitch: b.real("pitch"),
			nearPlane: b.real("nearPlane"), farPlane: b.real("farPlane"), projection: projectionOf(b.vec4("projection")), active: b.flag("active"),
			layers: b.bits("layers"), visible: b.flag("visible"), name: b.text("name"), children,
		});
	} else if (p.tag === "directionalLight") {
		made = DirectionalLight({
			position: b.vector("position"), rotation: b.quat("rotation"), scale: b.vector("scale"),
			visible: b.flag("visible"), pickable: b.flag("pickable"), layers: b.bits("layers"),
			renderOrder: b.whole("renderOrder"), name: b.text("name"), children,
			color: b.vector("color"), intensity: b.real("intensity"),
			castShadow: b.flag("castShadow"), shadowMapSize: b.whole("shadowMapSize"), shadowBias: b.real("shadowBias"),
			shadowNormalBias: b.real("shadowNormalBias"), shadowRadius: b.real("shadowRadius"), shadowOpacity: b.real("shadowOpacity"),
			shadowFilter: filterOf(b.whole("shadowFilter")),
		});
	} else if (p.tag === "pointLight") {
		made = PointLight({
			position: b.vector("position"), rotation: b.quat("rotation"), scale: b.vector("scale"),
			visible: b.flag("visible"), pickable: b.flag("pickable"), layers: b.bits("layers"),
			renderOrder: b.whole("renderOrder"), name: b.text("name"), children,
			color: b.vector("color"), radius: b.real("radius"), intensity: b.real("intensity"),
			castShadow: b.flag("castShadow"), shadowMapSize: b.whole("shadowMapSize"), shadowBias: b.real("shadowBias"),
			shadowNormalBias: b.real("shadowNormalBias"), shadowRadius: b.real("shadowRadius"), shadowOpacity: b.real("shadowOpacity"),
			shadowFilter: filterOf(b.whole("shadowFilter")),
		});
	} else if (p.tag === "renderTexture") {
		made = pictureOf(p, children);
	} else if (p.tag === "scene2d") {
		made = Scene2D({ clear: b.color("clear"), children });
	} else if (p.tag === "label") {
		made = labelOf(p);
	} else {
		const text = b.text("text");
		if (text === null) { throw new Error("<label3d> needs text"); }
		const weight = b.text("fontWeight");
		const style = b.text("fontStyle");
		const label = Label3D({
			position: b.vector("position"), rotation: b.quat("rotation"), scale: b.vector("scale"),
			visible: b.flag("visible"), pickable: b.flag("pickable"), layers: b.bits("layers"),
			renderOrder: b.whole("renderOrder"), name: b.text("name"), children,
			text: text as Accessor<string>, size: b.real("size"), outlineWidth: b.real("outlineWidth"),
			color: b.color("color"), outlineColor: b.color("outlineColor"),
			pixelsPerUnit: b.real("pixelsPerUnit"), billboard: b.flag("billboard"),
			fontFamily: b.text("fontFamily"),
			fontWeight: weight === null ? null : accessor((): FontWeight => fontWeightOf((weight as () => string)())),
			fontStyle: style === null ? null : accessor((): FontStyle => fontStyleOf((style as () => string)())),
		});
		const faces = p.faces;
		made = faces === null ? label : (host: Host, parent: HostNode, before: HostNode | null): void => {
			runWithOwner(createOwner(), (): void => {
				setContext(fontFaceScope, faces);
				label(host, parent, before);
			});
		};
	}
	checkUsed(p);
	return made;
}

function nextMarker(p: Proxy3D): HostNode | null {
	const siblings = (p.parent as Proxy3D).children;
	for (let at = siblings.indexOf(p) + 1; at < siblings.length; at += 1) {
		const marker = siblings[at].marker;
		if (marker !== null) { return marker; }
	}
	return null;
}

function mountChild(p: Proxy3D): void {
	const inner = (p.parent as Proxy3D).inner as Inner;
	const marker = inner.host.createText("");
	place(inner.host, inner.node, marker, nextMarker(p));
	p.marker = marker;
	if (p.tag === MARKER) { return; }
	runWithOwner(inner.owner, (): void => {
		createRoot((dispose: Dispose): void => {
			p.dispose = dispose;
			componentOf(p)(inner.host, inner.node, marker);
		});
	});
}

interface Leaving {
	dispose: Dispose;
	report: (message: string) => void;
}

// A guest removes a row's nodes first to last, one call each, where an owner lets go last to first. So what holds a
// RenderTexture is let go once the guest's call is over, after the Mesh that shows it.
const leaving: Leaving[] = [];

function holdsPicture(p: Proxy3D): boolean {
	return p.tag === "renderTexture" || p.children.some(holdsPicture);
}

// The guest may place the same nodes again before their first mount has let go, as a move in a list does.
function forgetMounts(p: Proxy3D): void {
	p.inner = null;
	for (const child of p.children) {
		forgetMount(child);
		forgetMounts(child);
	}
}

function reportOf(p: Proxy3D): (message: string) => void {
	let top = p;
	while (top.parent !== null) { top = top.parent as Proxy3D; }
	for (const scene of mounted) {
		if (scene.proxy === top) { return scene.report; }
	}
	throw new Error(`<${p.tag}> left a scene that is not mounted`);
}

export function settleLeaving(): void {
	while (leaving.length > 0) {
		const left = leaving.pop() as Leaving;
		try { left.dispose(); } catch (error) { left.report(`Scene3D: ${error.message}`); }
	}
}

function unmount(p: Proxy3D): void {
	const dispose = p.dispose;
	p.dispose = null;
	if (dispose !== null) {
		if (holdsPicture(p)) {
			leaving.push({ dispose, report: reportOf(p) });
			forgetMounts(p);
		} else { dispose(); }
	}
	const marker = p.marker;
	p.marker = null;
	const parent = p.parent;
	if (marker === null || parent === null) { return; }
	const inner = (parent as Proxy3D).inner;
	if (inner !== null) { (inner as Inner).host.removeChild((inner as Inner).node, marker as HostNode); }
}

function detach(p: Proxy3D): void {
	const parent = p.parent;
	if (parent === null) { return; }
	unmount(p);
	const siblings = (parent as Proxy3D).children;
	siblings.splice(siblings.indexOf(p), 1);
	p.parent = null;
}

function free(p: Proxy3D): void {
	p.freed = true;
	for (const child of p.children) { free(child); }
	p.children = [];
}

function no3D(op: string): Error {
	return new Error(`Scene3D: ${op} does not belong in a 3D scene`);
}

export class GuestScene3D {
	proxy: Proxy3D = new Proxy3D(SCENE);
	host: Host;
	read: AssetRead;
	urls: AssetUrl;
	report: (message: string) => void;
	dispose: Dispose | null = null;
	handle: Scene3DHandle | null = null;

	constructor(read: AssetRead, urls: AssetUrl, report: (message: string) => void) {
		this.host = proxyHost();
		this.read = read;
		this.urls = urls;
		this.report = report;
	}
}

const mounted: GuestScene3D[] = [];

export function guestScenes(): Scene3DHandle[] {
	const out: Scene3DHandle[] = [];
	for (const scene of mounted) {
		const handle = scene.handle;
		if (handle !== null) { out.push(handle as Scene3DHandle); }
	}
	return out;
}

export function sceneRegion(scene: GuestScene3D): HostNode {
	return scene.proxy as unknown as HostNode;
}

// An error the guest's props raise in the host's scene (a wrong morph weight count, a renderScale out of range) goes
// to the guest program's onError and takes its scene down, as an Errored boundary does, rather than halting the host's
// reactivity under every other guest and the editor around them.
function guestFailures(scene: GuestScene3D, view: NeonNode): NeonNode {
	return Errored({
		children: view,
		fallback: (error: Accessor<Error>, reset: () => void): NeonNode => {
			scene.report(`Scene3D: ${error().message}`);
			return (host: Host, parent: HostNode, before: HostNode | null): void => {};
		},
	});
}

export function mountGuestScene(scene: GuestScene3D, area: VoidArea, marker: HostNode, sceneView: NeonNode | null, face: AreaFace | null): void {
	if (scene.dispose !== null) { throw new Error("Scene3D: the guest mounted one scene twice"); }
	const parent = area.host.parentOf(marker);
	if (parent === null) { throw new Error("Scene3D: the guest's scene marker is not in its Void"); }
	const b = scene.proxy.bag;
	const heard = b.handler("onPrecompile");
	const pictures = new Map<int32, MaterialId>();
	const kids = guestPictures.provider({ value: accessor((): Map<int32, MaterialId> | null => pictures), children: childrenOf(scene.proxy) });
	const view = sceneWithView({
		ambient: b.vector("ambient"), background: b.vec4("background"), hdr: b.flag("hdr"),
		exposure: b.real("exposure"), outlineBlend: b.real("outlineBlend"), renderScale: b.real("renderScale"),
		precompile: b.flag("precompile"), precompileBudgetMs: b.atMount("precompileBudgetMs"),
		onPrecompile: heard === null ? null : (progress: float64): void => {
			const e = eventWithoutHit("precompile");
			e.value = progress.toString();
			(heard as (e: Pointer3DEvent) => void)(e);
		},
		ref: (handle: Scene3DHandle): void => { scene.handle = handle; },
		children: assetScope.provider({
			value: accessor((): AssetRead => scene.read),
			children: assetUrlScope.provider({ value: accessor((): AssetUrl => scene.urls), children: face === null ? kids : getAreaFaceContext().provider({ value: accessor((): AreaFace | null => face), children: kids }) }),
		}),
	}, sceneView);
	checkUsed(scene.proxy);
	area.hub.enter((): void => {
		scene.dispose = createRoot((dispose: Dispose): Dispose => {
			getVoidScopeContext().provider({
				value: accessor((): VoidSpace => VoidSpace.Area),
				children: getVoidAreaContext().provider({
					value: accessor((): VoidArea | null => area),
					children: guestFailures(scene, view),
				}),
			})(area.host, parent as HostNode, marker);
			return dispose;
		});
	});
	mounted.push(scene);
}

export function closeGuestScene(scene: GuestScene3D): void {
	const at = mounted.indexOf(scene);
	if (at >= 0) { mounted.splice(at, 1); }
	const dispose = scene.dispose;
	scene.dispose = null;
	scene.handle = null;
	if (dispose !== null) { dispose(); }
	free(scene.proxy);
}

function proxyHost(): Host {
	const put = (parent: HostNode, node: HostNode, before: HostNode | null): void => {
		const p = proxyOf(parent, "insertBefore");
		const n = proxyOf(node, "insertBefore");
		for (let up: Proxy3D | null = p; up !== null; up = (up as Proxy3D).parent) {
			if (up === n) { throw new Error("insertBefore: a node cannot be placed inside itself or its own descendant"); }
		}
		if (before !== null && proxyOf(before, "insertBefore") === n) { return; }
		detach(n);
		let at = p.children.length as int32;
		if (before !== null) {
			at = p.children.indexOf(proxyOf(before, "insertBefore")) as int32;
			if (at < 0) { throw new Error("insertBefore: the reference node is not a child of the parent"); }
		}
		p.children.splice(at, 0, n);
		n.parent = p;
		if (p.inner !== null) { mountChild(n); }
	};
	return {
		createElement: (tag: string): HostNode => {
			if (tag === "view") { throw new Error("<View> belongs in <Void>, <Texture> or a 2D parent, not directly in <Scene3D>"); }
			if (TAGS.indexOf(tag) < 0) { throw no3D("<" + tag + ">"); }
			const made = new Proxy3D(tag);
			if (tag === "label3d" && getOwner() !== null) { made.faces = useContext(fontFaceScope); }
			return made as unknown as HostNode;
		},
		createText: (s: string): HostNode => {
			if (s !== "") { throw no3D("text \"" + s + "\""); }
			return new Proxy3D(MARKER) as unknown as HostNode;
		},
		setText: (node: HostNode, s: string): void => {
			proxyOf(node, "setText");
			if (s !== "") { throw no3D("text \"" + s + "\""); }
		},
		setAttr: (node: HostNode, name: string, value: string): void => { throw no3D("attribute " + name); },
		removeAttr: (node: HostNode, name: string): void => { throw no3D("attribute " + name); },
		setStyle: (node: HostNode, style: Style): void => { throw no3D("style"); },
		setStyleProp: null,
		setStyleClass: null,
		addEvent: (node: HostNode, name: string, handler: (e: NeonEvent) => void): void => {
			throw new Error(`<${proxyOf(node, "addEvent").tag}> ${name}: a guest's 3D event handlers do not cross the bridge yet`);
		},
		append: (parent: HostNode, child: HostNode): void => { put(parent, child, null); },
		insertBefore: put,
		removeChild: (parent: HostNode, node: HostNode): void => {
			const p = proxyOf(parent, "removeChild");
			const n = proxyOf(node, "removeChild");
			if (n.parent !== p) { throw new Error("removeChild: the node is not a child of the parent"); }
			detach(n);
			free(n);
		},
		parentOf: (node: HostNode): HostNode | null => {
			const up = proxyOf(node, "parentOf").parent;
			return up === null ? null : up as unknown as HostNode;
		},
		release: (node: HostNode): void => {
			const n = proxyOf(node, "release");
			if (n.parent !== null) { throw new Error("release: the node still has a parent, and removeChild frees an attached node"); }
			free(n);
		},
		nextSibling: (node: HostNode): HostNode | null => {
			const n = proxyOf(node, "nextSibling");
			const up = n.parent;
			if (up === null) { return null; }
			const kids = (up as Proxy3D).children;
			const at = kids.indexOf(n);
			return at < 0 || at + 1 >= kids.length ? null : kids[at + 1] as unknown as HostNode;
		},
		firstChild: (node: HostNode): HostNode | null => {
			const n = proxyOf(node, "firstChild");
			return n.children.length === 0 ? null : n.children[0] as unknown as HostNode;
		},
		cloneNode: null,
		voidArea: null,
		scrollTo: null,
		measureText: null,
	};
}
