import { Accessor, Setter, createSignal } from "../../core/signal";
import { createEffect, createRenderEffect } from "../../core/effect";
import { Cleanup } from "../../core/types";
import { onCleanup } from "../../core/cleanup";
import { useContext } from "../../render/context";
import { useVoidClock } from "../../render/voidClock";
import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import { MeshId } from "../../../../void/src/void3d/draw";
import {
	AnimationClock,
	ObjectAnimation as VoidObjectAnimation,
	MeshFrameAnimation as VoidMeshFrameAnimation,
	Interpolation,
	forFrames,
	isPlaying,
	isFinished,
	update,
	setFrame,
	bindTracks,
	syncPose,
	forMeshes,
	closeMeshFrames,
	bindMeshFrames,
	syncMeshFrame,
	isClosed,
	clipSeconds,
} from "../../../../void/src/void3d/animation";
import { GltfData, GltfAnimation } from "../../../../void/src/void3d/gltf";
import { GltfPose, bind, samplePose, stageTrsChild } from "../../../../void/src/void3d/gltfPose";
import { GltfPointerPose, addPointerClip, applyPointers, bindPointerPose, mixPointers } from "../../../../void/src/void3d/gltfPointerPose";
import { AnimationComponent, AnimationRestTarget } from "../../../../void/src/void3d/animationCompose";
import { sampleWeights } from "../../../../void/src/void3d/gltfCurve";
import { Vec3, nlerp, vec3 } from "../../../../void/src/math/math3d";
import { GltfMorphPose, bindMorphPose } from "../../../../void/src/void3d/gltfScene";
import {
	Scene3D as VoidScene3D, SceneMorph, Transform3D, setLocal, setMorphWeights, isLive,
} from "../../../../void/src/void3d/scene";
import { NodeScope, mountOwned, requireScene, valueOr } from "./core";
import { GltfMount, GltfScope, gltfScope } from "./gltf";

export interface FrameClockProps {
	paused?: Accessor<boolean> | null;
	speed?: Accessor<float64> | null;
	looping?: Accessor<boolean> | null;
	frame?: Accessor<float64> | null;
}

export interface ObjectAnimationProps extends FrameClockProps {
	animation: Accessor<VoidObjectAnimation>;
}

export interface MeshFrameAnimationProps extends FrameClockProps {
	target: Accessor<string>;
	meshes: Accessor<Vec<MeshId>>;
	fps: Accessor<float64>;
}

interface ClockRun {
	read: () => AnimationClock | null;
	write: (clock: AnimationClock) => void;
	sync: () => boolean;
}

interface ObjectRun {
	animation: VoidObjectAnimation;
}

function progressing(clock: AnimationClock): boolean {
	if (clock.frameCount <= 1 || !clock.isPlaying()) { return false; }
	return clock.speed < 0.0 ? clock.frame > 0.0 : !clock.isFinished();
}

