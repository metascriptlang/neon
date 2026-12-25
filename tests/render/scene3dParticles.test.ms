import { accessor, createSignal } from "../../src/core/signal";
import { flush, resetErrorHalt } from "../../src/core/runtime";
import { createRoot } from "../../src/core/owner";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3DHandle } from "../../src/components/scene3d/core";
import { Scene3D } from "../../src/components/scene3d/scene";
import { Particles, sheetOf } from "../../src/components/scene3d/particles";
import { NO_BUFFER } from "../../../void/src/gpu/handles";
import { EffectInstance, create } from "../../../void/src/particles/effect";
import { AtlasTile } from "../../../void/src/void3d/billboard";
import { DrawContext, MaterialId, NO_MATERIAL, addMaterial, releaseMaterial } from "../../../void/src/void3d/draw";
import { Material, MaterialKind } from "../../../void/src/void3d/material";
import { Program, VertexLayout } from "../../../void/src/void3d/gpu3d";
import { ParticleSystemAsset, ParticleEffect, defaults } from "../../../void/src/particles/asset";
import { NodeId3D } from "../../../void/src/void3d/scene";
import { useManualFrames, setFrameDriver, framePending } from "../../src/animation/frame";

function particleMaterial(context: DrawContext): MaterialId {
	const made = addMaterial(context, Material.ofKind(Program.Particle, MaterialKind.Add));
	if (!made.ok) { throw new Error("fixture: addMaterial: " + made.error.toString()); }
	return made.value;
}

function system(maxParticles: int32): ParticleSystemAsset {
	const base = ParticleSystemAsset.defaults();
	return { ...base, main: { ...base.main, maxParticles: maxParticles } };
}

function effectOf(capacities: int32[]): ParticleEffect {
	let systems: Vec<ParticleSystemAsset> = [];
	for (const capacity of capacities) { systems.push(system(capacity)); }
	return { systems: systems };
}

test "Particles stream each system of the effect, with no GPU buffer before a frame, and free them on unmount" {
	const refs: Scene3DHandle[] = [];
	const nodes: NodeId3D[] = [];
	let material = NO_MATERIAL;
	const [shown, setShown] = createSignal(true);
	const [capacity, setCapacity] = createSignal<int32>(64);
	render(element(<Void>
		<Scene3D ref={(value: Scene3DHandle): void => { refs.push(value); material = particleMaterial(value.context); }}>
			{Show({ when: accessor(() => shown()), children: element(
				<Particles effect={effectOf([capacity(), 32])} material={material}
					ref={(value: NodeId3D): void => { nodes.push(value); }} />
			) })}
		</Scene3D>
	</Void>), mockHost(), mockNode("root") as unknown as HostNode);
	const handle = refs[0];
	const baseline = handle.context.liveMeshes();
	const streamOf = (s: int32): int32 => {
		const row = handle.scene.nodes[nodes[0].index].children[s];
		return handle.scene.meshes[handle.scene.nodes[row].payload].mesh.index;
	};
	assert handle.scene.nodes[nodes[0].index].children.length === 2, "one stream node per system";
	assert handle.context.meshes[streamOf(0)].layout === VertexLayout.Particle, "without frames a system streams Particle points";
	assert handle.context.meshes[streamOf(0)].instanceCapacity === 64 && handle.context.meshes[streamOf(0)].instanceBuffer === NO_BUFFER, "capacity is maxParticles, no buffer yet";
	assert handle.context.meshes[streamOf(1)].instanceCapacity === 32, "each system has its own capacity";
	setCapacity(128);
	flush();
	assert handle.scene.nodes[nodes[0].index].children.length === 2, "a new effect replaces the streams, it does not add to them";
	assert handle.context.meshes[streamOf(0)].instanceCapacity === 128 && handle.context.liveMeshes() === baseline, "the new capacity, the same live mesh count";
	setShown(false);
	flush();
	assert !handle.scene.isLive(nodes[0]) && handle.context.liveMeshes() === baseline - 2, "unmount frees the node and its streams";
	const released = releaseMaterial(handle.context, material);
	assert released.ok;
}

test "Particles refuse an effect Void refuses, naming the error" {
	let message = "";
	createRoot((dispose: () => void): void => {
		try {
			element(<Void><Scene3D ref={(value: Scene3DHandle): void => {}}>
				<Particles effect={effectOf([0])} material={NO_MATERIAL} />
			</Scene3D></Void>)(mockHost(), mockNode("root") as unknown as HostNode, null);
		} catch (error) { message = error.toString(); } finally { dispose(); resetErrorHalt(); }
	});
	assert message.includes("Particles") && message.includes("NoCapacity"), "names the system error: " + message;
}

