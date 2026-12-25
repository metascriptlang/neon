import { Accessor, untrack } from "../../core/signal";
import { createRenderEffect } from "../../core/effect";
import { Cleanup } from "../../core/types";
import { onCleanup } from "../../core/cleanup";
import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import { useVoidClock } from "../../render/voidClock";
import { NO_BUFFER } from "../../../../void/src/gpu/handles";
import { vec3 } from "../../../../void/src/math/math3d";
import { VertexLayout } from "../../../../void/src/void3d/gpu3d";
import { DrawContext, GpuMesh, MeshId, MaterialId, addMesh, streamMesh, releaseMesh } from "../../../../void/src/void3d/draw";
import { ParticleEffect, SimTarget } from "../../../../void/src/particles/asset";
import { ParticleSystem } from "../../../../void/src/particles/system";
import { EffectInstance, create, playEffect, stopEffect, closeEffect, isAlive, updateEffect } from "../../../../void/src/particles/effect";
import { ParticleWriter3D, addParticleStream, writeParticleStream, sheetTiles } from "../../../../void/src/void3d/particleWriter";
import { AtlasTile } from "../../../../void/src/void3d/billboard";
import { NodeId3D, Transform3D, addGroup, addMeshNode, setMaterialOf, remove, worldOf } from "../../../../void/src/void3d/scene";
import { CameraView } from "../../../../void/src/void3d/camera";
import { MeshMaterial } from "./material";
import { NodeProps, SceneState, mountOwned, requireScene, localOf, bindNode, ownNode, mountNodeChildren, onBeforeRefresh, valueOr } from "./core";

export interface ParticlesProps extends NodeProps {
	effect: Accessor<ParticleEffect>;
	material: MeshMaterial;
	frames?: Accessor<Vec<AtlasTile>> | null;
	playing?: Accessor<boolean> | null;
	paused?: Accessor<boolean> | null;
	speed?: Accessor<float64> | null;
	seed?: Accessor<uint32> | null;
}

interface SystemDraw {
	node: NodeId3D;
	stream: MeshId;
	capacity: int32;
	target: SimTarget;
}

const WHOLE_TEXTURE: AtlasTile = { u: 0.0, v: 0.0, u2: 1.0, v2: 1.0 };
const TILE_SLACK = 1.0e-5;

const DEFAULT_SEED: uint32 = 2463534242;

function instanced(effect: ParticleEffect, seed: uint32): EffectInstance {
	const made = EffectInstance.create(effect, seed);
	if (!made.ok) {
		throw new Error("Particles: EffectInstance.create failed: " + made.error.kind.toString() + " in system "
			+ made.error.system.toString() + ", " + made.error.cause.toString());
	}
	return made.value;
}

// Void makes a GPU system only once there is a device; a CPU one may mount before it, so its buffer waits for the first write.
function streamOf(context: DrawContext, sys: ParticleSystem, layout: VertexLayout): MeshId {
	if (sys.simTarget === SimTarget.Gpu) {
		const made = addParticleStream(context, sys, layout);
		if (!made.ok) { throw new Error("Particles: addParticleStream failed: " + made.error.toString()); }
		return made.value;
	}
	const added = addMesh(context, GpuMesh.streamMesh(sys.capacity, NO_BUFFER, 0, layout));
	if (!added.ok) { throw new Error("Particles: addMesh failed: " + added.error.toString()); }
	return added.value;
}

function drawSystems(state: SceneState, group: NodeId3D, effect: EffectInstance, material: MaterialId, visual: boolean): SystemDraw[] {
	const scene = state.handle.scene;
	const context = state.handle.context;
	const layout = visual ? VertexLayout.ParticleVisual : VertexLayout.Particle;
	const draws: SystemDraw[] = [];
	for (const sys of effect.systems) {
		const stream = streamOf(context, sys, layout);
		const placed = addMeshNode(scene, group, Transform3D.identity(), stream, material);
		const released = releaseMesh(context, stream);
		if (!placed.ok) { throw new Error("Particles: addMeshNode failed: " + placed.error.toString()); }
		if (!released.ok) { throw new Error("Particles: releaseMesh failed: " + released.error.toString()); }
		draws.push({ node: placed.value, stream, capacity: sys.capacity, target: sys.simTarget });
	}
	return draws;
}