// The props' paused/speed/looping/frame drive the run's AnimationClock on the area clock; the
// returned `bound` applies them to a freshly bound run and writes its first pose.
function frameClock(tag: string, props: FrameClockProps, scope: NodeScope, run: ClockRun): () => void {
	let paused: boolean | null = null;
	let speed: float64 | null = null;
	let looping: boolean | null = null;
	let frame: float64 | null = null;
	let failure: Error | null = null;
	let stalled = false;
	let ticks: int32 = 0;
	const [tick, setTick] = createSignal<int32>(0);
	const sync = (): void => {
		if (run.sync()) { scope.state.invalidate(); }
	};
	const apply = (seek: boolean): void => {
		const current = run.read();
		if (current === null) { return; }
		let clock = current;
		if (paused !== null) { clock.pause = paused as boolean; }
		if (speed !== null) { clock.speed = speed as float64; }
		if (looping !== null) { clock.loop = looping as boolean; }
		if (seek && frame !== null) {
			const at = setFrame(clock, frame as float64);
			if (!at.ok) { throw new Error(tag + ": frame must be finite"); }
		}
		run.write(clock);
	};
	const wake = useVoidClock(
		(): boolean => {
			const clock = run.read();
			return !stalled && clock !== null && progressing(clock);
		},
		(seconds: float64): void => {
			const current = run.read();
			if (current === null) { return; }
			let clock = current;
			const moved = update(clock, seconds);
			if (!moved.ok) {
				stalled = true;
				failure = new Error(tag + ": update failed: " + moved.error.toString());
			} else {
				run.write(clock);
				if (!moved.value) { return; }
			}
			ticks += 1;
			setTick(ticks);
		},
	);
	createRenderEffect<int32>(
		(prev: int32 | null): int32 => tick(),
		(value: int32, prev: int32 | null): Cleanup | null => {
			const failed = failure;
			if (failed !== null) {
				failure = null;
				throw failed;
			}
			if (run.read() === null) { return null; }
			const recovering = stalled;
			stalled = true;
			sync();
			stalled = false;
			if (recovering) { wake(); }
			return null;
		},
	);
	createRenderEffect<[boolean | null, float64 | null, boolean | null]>(
		(prev: [boolean | null, float64 | null, boolean | null] | null):
			[boolean | null, float64 | null, boolean | null] => [
			props.paused === null ? null : (props.paused as () => boolean)(),
			props.speed === null ? null : (props.speed as () => float64)(),
			props.looping === null ? null : (props.looping as () => boolean)(),
		],
		(value: [boolean | null, float64 | null, boolean | null],
			prev: [boolean | null, float64 | null, boolean | null] | null): Cleanup | null => {
			const nextSpeed = value[1];
			if (nextSpeed !== null && !Number.isFinite(nextSpeed as float64)) {
				throw new Error(tag + ": speed must be finite");
			}
			paused = value[0];
			speed = nextSpeed;
			looping = value[2];
			apply(false);
			wake();
			return null;
		},
	);
	if (props.frame !== null) {
		const seek = props.frame as () => float64;
		createRenderEffect<float64>(
			(prev: float64 | null): float64 => seek(),
			(value: float64, prev: float64 | null): Cleanup | null => {
				frame = value;
				if (run.read() === null) { return null; }
				apply(true);
				sync();
				wake();
				return null;
			},
		);
	}
	return (): void => {
		stalled = false;
		apply(true);
		sync();
		wake();
	};
}

export function ObjectAnimation(props: ObjectAnimationProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = requireScene("ObjectAnimation");
		mountOwned((): void => {
			const scene = scope.state.handle.scene;
			let run: ObjectRun | null = null;
			const bound = frameClock("ObjectAnimation", props, scope, {
				read: (): AnimationClock | null => run === null ? null : (run as ObjectRun).animation.clock,
				write: (clock: AnimationClock): void => {
					const current = run;
					if (current !== null) { current.animation.clock = clock; }
				},
				sync: (): boolean => {
					const current = run;
					if (current === null) { return false; }
					const written = syncPose(current.animation, scene);
					if (!written.ok) {
						throw new Error("ObjectAnimation: syncPose failed: " + written.error.toString());
					}
					return written.value > 0;
				},
			});
			createEffect<VoidObjectAnimation>(
				(prev: VoidObjectAnimation | null): VoidObjectAnimation => props.animation(),
				(value: VoidObjectAnimation, prev: VoidObjectAnimation | null): Cleanup | null => {
					let next = value;
					const checked = AnimationClock.forFrames(
						next.clock.frameCount, next.clock.sampling, next.clock.interpolation,
					);
					if (!checked.ok) {
						throw new Error("ObjectAnimation: invalid clock: " + checked.error.toString());
					}
					if (!Number.isFinite(next.clock.frame) || !Number.isFinite(next.clock.speed)) {
						throw new Error("ObjectAnimation: frame and speed must be finite");
					}
					if (next.keys.length !== next.tracks.length * (next.clock.frameCount as int64)) {
						throw new Error("ObjectAnimation: invalid track length");
					}
					const tracked = bindTracks(next, scene, scope.parent);
					if (!tracked.ok) {
						throw new Error("ObjectAnimation: bindTracks failed: " + tracked.error.toString());
					}
					run = { animation: next };
					bound();
					return null;
				},
			);
		});
	};
}