test "a playing Particles keeps the area clock ticking, pause and unmount let it sleep, and a stopped one never wakes it" {
	const frames = useManualFrames();
	let handle: Scene3DHandle | null = null;
	let material = NO_MATERIAL;
	const [shown, setShown] = createSignal(true);
	const [paused, setPaused] = createSignal(false);
	const [playing, setPlaying] = createSignal(true);
	const dispose = render(element(<Void>
		<Scene3D ref={(value: Scene3DHandle): void => { handle = value; material = particleMaterial(value.context); }}>
			{Show({ when: accessor(() => shown()), children: element(
				<Particles effect={effectOf([16])} material={material} paused={paused()} playing={playing()} />
			) })}
		</Scene3D>
	</Void>), mockHost(), mockNode("root") as unknown as HostNode);
	try {
		assert framePending(), "a playing effect ticks on the area clock";
		frames.advance(16);
		assert framePending(), "and keeps ticking while it plays";
		setPaused(true);
		flush();
		assert !framePending(), "a paused effect asks for no frames";
		setPaused(false);
		flush();
		assert framePending(), "resuming ticks again";
		setShown(false);
		flush();
		assert !framePending(), "nothing left to play, nothing scheduled";
		setPlaying(false);
		setShown(true);
		flush();
		assert !framePending(), "a stopped effect with no particles does not wake the clock";
	} finally {
		setShown(false);
		flush();
		releaseMaterial((handle as Scene3DHandle).context, material);
		dispose();
		setFrameDriver(null);
	}
}

test "Particles refuse a negative speed at mount, not only when it changes" {
	let message = "";
	createRoot((dispose: () => void): void => {
		try {
			element(<Void><Scene3D ref={(value: Scene3DHandle): void => {}}>
				<Particles effect={effectOf([8])} material={NO_MATERIAL} speed={-1.0} />
			</Scene3D></Void>)(mockHost(), mockNode("root") as unknown as HostNode, null);
		} catch (error) { message = error.toString(); } finally { dispose(); resetErrorHalt(); }
	});
	assert message.includes("Particles: speed must be zero or positive"), "names the rule: " + message;
}

test "a new seed restarts the effect on the same stream nodes, a new capacity replaces them" {
	const refs: Scene3DHandle[] = [];
	const nodes: NodeId3D[] = [];
	let material = NO_MATERIAL;
	const [seed, setSeed] = createSignal<uint32>(1);
	const [capacity, setCapacity] = createSignal<int32>(16);
	render(element(<Void>
		<Scene3D ref={(value: Scene3DHandle): void => { refs.push(value); material = particleMaterial(value.context); }}>
			<Particles effect={effectOf([capacity()])} material={material} seed={seed()}
				ref={(value: NodeId3D): void => { nodes.push(value); }} />
		</Scene3D>
	</Void>), mockHost(), mockNode("root") as unknown as HostNode);
	const scene = refs[0].scene;
	const streamNode = (): NodeId3D => scene.nodeIdAt(scene.nodes[nodes[0].index].children[0]);
	const first = streamNode();
	setSeed(2);
	flush();
	assert streamNode() === first, "a seed change keeps the stream node";
	setCapacity(32);
	flush();
	assert streamNode() !== first, "a capacity change replaces it";
}

test "frames are the sheet's grid: they give the tile under it, and a wrong count or a tile out of the grid is refused" {
	const base = system(4);
	const made = EffectInstance.create({ systems: [{
		...base, textureSheetAnimation: { ...base.textureSheetAnimation, enabled: true, numTilesX: 2, numTilesY: 1 },
	}] }, 1);
	if (!made.ok) { throw new Error("fixture: the effect was refused"); }
	const sys = made.value.systems[0];
	const left: AtlasTile = { u: 0.25, v: 0.5, u2: 0.5, v2: 1.0 };
	const right: AtlasTile = { u: 0.5, v: 0.5, u2: 0.75, v2: 1.0 };
	const tile = sheetOf(sys, 0, [left, right]);
	assert tile.u === 0.25 && tile.v === 0.5 && tile.u2 === 0.75 && tile.v2 === 1.0, "the tile the two frames fill";
	const refusal = (frames: Vec<AtlasTile>): string => {
		try { const laid = sheetOf(sys, 0, frames); return ""; } catch (e: Error) { return e.message; }
	};
	assert refusal([left]).includes("sheet of 2x1 tiles, and frames holds 1"), refusal([left]);
	assert refusal([right, left]).includes("not where a 2x1 sheet has it"), refusal([right, left]);
}
