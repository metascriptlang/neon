import { createSignal } from "../../src/core/signal";
import { createRoot } from "../../src/core/owner";
import { flush, resetErrorHalt } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { HostNode, MockNode, mockNode, mockHost, mockAreaHub, render } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Light, SpotLight, DirectionalLight, PointLight } from "../../src/components/scene3d";
import { LightKind, collectLights } from "../../../void/src/void3d/scene";
import { LIGHT_UNIFORM_LENGTH } from "../../../void/src/void3d/gpu3d";
import { DirShadowMap, ShadowKind, ShadowSamplingKind } from "../../../void/src/void3d/dirShadowMap";
import { approx } from "../../../void/src/test/helpers";

const QUARTER: float32 = 0.7853981634;

function refused(app: () => NeonNode): string {
	let message = "";
	createRoot((dispose: () => void): void => {
		try {
			element(<Void>{app()}</Void>)(mockHost(), mockNode("root") as unknown as HostNode, null);
		} catch (error) { message = error.toString(); }
		finally { dispose(); resetErrorHalt(); }
	});
	return message;
}

function held(map: DirShadowMap | null): DirShadowMap {
	if (map === null) { throw new Error("no shadow map attached"); }
	return map as DirShadowMap;
}

test "a spot and a point light each attach their own map, beside the sun's, with R3F's soft default" {
	const refs: Scene3DHandle[] = [];
	const root = mockNode("root");
	const dispose = render(element(<Void><Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
		<DirectionalLight castShadow={true} />
		<SpotLight angle={QUARTER} penumbra={0.5} distance={8.0} castShadow={true} shadowMapSize={256} />
		<PointLight castShadow={true} shadowMapSize={128} />
	</Scene3D></Void>), mockHost(), root as unknown as HostNode);
	try {
		const core = refs[0].renderer.core;
		const sun = held(core.shadow);
		const spot = held(core.spotShadow);
		const cube = held(core.cubeShadow);
		assert sun.kind === ShadowKind.Sun && spot.kind === ShadowKind.Spot && cube.kind === ShadowKind.Cube;
		assert sun.size === 512 && spot.size === 256 && cube.size === 128;
		assert sun.samplingKind === ShadowSamplingKind.Pcf && spot.samplingKind === ShadowSamplingKind.Pcf &&
			cube.samplingKind === ShadowSamplingKind.Pcf;
		assert refs[0].scene.lights[1].shadows && refs[0].scene.lights[2].shadows && !refs[0].scene.lights[0].shadows;
		let block: Vec<float32> = new Array(LIGHT_UNIFORM_LENGTH);
		assert collectLights(refs[0].scene, block).ok, "one caster of each kind is what Void accepts";
	} finally { dispose(); resetErrorHalt(); }
	assert refs[0].renderer.closed;
}

test "shadowNormalBias and shadowRadius reach the map of each kind and follow their props" {
	const refs: Scene3DHandle[] = [];
	const [bias, setBias] = createSignal<float32>(1.5);
	const [radius, setRadius] = createSignal<float32>(2.0);
	const root = mockNode("root");
	const dispose = render(element(<Void><Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
		<DirectionalLight castShadow={true} shadowNormalBias={bias()} shadowRadius={radius()} />
		<SpotLight angle={QUARTER} penumbra={0.5} distance={8.0} castShadow={true} shadowNormalBias={bias()} shadowRadius={radius()} />
		<PointLight castShadow={true} shadowNormalBias={bias()} shadowRadius={radius()} />
	</Scene3D></Void>), mockHost(), root as unknown as HostNode);
	try {
		const core = refs[0].renderer.core;
		const maps: DirShadowMap[] = [held(core.shadow), held(core.spotShadow), held(core.cubeShadow)];
		for (const map of maps) { assert approx(map.normalBias, 1.5) && approx(map.pcfScale, 2.0); }
		setBias(0.25); setRadius(4.0); flush();
		for (const map of maps) { assert approx(map.normalBias, 0.25) && approx(map.pcfScale, 4.0); }
	} finally { dispose(); resetErrorHalt(); }
}