export function MeshFrameAnimation(props: MeshFrameAnimationProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = requireScene("MeshFrameAnimation");
		mountOwned((): void => {
			const scene = scope.state.handle.scene;
			const context = scope.state.handle.context;
			let run: VoidMeshFrameAnimation | null = null;
			const close = (): void => {
				const current = run;
				run = null;
				if (current !== null && !current.isClosed() && !context.closed) { closeMeshFrames(current); }
			};
			onCleanup(close);
			const bound = frameClock("MeshFrameAnimation", props, scope, {
				read: (): AnimationClock | null => run === null ? null : (run as VoidMeshFrameAnimation).clock,
				write: (clock: AnimationClock): void => {
					const current = run;
					if (current !== null) { current.clock = clock; }
				},
				sync: (): boolean => {
					const current = run;
					if (current === null) { return false; }
					const swapped = syncMeshFrame(current, scene);
					if (!swapped.ok) {
						throw new Error("MeshFrameAnimation: syncMeshFrame failed: " + swapped.error.toString());
					}
					return swapped.value > 0;
				},
			});
			createEffect<[string, Vec<MeshId>, float64]>(
				(prev: [string, Vec<MeshId>, float64] | null): [string, Vec<MeshId>, float64] => [
					props.target(), props.meshes(), props.fps(),
				],
				(value: [string, Vec<MeshId>, float64], prev: [string, Vec<MeshId>, float64] | null): Cleanup | null => {
					const clock = AnimationClock.forFrames(value[1].length as int32, value[2], Interpolation.Step);
					if (!clock.ok) {
						throw new Error("MeshFrameAnimation: invalid meshes or fps: " + clock.error.toString());
					}
					const made = VoidMeshFrameAnimation.forMeshes(context, clock.value, value[0], value[1]);
					if (!made.ok) {
						throw new Error("MeshFrameAnimation: forMeshes failed: " + made.error.toString());
					}
					const next = made.value;
					const target = bindMeshFrames(next, scene, scope.parent);
					if (!target.ok) {
						closeMeshFrames(next);
						throw new Error("MeshFrameAnimation: bindMeshFrames failed: " + target.error.toString());
					}
					close();
					run = next;
					bound();
					return null;
				},
			);
		});
	};
}

export interface ClipHandle {
	play: () => void;
	pause: () => void;
	stop: () => void;
	setWeight: (weight: float64) => void;
	crossfade: (to: ClipHandle, ms: float64) => void;
}

export interface ClipProps {
	name: Accessor<string>;
	playing?: Accessor<boolean> | null;
	speed?: Accessor<float64> | null;
	loop?: Accessor<boolean> | null;
	weight?: Accessor<float64> | null;
	fadeMs?: Accessor<float64> | null;
	time?: Accessor<float64> | null;
	ref?: ((handle: ClipHandle) => void) | null;
}

interface ClipRun {
	handle: ClipHandle;
	pose: GltfPose | null;
	morphs: GltfMorphPose | null;
	animation: GltfAnimation | null;
	mount: GltfMount | null;
	pointerClip: int32;
	duration: float64;
	seconds: float64;
	playing: boolean;
	enabled: boolean;
	speed: float64;
	loop: boolean;
	weight: float64;
	current: float64;
	fadeSeconds: float64;
	wake: () => void;
}

interface WeightTarget {
	sourceNode: int32;
	morph: SceneMorph;
	rest: Vec<float32>;
}

// The clips under one Gltf share its nodes: each frame they compose into one pose, in the
// first clip effect of the flush that sees the new tick. A property is mixed over the clips that have a
// track for it, and what their weights leave of one is the file's value, as in three.js' PropertyMixer.
interface ClipMixer {
	scope: GltfScope;
	runs: ClipRun[];
	mount: GltfMount | null;
	targets: Vec<AnimationRestTarget>;
	weightTargets: Vec<WeightTarget>;
	pointers: GltfPointerPose | null;
	posed: boolean;
	mixed: boolean;
	ticks: int32;
	committed: int32;
	failedBy: ClipRun | null;
	tick: Accessor<int32>;
	setTick: Setter<int32>;
}

const mixers: ClipMixer[] = [];

// parked: a local closure before `const run` in Clip, as TS allows; ~/metascript/.inbox/compiler/2026-10-15-closure-in-own-initializer-refused-where-ts-defers-the-body.md shape (c)
function touched(mixer: ClipMixer, run: ClipRun): void {
	bump(mixer);
	run.wake();
}

function mixerOf(scope: GltfScope): ClipMixer {
	for (const mixer of mixers) {
		if (mixer.scope === scope) { return mixer; }
	}
	const [tick, setTick] = createSignal<int32>(0, { ownedWrite: true });
	const mixer: ClipMixer = {
		scope, runs: [], mount: null, targets: [], weightTargets: [], pointers: null, posed: false, mixed: false,
		ticks: 0, committed: -1, failedBy: null, tick, setTick,
	};
	mixers.push(mixer);
	return mixer;
}

