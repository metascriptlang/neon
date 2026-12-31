import { Accessor, accessor } from "../../../src/core/signal";
import { createRenderEffect } from "../../../src/core/effect";
import { Cleanup } from "../../../src/core/types";
import { NeonNode } from "../../../src/render/hostTypes";
import { element } from "../../../src/macros/ui/element";
import { For, Show } from "../../../src/macros/ui/flow";
import { Void } from "../../../src/components/primitives";
import {
	Scene3D, Camera3D, DirectionalLight, Mesh, Group, Label3D, Gltf, useTexture, useGltf, createMaterial, describedMaterial, appSegments, whiteMaterialBlock,
	gltfMaterials, editGltf, GltfMaterialEdit, GltfMaterialInfo, GltfNodeEdit, Particles, GltfGraph, Pointer3DEvent, RenderTexture, RenderTextureHandle,
} from "../../../src/components/scene3d";
import { Label, Scene2D } from "../../../src/components/scene2d";
import { FontFaces } from "../../../src/render/fontFaces";
import { Align } from "../../../../void/src/void2d/textStyle";
import { ParticleEffect, ParticleSystemAsset } from "../../../../void/src/particles/asset";
import { AtlasTile } from "../../../../void/src/void3d/billboard";
import { FilterMode, Wrap } from "../../../../void/src/gpu/state";

const WHOLE: Vec<AtlasTile> = [{ u: 0, v: 0, u2: 1, v2: 1 }];
import { MATERIAL_COLOR } from "../../../../void/src/void3d/materialBlock";
import { MaterialDescription, ShadowCasting, ShadowCulling } from "../../../../void/src/void3d/materialDescription";
import { Program } from "../../../../void/src/void3d/program";
import { rgba } from "../../../../void/src/void2d/color";
import { MaterialKind } from "../../../../void/src/void3d/materialKind";
import { ShadowSamplingKind } from "../../../../void/src/void3d/shadowSamplingKind";
import { CameraProjection, ProjectionKind } from "../../../../void/src/void3d/camera";
import { vec3, eulerQuat } from "../../../../void/src/math/math3d";
import { MeshData, addBox, addPlane, addTexturedVertex, addTriangle, vertexCount } from "../../../../void/src/void3d/meshData";
import { appMaterial } from "../../../../void/src/void3d/appMaterial";
import { SurfaceIncoming } from "../../../../void/src/void3d/shader3d";
import { Vec4f, vec4f } from "../../../../void/src/shader/std";

const TILE = "examples/windowsNative/tile.png";
const GLB = "../void/tests/fixtures/gltf/texturedScene.glb";
const EMISSIVE = "tests/render/fixtures/emissive.glb";
const FLAG_MORPH = "tests/device/assets/flagMorph.glb";

function glowEdits(materials: GltfMaterialInfo[], badIndex: boolean): GltfMaterialEdit[] {
	const edits: GltfMaterialEdit[] = [];
	for (const material of materials) {
		if (material.metallic >= 1 && material.emissiveTexture) {
			edits.push({ index: material.index, pbr: false, baseTexel: 0xFF000000, emissiveStrength: 2.5 });
		} else if (material.emissiveTexture) {
			edits.push({ index: material.index, emissiveStrength: material.emissiveStrength * 2 });
		}
	}
	if (badIndex) { edits.push({ index: 9, emissiveStrength: 1 }); }
	return edits;
}

export function EditedModelContent(badIndex: boolean, turn: Accessor<float32>): NeonNode {
	const model = useGltf(EMISSIVE, { pbr: true });
	const nodes = accessor((): GltfNodeEdit[] => [
		{ name: "cube", castShadows: false, receiveShadows: false, position: vec3(0.0, 2.0, 0.0), rotation: eulerQuat(0.0, turn(), 0.0) },
	]);
	return element(<Gltf name={"edited"} data={editGltf(model(), glowEdits(gltfMaterials(model()), badIndex))} nodes={nodes} />);
}

function cube(): MeshData {
	let data = MeshData.empty();
	const made = addBox(data, { base: vec3(0.0, -0.3, 0.0), size: vec3(0.6, 0.6, 0.6), yaw: 0.0, tilt: 0.0,
		color: { red: 1.0, green: 0.5, blue: 0.25, alpha: 1.0 } });
	if (!made.ok) { throw new Error("cube: " + made.error.toString()); }
	return data;
}

