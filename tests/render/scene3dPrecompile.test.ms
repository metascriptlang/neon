import { Accessor, accessor, createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Errored, Show } from "../../src/macros/ui/flow";
import { NeonNode } from "../../src/render/hostTypes";
import { Host, HostNode, MockNode, mockNode, mockHost, render, mockAreaHub } from "../../src/render/host";
import { AreaLayer } from "../../src/render/voidAreaHandle";
import { Void, View } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Camera3D, Mesh, createMaterial } from "../../src/components/scene3d";
import { vec3 } from "../../../void/src/math/math3d";
import { MeshData, MeshError, Rgba, addQuad } from "../../../void/src/void3d/meshData";
import { MaterialKind } from "../../../void/src/void3d/material";

test "a precompileBudgetMs that is not a finite count of milliseconds is refused by name" {
	for (const budget of [-1.0, NaN]) {
		const caught: Error[] = [];
		render(element(<Void>
			<Errored fallback={(err: Accessor<Error>, reset: () => void): NeonNode => {
				caught.push(err());
				return element(<View />);
			}}>
				<Scene3D precompile={true} precompileBudgetMs={budget} />
			</Errored>
		</Void>), mockHost(), mockNode("root") as unknown as HostNode);
		flush();
		assert caught.length === 1 && caught[0].message.includes(`precompileBudgetMs ${budget} is not a finite count`),
			caught.length === 1 ? caught[0].message : `${caught.length} errors for ${budget}`;
	}
}

when (voidDummy) {
	import { liveShaders } from "../../../void/src/gpu/door";
	import { doorSetup, doorShutdown } from "../../../void/src/gpu/doorGpu.ms";

	function quad(): MeshData {
		let data: MeshData = MeshData.empty();
		const white: Rgba = { red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0 };
		const built: Result<int32, MeshError> = addQuad(data, vec3(-1.0, -1.0, 0.0), vec3(1.0, -1.0, 0.0),
			vec3(1.0, 1.0, 0.0), vec3(-1.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0), white);
		if (!built.ok) { throw new Error("addQuad: " + built.error.toString()); }
		return data;
	}

	test "a precompiling Scene3D draws nothing over the screen, builds its programs a frame at a time, and then draws with none left to build" {
		doorSetup(null, null, 2, 0, 1);
		const root: MockNode = mockNode("root");
		const caught: Error[] = [];
		const heard: float64[] = [];
		const [warming, setWarming] = createSignal(true);
		const shape = quad();
		const meshes: NeonNode = (host: Host, parent: HostNode, before: HostNode | null): void => {
			const material = createMaterial({ kind: accessor((): MaterialKind => MaterialKind.AlphaKill) });
			element(<Mesh geometry={shape} />)(host, parent, before);
			element(<Mesh geometry={shape} material={material()} />)(host, parent, before);
		};
		const dispose = render(element(<Void>
			<Errored fallback={(err: Accessor<Error>, reset: () => void): NeonNode => {
				caught.push(err());
				return element(<View />);
			}}>
				<Scene3D precompile={warming()} precompileBudgetMs={0.0}
					onPrecompile={(progress: float64): void => { heard.push(progress); }}>
					<Camera3D active={true} position={vec3(0.0, 0.0, 5.0)} />
					{meshes}
				</Scene3D>
			</Errored>
		</Void>), mockHost(), root as unknown as HostNode);
		const hub = mockAreaHub(root.children[0]);
		for (let frame = 0; frame < 8 && (heard.length === 0 || heard[heard.length - 1] < 1.0); frame++) {
			hub.prepareLayers(hub.layers().slice(0), 64, 64);
			hub.drawLayers((layer: AreaLayer): void => {});
			flush();
		}
		assert caught.length === 0, caught.length === 0 ? "" : caught[0].message;
		assert heard.length >= 2 && heard[0] === 0.0 && heard[heard.length - 1] === 1.0, `progress ${heard.join(",")}`;
		for (let i = 1; i < heard.length; i++) { assert heard[i] > heard[i - 1], `progress ${heard.join(",")}`; }
		const built = liveShaders();
		setWarming(false);
		flush();
		hub.prepareLayers(hub.layers().slice(0), 64, 64);
		assert caught.length === 0, caught.length === 0 ? "" : caught[0].message;
		assert liveShaders() === built, `the shown frame built ${liveShaders() - built} more shaders`;
		dispose();
		doorShutdown();
	}

	test "a Scene3D mounted after a precompiled one finds its programs built and is done on its first frame" {
		doorSetup(null, null, 2, 0, 1);
		const root: MockNode = mockNode("root");
		const lobby: float64[] = [];
		const duel: float64[] = [];
		const [first, setFirst] = createSignal(true);
		const shape = quad();
		const scene = (heard: float64[]): NeonNode => element(
			<Scene3D precompile={true} precompileBudgetMs={0.0}
				onPrecompile={(progress: float64): void => { heard.push(progress); }}>
				<Camera3D active={true} position={vec3(0.0, 0.0, 5.0)} />
				{(host: Host, parent: HostNode, before: HostNode | null): void => {
					const material = createMaterial({ kind: accessor((): MaterialKind => MaterialKind.AlphaKill) });
					element(<Mesh geometry={shape} />)(host, parent, before);
					element(<Mesh geometry={shape} material={material()} />)(host, parent, before);
				}}
			</Scene3D>
		);
		const dispose = render(element(<Void>
			{Show({ when: accessor(() => first()), fallback: scene(duel), children: scene(lobby) })}
		</Void>), mockHost(), root as unknown as HostNode);
		const hub = mockAreaHub(root.children[0]);
		for (let frame = 0; frame < 8 && (lobby.length === 0 || lobby[lobby.length - 1] < 1.0); frame++) {
			hub.prepareLayers(hub.layers().slice(0), 64, 64);
			flush();
		}
		assert lobby.length >= 2 && lobby[lobby.length - 1] === 1.0, `lobby progress ${lobby.join(",")}`;
		setFirst(false);
		flush();
		hub.prepareLayers(hub.layers().slice(0), 64, 64);
		assert duel.join(",") === "1", `the later Scene3D's progress ${duel.join(",")}`;
		dispose();
		doorShutdown();
	}
}
