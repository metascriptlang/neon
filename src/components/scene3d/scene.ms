import { Accessor, accessor, untrack } from "../../core/signal";
import { createRenderEffect } from "../../core/effect";
import { Cleanup } from "../../core/types";
import { onCleanup } from "../../core/cleanup";
import { useContext } from "../../render/context";
import { VoidSpace, getVoidScopeContext, getVoidAreaContext, useVoidSpace } from "../../render/voidScope";
import { layerAnchor } from "../../render/voidLayer";
import { AreaImage } from "../../platform/void/areaImage";
import { ImageMaker, getAreaImageContext } from "../../platform/void/areaScope";
import { AreaLayer } from "../../render/voidAreaHandle";
import { Host, HostNode, NeonNode, VoidArea } from "../../render/hostTypes";
import { Vec3, Vec4 } from "../../../../void/src/math/math3d";
import { VERTEX_UNIFORM_LENGTH, LIGHT_UNIFORM_LENGTH } from "../../../../void/src/void3d/gpu3d";
import { DrawContext, DrawItem, releaseMaterial, closeContext, buryDoomed } from "../../../../void/src/void3d/draw";
import { FilterMode } from "../../../../void/src/gpu/state";
import {
	ForwardRenderer, ForwardError, create, createHdrWhere, prepareFrame, recompose, precompileFrame, drawOverScreen, drawOverScreenScaled, endPrepared, closeForward,
	setOutlineBlend, setOutlineSettings, setBloom,
} from "../../../../void/src/void3d/forwardRenderer";
import {
	ToneMode, setToneMode, setCameraView, setCameraPosition, setExposure, setElapsedTime, attachShadow, attachSpotShadow,
	attachCubeShadow, markChanged,
} from "../../../../void/src/void3d/renderer";
import { BloomSettings } from "../../../../void/src/void3d/bloom";
import { DirShadowMap, ShadowSamplingKind, closeDirShadow } from "../../../../void/src/void3d/dirShadowMap";
import { ForwardOutlineSettings, defaults, valid, FORWARD_OUTLINE_BLOCKS } from "../../../../void/src/void3d/forwardOutline";
import { SHADOW_CASTERS_MAX } from "../../../../void/src/void3d/gpu3d";
import { fits, GROWING_POOL_LIMIT } from "../../../../void/src/void3d/uniformPool";
import { PixelFormat, contextGeneration, formatRenderable } from "../../../../void/src/gpu/door";
import { Scene3D as VoidScene3D, NodeId3D, LightError, closeScene, setAmbient, refresh, collectLights } from "../../../../void/src/void3d/scene";
import { resolve, writeCameraBlock } from "../../../../void/src/void3d/camera";
import { Scene3DHandle, SceneState, LightShadow, LightSlot, SCENE_UNIFORM_INITIAL, mountOwned, mountSceneChildren, viewCamera, valueOr } from "./core";
import { runBeforeRefresh, closeLeftTargets } from "./core";
import { useVoidClock } from "../../render/voidClock";
import { NeonEvent } from "../../render/event";
import { createPointer3D, providePointer } from "./pointer";

export interface Scene3DProps {
	ambient?: Accessor<Vec3> | null;
	outlineBlend?: Accessor<float32> | null;
	outlineSettings?: Accessor<ForwardOutlineSettings> | null;
	hdr?: Accessor<boolean> | null;
	background?: Accessor<Vec4> | null;
	bloom?: Accessor<BloomSettings | null> | null;
	toneMapping?: Accessor<ToneMode> | null;
	exposure?: Accessor<float32> | null;
	// The fraction of the area's pixels per axis the scene renders at, stretched to fill it; what void2d draws over it
	// stays at full size. Godot's scaling_3d_scale; 1.0 on every platform unless the app asks.
	renderScale?: Accessor<float32> | null;
	// While it reads true the scene draws nothing and each frame builds the programs its draws need, for at most
	// precompileBudgetMs, as PlayCanvas' AppBase.precompile; onPrecompile hears the built fraction, 1 once none is left.
	precompile?: Accessor<boolean> | null;
	precompileBudgetMs?: float64 | null;
	onPrecompile?: ((progress: float64) => void) | null;
	onPressMissed?: ((e: NeonEvent) => void) | null;
	ref?: ((handle: Scene3DHandle) => void) | null;
	children?: NeonNode | null;
}

function renderScaleOf(read: Accessor<float32> | null): float32 {
	if (read === null) { return 1.0; }
	const scale = (read as () => float32)();
	if (!(scale > 0.0 && scale <= 1.0)) { throw new Error(`Scene3D: renderScale ${scale} is outside (0, 1]`); }
	return scale;
}