function bump(mixer: ClipMixer): void {
	mixer.ticks += 1;
	mixer.setTick(mixer.ticks);
}

function targetWeight(run: ClipRun): float64 {
	return run.enabled ? run.weight : 0.0;
}

function clipActive(mixer: ClipMixer, run: ClipRun): boolean {
	if (mixer.failedBy !== null || run.pose === null) { return false; }
	const target = targetWeight(run);
	if (run.current !== target) { return true; }
	if (target <= 0.0 || !run.playing || run.speed === 0.0 || run.duration <= 0.0) { return false; }
	return run.loop || (run.speed > 0.0 ? run.seconds < run.duration : run.seconds > 0.0);
}

function placed(run: ClipRun, seconds: float64): float64 {
	if (run.duration <= 0.0) { return 0.0; }
	if (run.loop) {
		const wrapped = seconds % run.duration;
		return wrapped < 0.0 ? wrapped + run.duration : wrapped;
	}
	return Math.min(Math.max(seconds, 0.0), run.duration);
}

function settleWeight(run: ClipRun): void {
	if (run.fadeSeconds <= 0.0) { run.current = targetWeight(run); }
}

function advanceClip(run: ClipRun, seconds: float64): void {
	const target = targetWeight(run);
	if (run.current !== target) {
		const step = run.fadeSeconds <= 0.0 ? 1.0e300 : seconds / run.fadeSeconds;
		run.current = run.current < target ? Math.min(target, run.current + step) : Math.max(target, run.current - step);
	}
	if (run.playing && run.enabled) { run.seconds = placed(run, run.seconds + seconds * run.speed); }
}

function restOf(data: GltfData, source: int32): Transform3D {
	const local = data.nodes[source].local;
	return { position: local.position, rotation: local.rotation, scale: local.scale };
}

function writeRest(mixer: ClipMixer, scene: VoidScene3D, targets: Vec<AnimationRestTarget>): void {
	const mount = mixer.mount;
	if (scene.closed || mount === null) { return; }
	for (const target of targets) {
		const node = mount.bound.nodes[target.sourceNode];
		if (scene.isLive(node)) { setLocal(scene, node, target.rest); }
	}
}

function publishWeights(target: WeightTarget, weights: Vec<float32>): void {
	const published = setMorphWeights(target.morph, weights);
	if (!published.ok) { throw new Error("Clip: setMorphWeights failed: " + published.error.toString()); }
}

// Every property the clips move, back at the value of the file.
function writeRests(mixer: ClipMixer, scene: VoidScene3D): void {
	writeRest(mixer, scene, mixer.targets);
	for (const target of mixer.weightTargets) { publishWeights(target, target.rest); }
	const pointers = mixer.pointers;
	if (pointers !== null && !scene.closed && !pointers.assets.closed) { writePointers(pointers, []); }
}

function shareOf(weight: float64, held: float64): float32 { return (weight / held) as float32; }

function mixNumbers(ref into: Vec<float32>, values: Vec<float32>, share: float32): void {
	for (let i = 0; i < into.length; i++) { into[i] += (values[i] - into[i]) * share; }
}

function mixWeights(mixer: ClipMixer, contributing: ClipRun[]): void {
	for (const target of mixer.weightTargets) {
		let blend: Vec<float32> = [...target.rest];
		let held: float64 = 0.0;
		for (const run of contributing) {
			for (const track of (run.morphs as GltfMorphPose).tracks) {
				if (track.sourceNode !== target.sourceNode) { continue; }
				const sampled = track.curve.sampleWeights(run.seconds);
				if (!sampled.ok) { throw new Error("Clip: sampleWeights failed: " + sampled.error.toString()); }
				held += run.current;
				mixNumbers(blend, sampled.value, shareOf(run.current, held));
			}
		}
		if (held < 1.0) { mixNumbers(blend, target.rest, (1.0 - held) as float32); }
		publishWeights(target, blend);
	}
}

function mixedVector(from: Vec3, to: Vec3, share: float32): Vec3 {
	return vec3(from.x + (to.x - from.x) * share, from.y + (to.y - from.y) * share, from.z + (to.z - from.z) * share);
}

interface NodeMix {
	value: Transform3D;
	position: float64;
	rotation: float64;
	scale: float64;
}