function floor(): MeshData {
	let data = MeshData.empty();
	const made = addPlane(data, 10.0, { red: 0.08, green: 0.09, blue: 0.14, alpha: 1.0 });
	if (!made.ok) { throw new Error("floor: " + made.error.toString()); }
	return data;
}

function Card(): NeonNode {
	const art = useTexture(TILE, { filter: FilterMode.Nearest, wrap: Wrap.Repeat });
	const paint = createMaterial({
		unlit: accessor((): boolean => true), texture: art,
		kind: accessor((): MaterialKind => MaterialKind.AlphaKill), alphaKill: accessor((): float32 => 0.05),
	});
	return element(<Mesh name={"card"} geometry={floor()} material={paint()} />);
}

struct GlowBlock {
	glow: Vec4f;
}

struct GlowBindings {
	glowParams: GlowBlock;
}

function glowing(surface: SurfaceIncoming, b: GlowBindings): SurfaceIncoming {
	return {
		normal: surface.normal, position: surface.position,
		albedo: surface.albedo * b.glowParams.glow.w, alpha: surface.alpha,
		emission: b.glowParams.glow.xyz,
	};
}

appMaterial(glowFamily, ["lit"], [glowing]);

export const GLOW_WEIGHT: float32 = 0.25;

function Glow(): NeonNode {
	const paint = createMaterial({
		appMaterial: appSegments<GlowBlock>(glowFamily, accessor((): GlowBlock => ({ glow: vec4f(1.0, 0.5, 0.0, GLOW_WEIGHT) }))),
	});
	return element(<Mesh name={"glow"} geometry={floor()} material={paint()} />);
}

function Board(): NeonNode {
	const model = useGltf(GLB);
	return element(<Gltf name={"board"} data={model()} />);
}

export const TABLE_FOV_Y: float32 = 0.54;

export function GraphContent(items: Accessor<string[]>, height: Accessor<float32>): NeonNode {
	return element(<>
		<Camera3D position={vec3(0.0, 4.0, 9.0)} pitch={0.4}
			projection={accessor((): CameraProjection => ({ kind: ProjectionKind.Perspective, fovY: TABLE_FOV_Y }))} />
		<DirectionalLight name={"sun"} rotation={eulerQuat(1.0, 2.4, 0.0)} castShadow={true} shadowFilter={ShadowSamplingKind.Pcf5} />
		{For({ each: items, children: (item: string, index: Accessor<number>): NeonNode => element(
			<Group name={item} position={vec3(index() as float32, height(), 0.0)}>
				<Group name={item + "-arm"} position={vec3(0.0, 0.5, 0.0)} />
			</Group>
		) })}
	</>);
}

export function DrawnContent(items: Accessor<string[]>, height: Accessor<float32>): NeonNode {
	const box = cube();
	const ground = floor();
	return element(<>
		<Camera3D position={vec3(0.0, 4.0, 9.0)} pitch={0.4} />
		<DirectionalLight name={"sun"} rotation={eulerQuat(1.0, 2.4, 0.0)} castShadow={true} />
		<Mesh name={"floor"} geometry={ground} receiveShadow={true} />
		{For({ each: items, children: (item: string, index: Accessor<number>): NeonNode => element(
			<Group name={item} position={vec3(index() as float32, height(), 0.0)}>
				<Mesh name={item + "-cube"} geometry={box} castShadow={true} />
			</Group>
		) })}
		<Label3D name={"title"} text="Alloium" position={vec3(0.0, 2.6, 0.0)} billboard={true}
			outlineWidth={1.0} outlineColor={rgba(0.0, 0.0, 0.0, 1.0)} color={rgba(1.0, 0.9, 0.6, 1.0)} />
	</>);
}

export function CameraContent(x: Accessor<float32>, pressed: (e: Pointer3DEvent) => void, moved: (e: Pointer3DEvent) => void, movedAround: (e: Pointer3DEvent) => void): NeonNode {
	return element(<>
		<Camera3D active={true} position={vec3(x(), 0.0, 9.0)} />
		<Group onPointerMove={movedAround}>
			<Mesh name={"card"} geometry={cube()} onPress={pressed} onPointerMove={moved} />
		</Group>
	</>);
}