function checkedSpeed(speed: float64): float64 {
	if (!(speed >= 0.0)) { throw new Error("Particles: speed must be zero or positive, got " + speed.toString()); }
	return speed;
}

// A draw holds a stream mesh sized by its system's capacity, for one target; a new effect of the same sizes keeps them.
function fitsDraws(draws: SystemDraw[], effect: EffectInstance): boolean {
	if (draws.length !== effect.systems.length) { return false; }
	for (let s = 0; s < draws.length; s++) {
		if (draws[s].capacity !== effect.systems[s].capacity || draws[s].target !== effect.systems[s].simTarget) { return false; }
	}
	return true;
}

function sameTile(a: AtlasTile, b: AtlasTile): boolean {
	return Math.abs(a.u - b.u) <= TILE_SLACK && Math.abs(a.v - b.v) <= TILE_SLACK &&
		Math.abs(a.u2 - b.u2) <= TILE_SLACK && Math.abs(a.v2 - b.v2) <= TILE_SLACK;
}

// The one tile a system's frames cut into its sheet: Void lays the sheet over it on either target.
export function sheetOf(sys: ParticleSystem, at: int32, frames: Vec<AtlasTile>): AtlasTile {
	const sheet = sys.asset.textureSheetAnimation;
	const across = sheet.enabled ? sheet.numTilesX : 1;
	const down = sheet.enabled ? sheet.numTilesY : 1;
	const wanted = across * down;
	if (frames.length !== wanted) {
		throw new Error(`Particles: system ${at} plays a sheet of ${across}x${down} tiles, and frames holds ${frames.length}`);
	}
	const tile: AtlasTile = { u: frames[0].u, v: frames[0].v, u2: frames[wanted - 1].u2, v2: frames[wanted - 1].v2 };
	const tiles = sheetTiles(tile, across, down);
	for (let i = 0; i < wanted; i++) {
		if (!sameTile(tiles[i], frames[i])) {
			throw new Error(`Particles: frame ${i} is not where a ${across}x${down} sheet has it; frames is one grid, left to right and top to bottom`);
		}
	}
	return tile;
}