function mixNodes(mixer: ClipMixer, scene: VoidScene3D, contributing: ClipRun[]): void {
	const mixes = mixer.targets.map((target: AnimationRestTarget): NodeMix => ({ value: target.rest, position: 0.0, rotation: 0.0, scale: 0.0 }));
	for (const run of contributing) {
		const child = (run.pose as GltfPose).stageTrsChild(mixer.targets, run.seconds);
		if (!child.ok) { throw new Error("Clip: stageTrsChild failed: " + child.error.toString()); }
		let at: int32 = 0;
		for (const sample of child.value.samples) {
			while (mixer.targets[at].sourceNode !== sample.sourceNode) { at += 1; }
			const mix = mixes[at];
			if (sample.present.has(AnimationComponent.Translation)) {
				mix.position += run.current;
				mix.value.position = mixedVector(mix.value.position, sample.value.position, shareOf(run.current, mix.position));
			}
			if (sample.present.has(AnimationComponent.Rotation)) {
				mix.rotation += run.current;
				mix.value.rotation = mix.value.rotation.nlerp(sample.value.rotation, shareOf(run.current, mix.rotation));
			}
			if (sample.present.has(AnimationComponent.Scale)) {
				mix.scale += run.current;
				mix.value.scale = mixedVector(mix.value.scale, sample.value.scale, shareOf(run.current, mix.scale));
			}
		}
	}
	const nodes = (mixer.mount as GltfMount).bound.nodes;
	for (let i = 0; i < mixes.length; i++) {
		const { value, position, rotation, scale } = mixes[i];
		const rest = mixer.targets[i].rest;
		setLocal(scene, nodes[mixer.targets[i].sourceNode], {
			position: position < 1.0 ? mixedVector(value.position, rest.position, (1.0 - position) as float32) : value.position,
			rotation: rotation < 1.0 ? value.rotation.nlerp(rest.rotation, (1.0 - rotation) as float32) : value.rotation,
			scale: scale < 1.0 ? mixedVector(value.scale, rest.scale, (1.0 - scale) as float32) : value.scale,
		});
	}
}

function writePointers(pose: GltfPointerPose, contributing: ClipRun[]): void {
	for (const run of contributing) {
		if (run.pointerClip < 0) { continue; }
		const mixed = pose.mixPointers(run.pointerClip, run.seconds, run.current);
		if (!mixed.ok) { throw new Error("Clip: mixPointers failed: " + mixed.error.toString()); }
	}
	const applied = pose.applyPointers();
	if (!applied.ok) { throw new Error("Clip: applyPointers failed, the Gltf's assets are closed: " + applied.error.toString()); }
}

// One pose for every clip of the Gltf, because each pose holds its own copy of the materials it writes.
function pointersOf(mixer: ClipMixer, scene: VoidScene3D, mount: GltfMount): GltfPointerPose | null {
	let pose: GltfPointerPose | null = null;
	for (const run of mixer.runs) {
		run.pointerClip = -1;
		const animation = run.animation;
		if (animation === null || run.mount !== mount || animation.pointerTracks.length === 0) { continue; }
		if (pose === null) {
			const bound = GltfPointerPose.bindPointerPose(scene, mount.data, mount.assets, mount.bound, animation.pointerTracks);
			if (!bound.ok) { throw new Error(`Clip: bindPointerPose failed for "${animation.name}": ${bound.error}`); }
			pose = bound.value;
			run.pointerClip = 0;
			continue;
		}
		const added = pose.addPointerClip(mount.data, animation.pointerTracks);
		if (!added.ok) { throw new Error(`Clip: addPointerClip failed for "${animation.name}": ${added.error}`); }
		run.pointerClip = added.value;
	}
	return pose;
}

function weightTargetsOf(mixer: ClipMixer, mount: GltfMount): Vec<WeightTarget> {
	let targets: Vec<WeightTarget> = [];
	for (const run of mixer.runs) {
		if (run.morphs === null) { continue; }
		for (const track of (run.morphs as GltfMorphPose).tracks) {
			const source = track.sourceNode;
			if (source >= mount.bound.morphs.length || targets.some((target) => target.sourceNode === source)) { continue; }
			const morph = mount.bound.morphs[source];
			if (morph !== null) { targets.push({ sourceNode: source, morph, rest: mount.data.nodes[source].weights }); }
		}
	}
	return targets;
}

