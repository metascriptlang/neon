export { AssetHolder, createAssetHolder, preloadAssets } from "../render/assetHolder";
export { holdFirstFrame } from "../../../void/src/host/firstFrame";
when (raiser) {
	export {
		Scene3D, Group, Mesh, Camera3D, DirectionalLight, PointLight, Label3D, Gltf, Particles, ParticlesProps, RenderTexture, RenderTextureHandle, useFrame,
		useTexture, useGltf, gltfMaterials, editGltf, createMaterial, describedMaterial, appSegments, AppSegments, MeshMaterial, TextureOptions, GltfRef, MaterialProps, GltfProps, GltfGraph, GltfMorph, Pointer3DEvent, PointerProps,
		Scene3DProps, NodeProps, TransformProps, MeshProps, Camera3DProps, DirectionalLightProps, PointLightProps, Label3DProps,
	} from "../platform/raiser/scene3d";
	export { whiteMaterialBlock } from "./scene3d/materialBlock";
	export { GltfLoad, GltfMaterialEdit, GltfMaterialInfo, GltfNodeEdit } from "./scene3d/gltfEdit";
} else {
	export { Scene3DHandle, viewCamera } from "./scene3d/core";
	export { Scene3D } from "./scene3d/scene";
	export { Group } from "./scene3d/group";
	export { Gltf } from "./scene3d/gltf";
	export { Light, DirectionalLight, PointLight, SpotLight, DirectionalLightProps, PointLightProps, SpotLightProps } from "./scene3d/light";
	export { Mesh } from "./scene3d/mesh";
	export { createMaterial, MaterialProps, appSegments, AppSegments, MeshMaterial } from "./scene3d/material";
	export { describedMaterial } from "./scene3d/describedMaterial";
	export { whiteMaterialBlock } from "./scene3d/materialBlock";
	export { Camera3D } from "./scene3d/camera";
	export { GltfProps, GltfGraph, GltfMorph, gltfData } from "./scene3d/gltf";
	export { ObjectAnimation, MeshFrameAnimation } from "./scene3d/animation";
	export { GltfMount, GltfScope, gltfScope } from "./scene3d/gltf";
	export { Clip, ClipHandle } from "./scene3d/animation";
	export { Node, NodeElementProps } from "./scene3d/node";
	export {
		NodeProps, TransformProps, NodeScope, SceneState,
		useScene3D, useSceneNode, mountOwned, requireScene, localOf, bindNode, ownNode, mountNodeChildren, onBeforeRefresh,
	} from "./scene3d/core";
	export { Detailed } from "./scene3d/detailed";
	export { Center } from "./scene3d/center";
	export { Particles, ParticlesProps } from "./scene3d/particles";
	export { Label3D } from "./scene3d/label3d";
	export { RenderTexture, RenderTextureHandle } from "./scene3d/renderTexture";
	export { useFrame } from "../render/voidClock";
	export { Pointer3DEvent, PointerProps } from "./scene3d/pointer";
	export { OrbitControls, OrbitControlsProps, OrbitAction, OrbitMouseButtons } from "./scene3d/orbitControls";
	export { PointerLockControls, PointerLockControlsProps, PointerLockControlsHandle } from "./scene3d/pointerLockControls";
	export { Decal, DecalProps, DecalNormalFade } from "./scene3d/decal";
	export { Line, LineProps } from "./scene3d/line";
	export { useTexture, useGltf, gltfMaterials, editGltf, assetUrlScope, AssetUrl, TextureOptions } from "./scene3d/assets";
	export { GltfLoad, GltfMaterialEdit, GltfMaterialInfo, GltfNodeEdit } from "./scene3d/gltfEdit";
}