export const PRECOMPILE_BUDGET_MS: float64 = 5.0;

function precompileBudgetOf(budget: float64 | null): float64 {
	const ms = budget === null ? PRECOMPILE_BUDGET_MS : budget as float64;
	if (!(Number.isFinite(ms) && ms >= 0.0)) { throw new Error(`Scene3D: precompileBudgetMs ${ms} is not a finite count of milliseconds`); }
	return ms;
}

function slotIndex(slot: LightSlot): int32 {
	return match (slot) {
		LightSlot.Sun => 0,
		LightSlot.Spot => 1,
		LightSlot.Cube => 2,
	};
}

interface ShadowCaster {
	light: NodeId3D;
	slot: LightSlot;
	shadow: LightShadow;
}

function slotLights(slot: LightSlot): string {
	return match (slot) {
		LightSlot.Sun => "directional",
		LightSlot.Spot => "spot",
		LightSlot.Cube => "point, rectangle and capsule",
	};
}

function unlikeProp(a: LightShadow, b: LightShadow): string | null {
	if (a.mapSize !== b.mapSize) { return "shadowMapSize"; }
	if (a.bias !== b.bias) { return "shadowBias"; }
	if (a.normalBias !== b.normalBias) { return "shadowNormalBias"; }
	if (a.radius !== b.radius) { return "shadowRadius"; }
	if (a.opacity !== b.opacity) { return "shadowOpacity"; }
	return a.filter !== b.filter ? "shadowFilter" : null;
}

// Void draws the casters of one slot into one map with one set of settings. Checked when a frame is prepared, because one
// update reaches the lights one after the other: a shadow handed to another light has two casters in between.
function checkCasters(casters: readonly ShadowCaster[]): void {
	for (const caster of casters) {
		const first = casters.find((c: ShadowCaster): boolean => c.slot === caster.slot) as ShadowCaster;
		if (caster.slot === LightSlot.Sun && first.light !== caster.light) {
			throw new Error("Light: only one directional Light casts shadows in a Scene3D");
		}
		const prop = unlikeProp(first.shadow, caster.shadow);
		if (prop !== null) {
			throw new Error(`Light: the ${slotLights(caster.slot)} Lights that cast shadows in a Scene3D share one shadow map, so ${prop} must be the same on each`);
		}
	}
}

function lightsRefusal(error: LightError): string {
	const most = (slot: LightSlot): string => `Light: at most ${SHADOW_CASTERS_MAX} of a Scene3D's ${slotLights(slot)} Lights cast shadows at once`;
	return match (error) {
		LightError.TooManyShadowedSpots => most(LightSlot.Spot),
		LightError.TooManyCubeCasters => most(LightSlot.Cube),
		_ => "Scene3D: collectLights failed: " + error.toString(),
	};
}

function writeShadow(map: DirShadowMap, settings: LightShadow): void {
	map.size = settings.mapSize;
	map.bias = settings.bias;
	map.normalBias = settings.normalBias;
	map.opacity = settings.opacity;
	map.samplingKind = settings.filter;
	map.pcfScale = settings.filter === ShadowSamplingKind.Pcf5 ? 1.0 : settings.radius;
}

function validBloom(settings: BloomSettings): boolean {
	return Number.isFinite(settings.intensity) && settings.intensity >= 0.0 && settings.maxMipDimension >= 4 &&
		settings.highPassFrequency > 0.0 && settings.lowFrequencyBoostCurvature < 1.0;
}

export function Scene3D(props: Scene3DProps): NeonNode {
	return sceneWithView(props, null);
}