function retarget(mixer: ClipMixer, scene: VoidScene3D, mount: GltfMount | null): void {
	writeRests(mixer, scene);
	let targets: Vec<AnimationRestTarget> = [];
	mixer.mount = mount;
	mixer.weightTargets = [];
	mixer.pointers = null;
	if (mount !== null) {
		mixer.weightTargets = weightTargetsOf(mixer, mount);
		mixer.pointers = mount.assets.closed ? null : pointersOf(mixer, scene, mount);
		for (const run of mixer.runs) {
			const pose = run.pose;
			if (pose === null) { continue; }
			for (const track of pose.tracks) {
				const known = track.sourceNode >= mount.bound.nodes.length || targets.some((target) => target.sourceNode === track.sourceNode);
				if (!known) { targets.push({ sourceNode: track.sourceNode, rest: restOf(mount.data, track.sourceNode) }); }
			}
		}
	}
	mixer.targets = targets;
	mixer.posed = false;
	mixer.mixed = false;
}

function commitMixer(mixer: ClipMixer, scene: VoidScene3D): boolean {
	if (mixer.mount !== mixer.scope.mount()) { return false; }
	const contributing = mixer.runs.filter((run) => run.pose !== null && run.current > 0.0);
	if (contributing.length === 0) {
		if (!mixer.posed) { return false; }
		writeRests(mixer, scene);
		mixer.posed = false;
		return true;
	}
	mixer.posed = true;
	mixWeights(mixer, contributing);
	const pointers = mixer.pointers;
	if (pointers !== null) { writePointers(pointers, contributing); }
	if (contributing.length === 1 && contributing[0].current === 1.0) {
		if (mixer.mixed) { writeRest(mixer, scene, mixer.targets); }
		mixer.mixed = false;
		const sampled = (contributing[0].pose as GltfPose).samplePose(contributing[0].seconds);
		if (!sampled.ok) { throw new Error("Clip: samplePose failed: " + sampled.error.toString()); }
		return true;
	}
	mixNodes(mixer, scene, contributing);
	mixer.mixed = true;
	return true;
}

function checkedWeight(weight: float64): float64 {
	if (!Number.isFinite(weight) || weight < 0.0) { throw new Error("Clip: weight must be finite and nonnegative"); }
	return weight;
}

function checkedFade(ms: float64): float64 {
	if (!Number.isFinite(ms) || ms < 0.0) { throw new Error("Clip: fadeMs must be finite and nonnegative"); }
	return ms / 1000.0;
}

function runOf(mixer: ClipMixer, handle: ClipHandle): ClipRun {
	for (const run of mixer.runs) {
		if (run.handle === handle) { return run; }
	}
	throw new Error("Clip: crossfade to a clip of another Gltf");
}

