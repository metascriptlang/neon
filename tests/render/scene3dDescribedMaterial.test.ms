import { Accessor, accessor, createSignal } from "../../src/core/signal";
import { flush, resetErrorHalt } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { Host, HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { NeonNode } from "../../src/render/hostTypes";
import { Void } from "../../src/components/primitives";
import { Scene3DHandle, whiteMaterialBlock } from "../../src/components/scene3d/core";
import { Scene3D } from "../../src/components/scene3d/scene";
import { Mesh } from "../../src/components/scene3d/mesh";
import { describedMaterial } from "../../src/components/scene3d/describedMaterial";
import { NodeId3D } from "../../../void/src/void3d/scene";
import { DrawContext, MaterialId, NO_MESH, releaseMesh } from "../../../void/src/void3d/draw";
import { MaterialKind } from "../../../void/src/void3d/materialKind";
import { Program } from "../../../void/src/void3d/program";
import { MaterialDescription, ShadowCasting, ShadowCulling } from "../../../void/src/void3d/materialDescription";
import { MATERIAL_COLOR, MATERIAL_ALPHA_KILL } from "../../../void/src/void3d/materialBlock";
import { added, litShape } from "../../../void/src/test/drawHelpers";

function uniformAt(context: DrawContext, material: MaterialId, at: int32): float32 {
	const block = context.materials[material.index].uniforms;
	return context.uniforms.values[block.offset + at];
}

function cardShadow(red: float32, kind: MaterialKind): MaterialDescription {
	let uniforms = whiteMaterialBlock();
	uniforms[MATERIAL_COLOR] = red;
	if (kind == MaterialKind.AlphaKill) { uniforms[MATERIAL_ALPHA_KILL] = 0.5; }
	return {
		...MaterialDescription.of(Program.Lit, kind), uniforms,
		castShadows: ShadowCasting.Only, receiveShadows: false, shadowCulling: ShadowCulling.None,
	};
}

test "describedMaterial makes the described material, rewrites only uniforms in place, swaps on any other change and releases on unmount" {
	const refs: Scene3DHandle[] = [];
	const nodes: NodeId3D[] = [];
	const made: Accessor<MaterialId>[] = [];
	let mesh = NO_MESH;
	const [red, setRed] = createSignal<float32>(1.0);
	const [kind, setKind] = createSignal(MaterialKind.Opaque);
	const [shown, setShown] = createSignal(true);
	const painted: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		const material = describedMaterial(accessor((): MaterialDescription => cardShadow(red(), kind())));
		made.push(material);
		element(<Mesh mesh={mesh} material={material()} ref={(node: NodeId3D): void => { nodes.push(node); }} />)(host, parent, before);
	};
	const dispose = render(element(<Void>
		<Scene3D ref={(handle: Scene3DHandle): void => {
			refs.push(handle);
			mesh = added(handle.context, litShape());
		}}>
			{Show({ when: accessor(() => shown()), children: painted })}
		</Scene3D>
	</Void>), mockHost(), mockNode("root") as unknown as HostNode);
	try {
		const handle = refs[0];
		const context = handle.context;
		const first = made[0]();
		assert context.hasMaterial(first), "made on mount";
		assert handle.scene.meshes[handle.scene.nodes[nodes[0].index].payload].material === first, "the Mesh shows it";
		assert context.materials[first.index].castShadows == ShadowCasting.Only, "the description's shadow casting reaches the material";
		assert uniformAt(context, first, MATERIAL_COLOR) === 1.0;

		setRed(0.25); flush();
		assert made[0]() === first, "a uniform change keeps the material";
		assert uniformAt(context, first, MATERIAL_COLOR) === 0.25, "and rewrites its block in place";

		setKind(MaterialKind.AlphaKill); flush();
		const second = made[0]();
		assert second !== first, "a kind change makes a new material";
		assert !context.hasMaterial(first), "and releases the old one";
		assert uniformAt(context, second, MATERIAL_COLOR) === 0.25, "with the description's current uniforms";

		setShown(false); flush();
		assert !context.hasMaterial(second), "unmount releases the material";
		assert releaseMesh(context, mesh).ok;
	} finally {
		dispose(); resetErrorHalt();
	}
}

test "describedMaterial refuses uniforms of the wrong length by name" {
	let message = "none";
	const painted: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
		describedMaterial(accessor((): MaterialDescription => ({ ...MaterialDescription.of(Program.Lit, MaterialKind.Opaque), uniforms: [1.0, 2.0, 3.0] })));
	};
	try {
		render(element(<Void><Scene3D>{painted}</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	} catch (error) {
		message = error.message;
	} finally {
		resetErrorHalt();
	}
	assert message.includes("describedMaterial: Lit's material block holds") && message.includes("not 3"), message;
}