export function TableContent(): NeonNode {
	return element(<>
		<Camera3D position={vec3(0.0, 4.0, 9.0)} pitch={0.4} />
		<Card />
		<Glow />
		<Board />
	</>);
}

const LABEL_FONT = "tests/ios/voidArea/assets/font.ttf";

export function FontLabelContent(family: string): NeonNode {
	return element(<FontFaces faces={[{ family: "Card", src: LABEL_FONT, weight: "600" }]}>
		{InScene(element(<Label3D name={"titled"} text={"A"} fontFamily={family} fontWeight={"600"} />))}
	</FontFaces>);
}

export function PlainLabelContent(): NeonNode { return element(<Label3D name={"plain"} text="plain label" />); }

export function InScene(content: NeonNode): NeonNode {
	return element(<Void>
		<Scene3D ambient={vec3(0.2, 0.2, 0.3)}>{content}</Scene3D>
	</Void>);
}

export function shadowDescription(red: float32): MaterialDescription {
	let uniforms = whiteMaterialBlock();
	uniforms[MATERIAL_COLOR] = red;
	return {
		...MaterialDescription.of(Program.Lit, MaterialKind.Opaque), uniforms,
		castShadows: ShadowCasting.Only, receiveShadows: false, shadowCulling: ShadowCulling.None,
	};
}

export function ShadowContent(red: Accessor<float32>): NeonNode {
	const shadow = describedMaterial(accessor((): MaterialDescription => shadowDescription(red())));
	return element(<Mesh name={"shadow"} geometry={floor()} material={shadow()} />);
}

export function RibbonContent(): NeonNode {
	const paint = createMaterial({ kind: accessor((): MaterialKind => MaterialKind.Add), depthTest: accessor((): boolean => false) });
	return element(<Mesh name={"ribbon"} geometry={floor()} material={paint()} />);
}

const SPARK = "tests/device/assets/green.png";

function sparkDescription(): MaterialDescription {
	return {
		...MaterialDescription.of(Program.ParticleVisual, MaterialKind.Add),
		texture: SPARK, filter: FilterMode.Linear, wrap: Wrap.Clamp, uniforms: [1, 1, 1, 1, 1, 0, 1, 0],
	};
}

export function ParticlesContent(): NeonNode {
	const spark = describedMaterial(accessor((): MaterialDescription => sparkDescription()));
	const base = ParticleSystemAsset.defaults();
	const effect: ParticleEffect = { systems: [{ ...base, main: { ...base.main, maxParticles: 16 } }] };
	return element(<Group name={"sparks"}>
		<Particles name={"spark"} effect={effect} material={spark()} frames={WHOLE} />
	</Group>);
}

function Cutout(): NeonNode {
	const paint = createMaterial({ kind: accessor((): MaterialKind => MaterialKind.AlphaKill) });
	return element(<Mesh name={"cutout"} geometry={floor()} material={paint()} />);
}

export function GlowingContent(): NeonNode {
	const paint = createMaterial({ emissive: accessor(() => rgba(1.0, 1.0, 1.0, 1.0)) });
	return element(<Mesh name={"glow"} geometry={floor()} material={paint()} />);
}

export function WarmedScene(warming: Accessor<boolean>, budget: float64, heard: (progress: float64) => void): NeonNode {
	return element(<Show when={warming()}>
		<Void>
			<Scene3D precompile={true} precompileBudgetMs={budget} onPrecompile={heard}>
				<Camera3D active={true} position={vec3(0.0, 2.0, 9.0)} />
				{BareContent()}
				<Cutout />
			</Scene3D>
		</Void>
	</Show>);
}

export function ScaledScene(scale: float32): NeonNode {
	return element(<Void>
		<Scene3D renderScale={scale}>{BareContent()}</Scene3D>
	</Void>);
}

// The flag node's two morph targets, weighted once the weights are not empty: one source for a guest and the host.
export function MorphFlagContent(weights: Accessor<number[]>): NeonNode {
	const model = useGltf(FLAG_MORPH);
	return element(<Gltf name={"flag"} data={model()} graph={(g: GltfGraph): void => {
		createRenderEffect<number[]>((prev: number[] | null): number[] => weights(), (next: number[], prev: number[] | null): Cleanup | null => {
			if (next.length > 0) { g.morph("flag").setWeights(next); }
			return null;
		});
	}} />);
}