// One glTF animation by name, played on the nodes of the enclosing Gltf. Props and the handle
// write the same state, so the last write wins.
export function Clip(props: ClipProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = requireScene("Clip");
		const owner = useContext(gltfScope);
		if (owner === null) { throw new Error("Clip: mount inside Gltf"); }
		mountOwned((): void => {
			const scene = scope.state.handle.scene;
			const mixer = mixerOf(owner as GltfScope);
			const run: ClipRun = {
				pose: null, morphs: null, animation: null, mount: null, pointerClip: -1, duration: 0.0, seconds: 0.0, playing: true, enabled: true,
				speed: 1.0, loop: true, weight: 1.0, current: 1.0, fadeSeconds: 0.0, wake: (): void => {},
				handle: {
					play: (): void => { run.playing = true; run.enabled = true; settleWeight(run); touched(mixer, run); },
					pause: (): void => { run.playing = false; touched(mixer, run); },
					stop: (): void => {
						run.playing = false; run.enabled = false; run.seconds = 0.0; run.current = 0.0; touched(mixer, run);
					},
					setWeight: (weight: float64): void => { run.weight = checkedWeight(weight); settleWeight(run); touched(mixer, run); },
					crossfade: (to: ClipHandle, ms: float64): void => {
						const next = runOf(mixer, to);
						const seconds = checkedFade(ms);
						run.fadeSeconds = seconds;
						next.fadeSeconds = seconds;
						run.weight = 0.0;
						next.weight = 1.0;
						next.playing = true;
						next.enabled = true;
						settleWeight(run);
						settleWeight(next);
						touched(mixer, run);
						next.wake();
					},
				},
			};
			mixer.runs.push(run);
			run.wake = useVoidClock(
				(): boolean => clipActive(mixer, run),
				(seconds: float64): void => { advanceClip(run, seconds); bump(mixer); },
			);
			onCleanup((): void => {
				mixer.runs.splice(mixer.runs.indexOf(run), 1);
				if (mixer.failedBy === run) { mixer.failedBy = null; }
				retarget(mixer, scene, owner.mount());
				if (mixer.runs.length === 0) {
					mixers.splice(mixers.indexOf(mixer), 1);
				} else {
					bump(mixer);
				}
				scope.state.invalidate();
			});
			createRenderEffect<int32>(
				(prev: int32 | null): int32 => mixer.tick(),
				(value: int32, prev: int32 | null): Cleanup | null => {
					const recovering = mixer.failedBy === run;
					if (recovering) { mixer.failedBy = null; mixer.committed = -1; }
					if (mixer.failedBy !== null || mixer.committed === value) { return null; }
					mixer.committed = value;
					try {
						if (commitMixer(mixer, scene)) { scope.state.invalidate(); }
					} catch (error) {
						mixer.failedBy = run;
						throw error;
					}
					if (recovering) {
						for (const other of mixer.runs) { other.wake(); }
					}
					return null;
				},
			);
			createRenderEffect<[boolean, float64, boolean]>(
				(prev: [boolean, float64, boolean] | null): [boolean, float64, boolean] => [
					valueOr<boolean>(props.playing, true),
					valueOr<float64>(props.speed, 1.0),
					valueOr<boolean>(props.loop, true),
				],
				(value: [boolean, float64, boolean], prev: [boolean, float64, boolean] | null): Cleanup | null => {
					if (!Number.isFinite(value[1])) { throw new Error("Clip: speed must be finite"); }
					if (value[0]) { run.enabled = true; settleWeight(run); }
					run.playing = value[0];
					run.speed = value[1];
					run.loop = value[2];
					run.seconds = placed(run, run.seconds);
					touched(mixer, run);
					return null;
				},
			);
			createRenderEffect<[float64, float64]>(
				(prev: [float64, float64] | null): [float64, float64] => [
					valueOr<float64>(props.weight, 1.0),
					valueOr<float64>(props.fadeMs, 0.0),
				],
				(value: [float64, float64], prev: [float64, float64] | null): Cleanup | null => {
					run.weight = checkedWeight(value[0]);
					run.fadeSeconds = checkedFade(value[1]);
					if (prev === null) { run.current = targetWeight(run); }
					settleWeight(run);
					touched(mixer, run);
					return null;
				},
			);
			if (props.time !== null) {
				const time = props.time as () => float64;
				createRenderEffect<float64>(
					(prev: float64 | null): float64 => time(),
					(value: float64, prev: float64 | null): Cleanup | null => {
						if (!Number.isFinite(value)) { throw new Error("Clip: time must be finite"); }
						run.seconds = placed(run, value);
						touched(mixer, run);
						return null;
					},
				);
			}
			createEffect<[GltfMount | null, string]>(
				(prev: [GltfMount | null, string] | null): [GltfMount | null, string] => [owner.mount(), props.name()],
				(value: [GltfMount | null, string], prev: [GltfMount | null, string] | null): Cleanup | null => {
					const mount = value[0];
					if (mount === null) { return null; }
					const data = (mount as GltfMount).data;
					let found: GltfAnimation | null = null;
					for (const clip of data.animations) {
						if (clip.name === value[1]) { found = clip; break; }
					}
					if (found === null) { throw new Error("Clip: the Gltf has no animation named \"" + value[1] + "\""); }
					const clip = found as GltfAnimation;
					const bound = GltfPose.bind(scene, (mount as GltfMount).bound.nodes, clip.tracks);
					if (!bound.ok) { throw new Error("Clip: GltfPose.bind failed: " + bound.error.toString()); }
					const morphs = GltfMorphPose.bindMorphPose((mount as GltfMount).bound.morphs, clip.weightTracks);
					if (!morphs.ok) { throw new Error("Clip: GltfMorphPose.bindMorphPose failed: " + morphs.error.toString()); }
					run.pose = bound.value;
					run.morphs = morphs.value;
					run.animation = clip;
					run.mount = mount;
					run.duration = clip.clipSeconds();
					run.seconds = props.time === null ? 0.0 : placed(run, (props.time as () => float64)());
					retarget(mixer, scene, mount as GltfMount);
					touched(mixer, run);
					return null;
				},
			);
			if (props.ref !== null) { (props.ref as (handle: ClipHandle) => void)(run.handle); }
		});
	};
}