export function Particles(props: ParticlesProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = requireScene("Particles");
		mountOwned((): void => {
			const state = scope.state;
			const scene = state.handle.scene;
			const context = state.handle.context;
			const local = localOf(props);
			const visual = props.frames !== null;
			const readFrames = (): Vec<AtlasTile> => (props.frames as () => Vec<AtlasTile>)();
			const readSeed = (): uint32 => valueOr<uint32>(props.seed, DEFAULT_SEED);
			const readPlaying = (): boolean => valueOr<boolean>(props.playing, true);
			const readPaused = (): boolean => valueOr<boolean>(props.paused, false);
			const readSpeed = (): float64 => valueOr<float64>(props.speed, 1.0);
			let speed = checkedSpeed(untrack(readSpeed));
			const group = addGroup(scene, null, local);
			ownNode(state, group);
			let effect = instanced(untrack(() => props.effect()), untrack(readSeed));
			let material = untrack(() => props.material());
			let draws = drawSystems(state, group, effect, material, visual);
			let frames: Vec<AtlasTile> = visual ? untrack(readFrames) : [];
			const sheets = (): AtlasTile[] => {
				const out: AtlasTile[] = [];
				for (let s = 0; s < effect.systems.length; s++) { out.push(visual ? sheetOf(effect.systems[s], s as int32, frames) : WHOLE_TEXTURE); }
				return out;
			};
			let tiles: AtlasTile[] = [];
			let sheetsDue = true;
			onCleanup((): void => { closeEffect(effect); });
			let playing = untrack(readPlaying);
			let paused = untrack(readPaused);
			// Play waits for the frame hook, which knows the group's world pose.
			let playDue = playing;
			let writer = ParticleWriter3D.create();
			const busy = (): boolean => playDue || (!paused && effect.isAlive());
			let awake = busy();
			let stale = true;
			let unspentSeconds: float64 = 0.0;
			const wakeClock = useVoidClock((): boolean => awake && !paused, (seconds: float64): void => { unspentSeconds += seconds; });
			wakeClock();
			const redraw = (): void => {
				stale = true;
				state.invalidate();
			};
			const wake = (): void => {
				if (!awake && busy()) {
					awake = true;
					unspentSeconds = 0.0;
					state.invalidate();
				}
				wakeClock();
			};
			createRenderEffect<[ParticleEffect, uint32]>(
				(prev: [ParticleEffect, uint32] | null): [ParticleEffect, uint32] => [props.effect(), readSeed()],
				(value: [ParticleEffect, uint32], prev: [ParticleEffect, uint32] | null): Cleanup | null => {
					if (prev === null) { return null; }
					const next = instanced(value[0], value[1]);
					if (!fitsDraws(draws, next)) {
						for (const draw of draws) {
							if (scene.isLive(draw.node)) { const removed = remove(scene, draw.node); }
						}
						draws = drawSystems(state, group, next, material, visual);
					}
					closeEffect(effect);
					effect = next;
					sheetsDue = true;
					playDue = playing;
					redraw();
					wake();
					return null;
				},
			);
			createRenderEffect<[boolean, boolean, float64]>(
				(prev: [boolean, boolean, float64] | null): [boolean, boolean, float64] => [readPlaying(), readPaused(), readSpeed()],
				(value: [boolean, boolean, float64], prev: [boolean, boolean, float64] | null): Cleanup | null => {
					if (prev === null) { return null; }
					checkedSpeed(value[2]);
					if (value[0] && !playing) { playDue = true; }
					if (!value[0] && playing) {
						playDue = false;
						stopEffect(effect, false);
					}
					playing = value[0];
					paused = value[1];
					speed = value[2];
					wake();
					return null;
				},
			);
			if (visual) {
				createRenderEffect<Vec<AtlasTile>>(
					(prev: Vec<AtlasTile> | null): Vec<AtlasTile> => readFrames(),
					(value: Vec<AtlasTile>, prev: Vec<AtlasTile> | null): Cleanup | null => {
						frames = value;
						sheetsDue = true;
						redraw();
						return null;
					},
				);
			}
			createRenderEffect<MaterialId>(
				(prev: MaterialId | null): MaterialId => props.material(),
				(value: MaterialId, prev: MaterialId | null): Cleanup | null => {
					if (value !== material) {
						for (const draw of draws) {
							const changed = setMaterialOf(scene, draw.node, value);
							if (!changed.ok) { throw new Error("Particles: setMaterialOf failed: " + changed.error.toString()); }
						}
						material = value;
						state.invalidate();
					}
					return null;
				},
			);
			onBeforeRefresh(state, (view: CameraView): void => {
				if (!awake && !stale) { return; }
				stale = false;
				const world = worldOf(scene, group);
				if (!world.ok) { throw new Error("Particles: no world pose: " + world.error.toString()); }
				if (playDue) {
					playEffect(effect, world.value);
					playDue = false;
				}
				if (!paused) {
					const updated = updateEffect(effect, unspentSeconds * speed, world.value);
					if (!updated.ok) { throw new Error("Particles: updateEffect failed: " + updated.error.toString()); }
				}
				unspentSeconds = 0.0;
				if (sheetsDue) {
					tiles = sheets();
					sheetsDue = false;
				}
				for (let s = 0; s < draws.length; s++) {
					const written = writeParticleStream(
						context, draws[s].stream, writer, effect.systems[s], view.eye, view.basis.forward, tiles[s], vec3(0.0, 0.0, 0.0),
					);
					if (!written.ok) { throw new Error("Particles: writing system " + s.toString() + " failed: " + written.error.toString()); }
				}
				if (!busy()) {
					awake = false;
					wakeClock();
				}
			});
			bindNode(state, group, props, local);
			mountNodeChildren(scope, group, props, host, parent, before);
		});
	};
}