export function BareContent(): NeonNode {
	return element(<Mesh name={"bare"} geometry={floor()} />);
}

const INK = rgba(0.0, 0.0, 0.0, 1.0);
const PICTURE_WIDTH = 128;
const PICTURE_HEIGHT = 64;

function pictureQuad(rowsFromTop: boolean): MeshData {
	let mesh = MeshData.withUvs();
	const first = mesh.vertexCount();
	for (const [x, y] of [[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]]) {
		const made = addTexturedVertex(mesh, vec3((x * 4.0 - 2.0) as float32, (1.0 - y * 2.0) as float32, 0.0), vec3(0.0, 0.0, 1.0),
			{ u: x as float32, v: (rowsFromTop ? y : 1.0 - y) as float32 }, { red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0 });
		if (!made.ok) { throw new Error(`the picture's quad: ${made.error}`); }
	}
	for (const [b, c] of [[2, 1], [3, 2]]) {
		const made = addTriangle(mesh, first, (first + b) as int32, (first + c) as int32);
		if (!made.ok) { throw new Error(`the picture's quad: ${made.error}`); }
	}
	return mesh;
}

interface PictureProps {
	top: Accessor<string>;
	width: Accessor<int32>;
	y?: float32 | null;
}

function Picture(props: PictureProps & { made: (handle: RenderTextureHandle) => void }): NeonNode {
	return <RenderTexture width={props.width()} height={PICTURE_HEIGHT} ref={props.made}>
		<Scene2D clear={rgba(0.0, 0.0, 0.0, 0.0)}>
			<Label text={props.top()} size={20.0} color={INK} maxWidth={PICTURE_WIDTH} textAlign={Align.Center} />
			<Label text="II" size={20.0} color={INK} maxWidth={PICTURE_WIDTH} textAlign={Align.Right}
				local={{ x: 0.0, y: 32.0, scaleX: 1.0, scaleY: 1.0, rotation: 0.0, pivotX: 0.0, pivotY: 0.0 }} />
		</Scene2D>
	</RenderTexture>;
}

function Words(props: PictureProps): NeonNode {
	let made: RenderTextureHandle | null = null;
	return <>
		<Picture top={props.top()} width={props.width()} made={(handle: RenderTextureHandle): void => { made = handle; }} />
		<Mesh name="words" geometry={pictureQuad((made as RenderTextureHandle).rowsFromTop)} material={(made as RenderTextureHandle).material}
			position={vec3(0.0, props.y ?? 0.0, 0.0)} />
	</>;
}

function OnWhite(props: { children: NeonNode }): NeonNode {
	return <Void style={{ flex: 1 }}>
		<Scene3D background={{ x: 1.0, y: 1.0, z: 1.0, w: 1.0 }}>
			<Camera3D position={vec3(0.0, 0.0, 5.0)} />
			{props.children}
		</Scene3D>
	</Void>;
}

export function PictureScene(top: Accessor<string>, width: Accessor<int32>): NeonNode {
	return element(<OnWhite><Words top={top()} width={width()} /></OnWhite>);
}

export function ShownPicture(top: Accessor<string>, width: Accessor<int32>, shown: Accessor<boolean>): NeonNode {
	return element(<OnWhite><Show when={shown()}><Words top={top()} width={width()} /></Show></OnWhite>);
}

export function OrphanedPicture(top: Accessor<string>, width: Accessor<int32>, shown: Accessor<boolean>): NeonNode {
	let made: RenderTextureHandle | null = null;
	return element(<OnWhite>
		<Show when={shown()}><Picture top={top()} width={width()} made={(handle: RenderTextureHandle): void => { made = handle; }} /></Show>
		<Mesh name="words" geometry={pictureQuad((made as RenderTextureHandle).rowsFromTop)} material={(made as RenderTextureHandle).material} />
	</OnWhite>);
}

export function PictureList(names: Accessor<string[]>, width: Accessor<int32>): NeonNode {
	return element(<OnWhite>
		<For each={names()}>{(name: string, at: Accessor<number>): NeonNode => <Words top={name} width={width()} y={name === "a" ? 1.0 : -1.0} />}</For>
	</OnWhite>);
}

export function LooseSceneContent(): NeonNode {
	return element(<Scene2D><Label text="lost" size={20.0} color={INK} /></Scene2D>);
}