export function sceneWithView(props: Scene3DProps, view: NeonNode | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		if (useVoidSpace() !== VoidSpace.Area) { throw new Error("Scene3D: mount directly within Void, outside another Scene3D"); }
		mountOwned((): void => {
			const opened = useContext(getVoidAreaContext());
			if (opened === null) { throw new Error("Scene3D: the Void area did not provide its frame"); }
			const anchor = layerAnchor(opened as VoidArea, host, parent, before);
			const area = (opened as VoidArea).hub;
			const context = DrawContext.withGrowingUniforms(SCENE_UNIFORM_INITIAL);
			const scene = VoidScene3D.create(context);
			const hdr = props.hdr === null ? false : untrack(props.hdr as () => boolean);
			if (props.bloom !== null && !hdr) {
				closeScene(scene);
				closeContext(context);
				throw new Error("Scene3D: bloom needs hdr");
			}
			const clear: Vec4 = props.background === null ? { x: 0.0, y: 0.0, z: 0.0, w: 0.0 } : untrack(props.background as () => Vec4);
			if (!Number.isFinite(clear.x) || !Number.isFinite(clear.y) || !Number.isFinite(clear.z) || !Number.isFinite(clear.w)) {
				closeScene(scene);
				closeContext(context);
				throw new Error("Scene3D: background must be finite rgba");
			}
			const made: Result<ForwardRenderer, ForwardError> = hdr ?
				ForwardRenderer.createHdrWhere(context, clear, true) : ForwardRenderer.create(context, clear);
			if (!made.ok) {
				closeScene(scene);
				closeContext(context);
				throw new Error("Scene3D: ForwardRenderer.create failed: " + made.error.toString());
			}
			const renderer = made.value;
			let deviceChecked = !hdr;
			const imageMaker = useContext(getAreaImageContext());
			const image: AreaImage | null = imageMaker === null ? null : (imageMaker as ImageMaker)(anchor);
			const invalidate = (): void => { area.handle.requestFrame(); };
			const handle: Scene3DHandle = { context: context, scene: scene, camera: null, renderer: renderer, invalidate: invalidate };
			const maps: (DirShadowMap | null)[] = [null, null, null];
			const casters: ShadowCaster[] = [];
			const dropShadow = (slot: LightSlot): void => {
				const at = slotIndex(slot);
				const held = maps[at];
				if (held === null) { return; }
				if (slot === LightSlot.Sun) { attachShadow(renderer.core, null); }
				else if (slot === LightSlot.Spot) { attachSpotShadow(renderer.core, null); }
				else { attachCubeShadow(renderer.core, null); }
				closeDirShadow(held);
				maps[at] = null;
			};
			const shadowOf = (light: NodeId3D, slot: LightSlot, settings: LightShadow | null): void => {
				if (renderer.closed) { return; }
				const known = casters.findIndex((c: ShadowCaster): boolean => c.light === light);
				if (settings === null) {
					if (known < 0) { return; }
					casters.splice(known, 1);
					const left = casters.find((c: ShadowCaster): boolean => c.slot === slot);
					const map = maps[slotIndex(slot)];
					if (left === null) { dropShadow(slot); }
					else if (map !== null) { writeShadow(map, left.shadow); }
					markChanged(renderer.core);
					invalidate();
					return;
				}
				const at = slotIndex(slot);
				let held = maps[at];
				if (held === null) {
					const created = slot === LightSlot.Sun ? DirShadowMap.create(context, settings.mapSize) :
						slot === LightSlot.Spot ? DirShadowMap.createSpot(context, settings.mapSize) :
						DirShadowMap.createCube(context, settings.mapSize);
					if (!created.ok) { throw new Error("Light: castShadow failed: " + created.error.toString()); }
					if (slot === LightSlot.Sun) { attachShadow(renderer.core, created.value); }
					else if (slot === LightSlot.Spot) { attachSpotShadow(renderer.core, created.value); }
					else { attachCubeShadow(renderer.core, created.value); }
					held = created.value;
					maps[at] = held;
				}
				if (known < 0) { casters.push({ light, slot, shadow: settings }); }
				else { casters[known].shadow = settings; }
				writeShadow(held, settings);
				markChanged(renderer.core);
				invalidate();
			};
			const state: SceneState = {
				handle: handle, defaultMaterial: null, cameras: [], geometries: [], invalidate: invalidate, beforeRefresh: [], leftTargets: [], cameraFollowers: [],
				shadowMaterials: [null, null, null, null], shadowOf: shadowOf,
			};
			if (hdr) { setToneMode(renderer.core, ToneMode.Filmic); }
			let items: Vec<DrawItem> = [];
			let cameraBlock: Vec<float32> = new Array(VERTEX_UNIFORM_LENGTH);
			let lightBlock: Vec<float32> = new Array(LIGHT_UNIFORM_LENGTH);
			let prepared = false;
			let preparedAt: int32 = -1;
			let unspentSeconds: float64 = 0.0;
			const wakeTime = useVoidClock(
				(): boolean => !renderer.closed && renderer.core.readsTime,
				(seconds: float64): void => { unspentSeconds += seconds; },
			);
			const pointer = createPointer3D(state, area.handle, props.onPressMissed);
			let screenWidth: int32 = 0;
			let screenHeight: int32 = 0;
			let scaled = false;
			renderScaleOf(props.renderScale);
			const precompileBudget = precompileBudgetOf(props.precompileBudgetMs);
			let mostHeld: int32 = 0;
			let heard: float64 = -1.0;
			const precompiled = (held: int32): void => {
				if (held > mostHeld) { mostHeld = held; }
				const progress = mostHeld === 0 ? 1.0 : 1.0 - (held as float64) / (mostHeld as float64);
				if (held > 0) { invalidate(); }
				if (progress === heard || props.onPrecompile === null) { return; }
				heard = progress;
				(props.onPrecompile as (progress: float64) => void)(progress);
			};
			const layer: AreaLayer = {
				anchor,
				layout: (pixelWidth: int32, pixelHeight: int32): void => {},
				prepare: (pixelWidth: int32, pixelHeight: int32): void => {
					prepared = false;
					const scale = renderScaleOf(props.renderScale);
					screenWidth = pixelWidth;
					screenHeight = pixelHeight;
					scaled = scale < 1.0;
					const width = scaled ? Math.max(1, Math.round(pixelWidth * scale)) as int32 : pixelWidth;
					const height = scaled ? Math.max(1, Math.round(pixelHeight * scale)) as int32 : pixelHeight;
					if (!deviceChecked) {
						if (!formatRenderable(PixelFormat.Rgba16f)) { throw new Error("Scene3D: hdr needs a device that renders Rgba16f"); }
						deviceChecked = true;
					}
					const precompiles = props.precompile !== null && (props.precompile as () => boolean)();
					const asked = area.framesAsked();
					setElapsedTime(renderer.core, unspentSeconds);
					if (!precompiles && asked === preparedAt && recompose(renderer, width, height)) {
						prepared = true;
						wakeTime();
						return;
					}
					preparedAt = -1;
					runBeforeRefresh(state, pixelWidth, pixelHeight);
					refresh(scene, items);
					checkCasters(casters);
					const lights = collectLights(scene, lightBlock);
					if (!lights.ok) { throw new Error(lightsRefusal(lights.error)); }
					const world = viewCamera(handle);
					if (!world.ok) { throw new Error("Scene3D: the active camera has no world pose: " + world.error.toString()); }
					const view = world.value.resolve(width, height);
					if (!view.ok) { throw new Error("Scene3D: the active camera does not resolve: " + view.error.toString()); }
					view.value.writeCameraBlock(cameraBlock);
					setCameraView(renderer.core, view.value);
					setCameraPosition(renderer.core, view.value.eye);
					const buried = buryDoomed(context, contextGeneration());
					unspentSeconds = 0.0;
					if (precompiles) {
						const step = precompileFrame(renderer, items, cameraBlock, lightBlock, width, height, precompileBudget, scene.itemCulls);
						if (!step.ok) { throw new Error("Scene3D: precompileFrame failed: " + step.error.toString()); }
						precompiled(step.value);
						if (image !== null) { (image as AreaImage).hide(); }
						return;
					}
					const frame = prepareFrame(renderer, items, cameraBlock, lightBlock, width, height, scene.itemCulls);
					if (!frame.ok) { throw new Error("Scene3D: prepareFrame failed: " + frame.error.toString()); }
					prepared = true;
					preparedAt = asked;
					wakeTime();
				},
				draw: (): void => {
					if (!prepared) { return; }
					prepared = false;
					if (image !== null && !(image as AreaImage).skipped()) {
						endPrepared(renderer);
						(image as AreaImage).show(renderer.colorTarget);
					} else if (scaled) { drawOverScreenScaled(renderer, screenWidth, screenHeight, FilterMode.Linear); }
					else { drawOverScreen(renderer); }
				},
				hit: pointer.hit,
				keepsFinger: pointer.keepsFinger,
			};
			const unregister = area.addLayer(layer);
			onCleanup((): void => {
				unregister();
				dropShadow(LightSlot.Sun);
				dropShadow(LightSlot.Spot);
				dropShadow(LightSlot.Cube);
				if (image !== null) { (image as AreaImage).close(); }
				closeForward(renderer);
				state.invalidate();
				handle.camera = null;
				closeScene(scene);
				const material = state.defaultMaterial;
				if (material !== null) {
					const released = releaseMaterial(context, material);
					if (!released.ok) { throw new Error("Scene3D: releaseMaterial failed: " + released.error.toString()); }
					state.defaultMaterial = null;
				}
				for (let i = 0; i < state.shadowMaterials.length; i++) {
					const variant = state.shadowMaterials[i];
					if (variant === null) { continue; }
					const released = releaseMaterial(context, variant);
					if (!released.ok) { throw new Error("Scene3D: releaseMaterial failed: " + released.error.toString()); }
					state.shadowMaterials[i] = null;
				}
				closeContext(context);
				closeLeftTargets(state);
			});
			if (props.outlineBlend !== null || props.outlineSettings !== null) {
				createRenderEffect<[float32, ForwardOutlineSettings]>(
					(prev: [float32, ForwardOutlineSettings] | null): [float32, ForwardOutlineSettings] => [
						valueOr<float32>(props.outlineBlend, 0.0),
						valueOr<ForwardOutlineSettings>(props.outlineSettings, ForwardOutlineSettings.defaults()),
					],
					(value: [float32, ForwardOutlineSettings], prev: [float32, ForwardOutlineSettings] | null): Cleanup | null => {
						const blend = value[0];
						const settings = value[1];
						if (!Number.isFinite(blend) || blend < 0.0 || blend > 1.0) {
							throw new Error("Scene3D: outlineBlend must be finite and in [0,1]");
						}
						if (!settings.valid()) { throw new Error("Scene3D: invalid outlineSettings"); }
						if (blend > 0.0 && renderer.outline === null && !context.uniforms.fits(FORWARD_OUTLINE_BLOCKS).ok) {
							throw new Error(`Scene3D: outlineBlend needs additional uniform capacity (the scene's uniform pool has ${context.uniforms.used} of ${GROWING_POOL_LIMIT} floats reserved)`);
						}
						setOutlineSettings(renderer, settings);
						setOutlineBlend(renderer, blend);
						state.invalidate();
						return null;
					},
				);
			}
			if (props.hdr !== null) {
				createRenderEffect<boolean>(
					(prev: boolean | null): boolean => (props.hdr as () => boolean)(),
					(value: boolean, prev: boolean | null): Cleanup | null => {
						if (value !== hdr) { throw new Error("Scene3D: hdr is fixed at mount; remount the Scene3D to change it"); }
						return null;
					},
				);
			}
			if (props.background !== null) {
				createRenderEffect<Vec4>(
					(prev: Vec4 | null): Vec4 => (props.background as () => Vec4)(),
					(value: Vec4, prev: Vec4 | null): Cleanup | null => {
						if (value !== clear) { throw new Error("Scene3D: background is fixed at mount; remount the Scene3D to change it"); }
						return null;
					},
				);
			}
			if (props.bloom !== null) {
				createRenderEffect<BloomSettings | null>(
					(prev: BloomSettings | null | null): BloomSettings | null => (props.bloom as () => BloomSettings | null)(),
					(value: BloomSettings | null, prev: BloomSettings | null | null): Cleanup | null => {
						if (value !== null && !validBloom(value as BloomSettings)) { throw new Error("Scene3D: invalid bloom settings"); }
						setBloom(renderer, value);
						state.invalidate();
						return null;
					},
				);
			}
			if (props.precompile !== null) {
				createRenderEffect<boolean>(
					(prev: boolean | null): boolean => (props.precompile as () => boolean)(),
					(value: boolean, prev: boolean | null): Cleanup | null => {
						if (value) { mostHeld = 0; heard = -1.0; }
						state.invalidate();
						return null;
					},
				);
			}
			if (props.toneMapping !== null) {
				createRenderEffect<ToneMode>(
					(prev: ToneMode | null): ToneMode => (props.toneMapping as () => ToneMode)(),
					(value: ToneMode, prev: ToneMode | null): Cleanup | null => { setToneMode(renderer.core, value); state.invalidate(); return null; },
				);
			}
			if (props.exposure !== null) {
				createRenderEffect<float32>(
					(prev: float32 | null): float32 => (props.exposure as () => float32)(),
					(value: float32, prev: float32 | null): Cleanup | null => {
						if (!Number.isFinite(value) || !(value > 0.0)) { throw new Error("Scene3D: exposure must be a finite multiplier above 0"); }
						setExposure(renderer.core, Math.log(value) as float32);
						state.invalidate();
						return null;
					},
				);
			}
			if (props.ambient !== null) {
				const ambient = props.ambient as () => Vec3;
				createRenderEffect<Vec3>(
					(prev: Vec3 | null): Vec3 => ambient(),
					(value: Vec3, prev: Vec3 | null): Cleanup | null => { setAmbient(scene, value); state.invalidate(); return null; },
				);
			}
			if (props.ref !== null) { (props.ref as (value: Scene3DHandle) => void)(handle); }
			state.invalidate();
			const children = props.children;
			if (children !== null) { mountSceneChildren(state, providePointer(pointer, children), false); }
			if (view !== null) { mountSceneChildren(state, providePointer(pointer, view as NeonNode), true); }
		});
	};
}