test "an unset spot shadow takes Void's defaults of bias, normal bias and pcfScale" {
	const refs: Scene3DHandle[] = [];
	const root = mockNode("root");
	const dispose = render(element(<Void><Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
		<SpotLight angle={QUARTER} penumbra={0.5} distance={8.0} castShadow={true} />
	</Scene3D></Void>), mockHost(), root as unknown as HostNode);
	try {
		const spot = held(refs[0].renderer.core.spotShadow);
		assert approx(spot.bias, 0.01) && approx(spot.normalBias, 0.0) && approx(spot.pcfScale, 1.0) && approx(spot.opacity, 1.0);
	} finally { dispose(); resetErrorHalt(); }
}

function refusedFrame(root: MockNode): string {
	try { mockAreaHub(root.children[0]).layers()[0].prepare(64 as int32, 64 as int32); }
	catch (error) { return error.toString(); }
	return "";
}

function spot(size: () => int32): NeonNode {
	return element(<SpotLight angle={QUARTER} penumbra={0.5} distance={8.0} castShadow={true} shadowMapSize={size()} />);
}

test "four spots and four point lights cast shadows, each kind over one map" {
	const refs: Scene3DHandle[] = [];
	const size = (): int32 => 256;
	const dispose = render(element(<Void><Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
		{spot(size)}{spot(size)}{spot(size)}{spot(size)}
		<PointLight castShadow={true} /><PointLight castShadow={true} /><PointLight castShadow={true} /><PointLight castShadow={true} />
	</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	try {
		assert held(refs[0].renderer.core.spotShadow).size === 256;
		let block: Vec<float32> = new Array(LIGHT_UNIFORM_LENGTH);
		assert collectLights(refs[0].scene, block).ok, "four casters of each map are what Void accepts";
	} finally { dispose(); resetErrorHalt(); }
}

test "a frame refuses a fifth caster of one map and a second sun by name, and lights that share a map with unlike shadows" {
	const size = (): int32 => 256;
	const said = (scene: NeonNode): string => {
		const root = mockNode("root");
		const dispose = render(element(<Void>{scene}</Void>), mockHost(), root as unknown as HostNode);
		try { return refusedFrame(root); } finally { dispose(); resetErrorHalt(); }
	};
	const spots = said(element(<Scene3D>{spot(size)}{spot(size)}{spot(size)}{spot(size)}{spot(size)}</Scene3D>));
	assert spots.includes("Light: at most 4 of a Scene3D's spot Lights cast shadows at once"), spots;
	const cubes = said(element(<Scene3D>
		<PointLight castShadow={true} /><PointLight castShadow={true} /><PointLight castShadow={true} /><PointLight castShadow={true} /><PointLight castShadow={true} />
	</Scene3D>));
	assert cubes.includes("Light: at most 4 of a Scene3D's point, rectangle and capsule Lights cast shadows at once"), cubes;
	const suns = said(element(<Scene3D>
		<DirectionalLight castShadow={true} />
		<Light kind={LightKind.Directional} castShadow={true} />
	</Scene3D>));
	assert suns.includes("Light: only one directional Light casts shadows in a Scene3D"), suns;
	const unlike = said(element(<Scene3D>{spot(size)}{spot((): int32 => 512)}</Scene3D>));
	assert unlike.includes("Light: the spot Lights that cast shadows in a Scene3D share one shadow map, so shadowMapSize must be the same on each"), unlike;
}

test "one update hands a shadow to another light while every place is taken, for spots and for suns" {
	const refs: Scene3DHandle[] = [];
	const [night, setNight] = createSignal(false);
	const lamp = (on: () => boolean): NeonNode =>
		element(<SpotLight angle={QUARTER} penumbra={0.5} distance={8.0} castShadow={on()} />);
	const always = (): boolean => true;
	const dispose = render(element(<Void><Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
		{lamp((): boolean => night())}{lamp(always)}{lamp(always)}{lamp(always)}{lamp((): boolean => !night())}
		<DirectionalLight castShadow={night()} />
		<DirectionalLight castShadow={!night()} />
	</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	try {
		const sun = held(refs[0].renderer.core.shadow);
		setNight(true); flush();
		const lights = refs[0].scene.lights;
		assert lights[0].shadows && !lights[4].shadows;
		let block: Vec<float32> = new Array(LIGHT_UNIFORM_LENGTH);
		assert collectLights(refs[0].scene, block).ok, "four spots cast after the hand-over";
		assert held(refs[0].renderer.core.shadow) === sun, "the sun's map stays through the hand-over";
	} finally { dispose(); resetErrorHalt(); }
}

test "a light that stops casting leaves the map to the settings of the lights that still cast" {
	const refs: Scene3DHandle[] = [];
	const [second, setSecond] = createSignal(false);
	const dispose = render(element(<Void><Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
		<PointLight castShadow={true} shadowMapSize={128} shadowOpacity={0.25} />
		<PointLight castShadow={second()} shadowMapSize={512} />
	</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	try {
		setSecond(true); flush();
		setSecond(false); flush();
		const cube = held(refs[0].renderer.core.cubeShadow);
		assert cube.size === 128 && approx(cube.opacity, 0.25), `${cube.size} ${cube.opacity}`;
	} finally { dispose(); resetErrorHalt(); }
}

test "castShadow follows its prop on a point light, and the map goes with the last light that casts" {
	const refs: Scene3DHandle[] = [];
	const [first, setFirst] = createSignal(true);
	const [second, setSecond] = createSignal(false);
	const dispose = render(element(<Void><Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
		<PointLight castShadow={first()} />
		<PointLight castShadow={second()} />
	</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	try {
		const seen = (): string => {
			const lights = refs[0].scene.lights;
			return `${lights[0].shadows} ${lights[1].shadows} ${refs[0].renderer.core.cubeShadow !== null}`;
		};
		assert seen() === "true false true", seen();
		setSecond(true); setFirst(false); flush();
		assert seen() === "false true true", seen();
		setSecond(false); flush();
		assert seen() === "false false false", seen();
	} finally { dispose(); resetErrorHalt(); }
}

test "shadow props are refused on a light without castShadow and out of range, for the new kinds too" {
	assert refused((): NeonNode => element(<Scene3D><PointLight shadowRadius={2.0} /></Scene3D>))
		.includes("need castShadow");
	assert refused((): NeonNode => element(<Scene3D><SpotLight angle={QUARTER} penumbra={0.5} distance={8.0} shadowNormalBias={1.0} /></Scene3D>))
		.includes("need castShadow");
	assert refused((): NeonNode => element(<Scene3D><PointLight castShadow={true} shadowRadius={-1.0} /></Scene3D>))
		.includes("Light: invalid shadow settings");
	assert refused((): NeonNode => element(<Scene3D>
		<SpotLight angle={QUARTER} penumbra={0.5} distance={8.0} castShadow={true} shadowMapSize={0} />
	</Scene3D>)).includes("Light: invalid shadow settings");
}

test "a sun picks Godot's five-tap filter one texel apart, Pcf stays the default, and Pcf5 off the sun or beside shadowRadius is refused by name" {
	const refs: Scene3DHandle[] = [];
	const [filter, setFilter] = createSignal<ShadowSamplingKind>(ShadowSamplingKind.Pcf5);
	const root = mockNode("root");
	const dispose = render(element(<Void><Scene3D ref={(handle: Scene3DHandle): void => { refs.push(handle); }}>
		<DirectionalLight castShadow={true} shadowFilter={filter()} />
	</Scene3D></Void>), mockHost(), root as unknown as HostNode);
	try {
		const sun = held(refs[0].renderer.core.shadow);
		assert sun.samplingKind === ShadowSamplingKind.Pcf5 && approx(sun.pcfScale, 1.0);
		setFilter(ShadowSamplingKind.Pcf); flush();
		assert sun.samplingKind === ShadowSamplingKind.Pcf && approx(sun.pcfScale, 1.0);
	} finally { dispose(); resetErrorHalt(); }
	assert refused((): NeonNode => element(<Scene3D>
		<SpotLight angle={QUARTER} penumbra={0.5} distance={8.0} castShadow={true} shadowFilter={ShadowSamplingKind.Pcf5} />
	</Scene3D>)).includes("Light: shadowFilter Pcf5 samples a sun map only, not a Spot light's");
	assert refused((): NeonNode => element(<Scene3D>
		<DirectionalLight castShadow={true} shadowFilter={ShadowSamplingKind.Pcf5} shadowRadius={3.0} />
	</Scene3D>)).includes("Light: shadowRadius is Pcf's spread; Pcf5 samples one texel apart");
	assert refused((): NeonNode => element(<Scene3D><DirectionalLight shadowFilter={ShadowSamplingKind.Pcf} /></Scene3D>))
		.includes("need castShadow");
}
