import { Accessor, untrack } from "../../core/signal";
import { createRenderEffect } from "../../core/effect";
import { Cleanup } from "../../core/types";
import { onCleanup } from "../../core/cleanup";
import { useContext } from "../../render/context";
import { NeonEvent } from "../../render/event";
import { VoidAreaHandle } from "../../render/voidAreaHandle";
import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import { Vec3, Mat4, Quat, vec3, eulerQuat, quatOfRotation } from "../../../../void/src/math/math3d";
import { ProjectionKind, CameraProjection } from "../../../../void/src/void3d/camera";
import { NodeId3D, NO_NODE_3D, Transform3D, setLocal, setCameraOf, syncWorld, cameraViewOf } from "../../../../void/src/void3d/scene";
import { controlledCamera, mountOwned, requireScene, selectCamera, valueOr } from "./core";
import { Pointer3D, PointerDrag, pointerScope } from "./pointer";

export enum OrbitAction {
	None,
	Rotate,
	Pan,
}

export interface OrbitMouseButtons {
	left: OrbitAction;
	middle: OrbitAction;
	right: OrbitAction;
}

// drei <OrbitControls> over three's OrbitControls: a drag orbits the target or pans it as `mouseButtons` says, the wheel dollies a perspective camera and scales an orthographic one.
export interface OrbitControlsProps {
	target?: Accessor<Vec3> | null;
	enableRotate?: Accessor<boolean> | null;
	enableZoom?: Accessor<boolean> | null;
	enablePan?: Accessor<boolean> | null;
	rotateSpeed?: Accessor<float32> | null;
	zoomSpeed?: Accessor<float32> | null;
	panSpeed?: Accessor<float32> | null;
	minDistance?: Accessor<float32> | null;
	maxDistance?: Accessor<float32> | null;
	minPolarAngle?: Accessor<float32> | null;
	maxPolarAngle?: Accessor<float32> | null;
	mouseButtons?: Accessor<OrbitMouseButtons> | null;
	onChange?: (() => void) | null;
}

// three OrbitControls keeps the polar angle this far inside the poles so the view never flips.
const POLE_EPS: float32 = 0.000001;
const PI: float32 = 3.141592653589793;
const RIGHT_BUTTON: number = 2;
const MIDDLE_BUTTON: number = 3;
const MOUSE_BUTTONS: OrbitMouseButtons = { left: OrbitAction.Rotate, middle: OrbitAction.Rotate, right: OrbitAction.Pan };

export function OrbitControls(props: OrbitControlsProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = requireScene("OrbitControls");
		const router = useContext(pointerScope);
		if (router === null) { throw new Error("OrbitControls: mount inside Scene3D"); }
		mountOwned((): void => {
			const state = scope.state;
			const scene = state.handle.scene;
			const pointer = router as Pointer3D;
			const area: VoidAreaHandle = pointer.area;
			let target: Vec3 = props.target === null ? vec3(0.0, 0.0, 0.0) : untrack(props.target as () => Vec3);
			let mode = OrbitAction.None;
			let lastX: float32 = 0.0;
			let lastY: float32 = 0.0;
			let aimed: NodeId3D | null = null;

			const camera = (): NodeId3D => {
				const active = controlledCamera(scope);
				if (active === null || !scene.isLive(active as NodeId3D)) { throw new Error("OrbitControls: needs an active Camera3D"); }
				return active as NodeId3D;
			};

			const viewHeight = (): float32 => {
				const height = (area.pixelHeight() as float32) / area.scale();
				return height > 0.0 ? height : 1.0;
			};

			const worldPosition = (id: NodeId3D): Vec3 => {
				syncWorld(scene);
				return scene.worlds[id.index].position();
			};

			const unscaled = (m: Mat4): Mat4 => {
				const x = Math.sqrt(m.m11 * m.m11 + m.m12 * m.m12 + m.m13 * m.m13) as float32;
				const y = Math.sqrt(m.m21 * m.m21 + m.m22 * m.m22 + m.m23 * m.m23) as float32;
				const z = Math.sqrt(m.m31 * m.m31 + m.m32 * m.m32 + m.m33 * m.m33) as float32;
				return {
					...m,
					m11: m.m11 / x, m12: m.m12 / x, m13: m.m13 / x,
					m21: m.m21 / y, m22: m.m22 / y, m23: m.m23 / y,
					m31: m.m31 / z, m32: m.m32 / z, m33: m.m33 / z,
				};
			};

			const localPose = (id: NodeId3D, position: Vec3, rotation: Quat): Transform3D => {
				const scale = vec3(1.0, 1.0, 1.0);
				const parent = scene.parents[id.index];
				if (parent === NO_NODE_3D) { return { position, rotation, scale }; }
				syncWorld(scene);
				const inverse = scene.worlds[parent].inverseAffine();
				return { position: position * inverse, rotation: quatOfRotation(unscaled(rotation.toMatrix() * inverse)), scale };
			};

			// three Spherical with y up: theta around y from +z, phi down from +y.
			const pose = (id: NodeId3D, radius: float32, theta: float32, phi: float32, notify: boolean): void => {
				const lowPole = Math.max(valueOr<float32>(props.minPolarAngle, 0.0), POLE_EPS) as float32;
				const highPole = Math.min(valueOr<float32>(props.maxPolarAngle, PI), PI - POLE_EPS) as float32;
				const polar = Math.min(Math.max(phi, lowPole), highPole) as float32;
				const near = valueOr<float32>(props.minDistance, 0.0);
				const far = valueOr<float32>(props.maxDistance, Infinity as float32);
				const distance = Math.min(Math.max(radius, near), far) as float32;
				const across = Math.sin(polar) as float32;
				const offset = vec3(
					distance * across * (Math.sin(theta) as float32),
					distance * (Math.cos(polar) as float32),
					distance * across * (Math.cos(theta) as float32),
				);
				const pitch = PI / 2.0 - polar;
				setLocal(scene, id, localPose(id, target + offset, eulerQuat(-pitch, theta, 0.0)));
				state.invalidate();
				const changed = props.onChange;
				if (notify && changed !== null) { (changed as () => void)(); }
			};

			const spherical = (id: NodeId3D): Vec3 => {
				const offset = worldPosition(id) - target;
				const radius = offset.length();
				if (radius <= 0.0) { return vec3(0.0, 0.0, PI / 2.0); }
				const cosPolar = Math.min(Math.max(offset.y / radius, -1.0), 1.0);
				return vec3(radius, Math.atan2(offset.x, offset.z) as float32, Math.acos(cosPolar) as float32);
			};

			const rotate = (dx: float32, dy: float32): void => {
				const id = camera();
				const at = spherical(id);
				const turn = 2.0 * PI * valueOr<float32>(props.rotateSpeed, 1.0) / viewHeight();
				pose(id, at.x, at.y - dx * turn, at.z - dy * turn, true);
			};

			const pan = (dx: float32, dy: float32): void => {
				const id = camera();
				const at = spherical(id);
				const view = cameraViewOf(scene, id);
				if (!view.ok) { throw new Error("OrbitControls: the active camera has no world pose: " + view.error.toString()); }
				let span: float32 = 0.0;
				const projection = view.value.projection;
				match (projection.kind) {
					ProjectionKind.Perspective => { span = 2.0 * at.x * (Math.tan(projection.fovY / 2.0) as float32) / viewHeight(); },
					ProjectionKind.Orthographic => { span = projection.worldPerTexel * area.scale(); },
				}
				span = span * valueOr<float32>(props.panSpeed, 1.0);
				const yaw = at.y;
				const pitch = PI / 2.0 - at.z;
				const right = vec3(Math.cos(yaw) as float32, 0.0, -(Math.sin(yaw) as float32));
				const up = vec3(
					-(Math.sin(yaw) as float32) * (Math.sin(pitch) as float32),
					Math.cos(pitch) as float32,
					-(Math.cos(yaw) as float32) * (Math.sin(pitch) as float32),
				);
				target = target - right.scaled(dx * span) + up.scaled(dy * span);
				pose(id, at.x, at.y, at.z, true);
			};

			// three scales an orthographic view by `zoom`; Void's equivalent is the world size of a texel.
			const zoomOrthographic = (id: NodeId3D, worldPerTexel: float32): void => {
				for (const entry of state.cameras) {
					if (entry.node != id) { continue; }
					const projection = entry.camera.projection;
					if (projection.kind !== ProjectionKind.Orthographic) { throw new Error("OrbitControls: the active camera is not orthographic"); }
					const next: CameraProjection = { kind: ProjectionKind.Orthographic, worldPerTexel, snap: projection.snap };
					entry.camera = { ...entry.camera, projection: next };
					setCameraOf(scene, id, entry.camera);
					selectCamera(state);
					state.invalidate();
					const changed = props.onChange;
					if (changed !== null) { (changed as () => void)(); }
					return;
				}
				throw new Error("OrbitControls: the active camera is not a Camera3D of this Scene3D");
			};

			const aim = (notify: boolean): void => {
				const active = controlledCamera(scope);
				if (active === null || !scene.isLive(active as NodeId3D)) { return; }
				aimed = active;
				const at = spherical(active as NodeId3D);
				pose(active as NodeId3D, at.x, at.y, at.z, notify);
			};

			// drei makes new controls, which aim, for each camera that becomes the scene's: one swapped in, or one whose
			// content is placed after this component mounted.
			const follow = (): void => {
				const active = controlledCamera(scope);
				if (active !== null && (aimed === null || (active as NodeId3D) !== (aimed as NodeId3D))) { aim(false); }
			};
			state.cameraFollowers.push(follow);
			onCleanup((): void => {
				state.cameraFollowers = state.cameraFollowers.filter((other: () => void): boolean => other !== follow);
			});

			const drag: PointerDrag = {
				begin: (x: float32, y: float32, e: NeonEvent): boolean => {
					const buttons = valueOr<OrbitMouseButtons>(props.mouseButtons, MOUSE_BUTTONS);
					const action = e.button === RIGHT_BUTTON ? buttons.right : e.button === MIDDLE_BUTTON ? buttons.middle : buttons.left;
					const allowed = match (action) {
						OrbitAction.None => false,
						OrbitAction.Rotate => valueOr<boolean>(props.enableRotate, true),
						OrbitAction.Pan => valueOr<boolean>(props.enablePan, true),
					};
					if (!allowed) { return false; }
					mode = action;
					lastX = x;
					lastY = y;
					return true;
				},
				drag: (x: float32, y: float32, e: NeonEvent): void => {
					const dx = x - lastX;
					const dy = y - lastY;
					if (dx === 0.0 && dy === 0.0) { return; }
					lastX = x;
					lastY = y;
					match (mode) {
						OrbitAction.Rotate => { rotate(dx, dy); },
						OrbitAction.Pan => { pan(dx, dy); },
						OrbitAction.None => {},
					}
				},
				end: (x: float32, y: float32, e: NeonEvent): void => { mode = OrbitAction.None; },
				// three getZoomScale: 0.95 per step; Ion's wheel dy > 0 turns away from the user, which dollies in.
				wheel: (x: float32, y: float32, e: NeonEvent): boolean => {
					if (!valueOr<boolean>(props.enableZoom, true) || e.deltaY === 0) { return false; }
					const id = camera();
					const step = Math.pow(0.95, valueOr<float32>(props.zoomSpeed, 1.0)) as float32;
					const factor = e.deltaY > 0 ? step : 1.0 / step;
					const view = cameraViewOf(scene, id);
					if (!view.ok) { throw new Error("OrbitControls: the active camera has no world pose: " + view.error.toString()); }
					const projection = view.value.projection;
					match (projection.kind) {
						ProjectionKind.Perspective => {
							const at = spherical(id);
							pose(id, at.x * factor, at.y, at.z, true);
						},
						ProjectionKind.Orthographic => { zoomOrthographic(id, projection.worldPerTexel * factor); },
					}
					return true;
				},
			};
			onCleanup(pointer.addDrag(drag, scope.inView));
			if (props.target !== null) {
				createRenderEffect<Vec3>(
					(prev: Vec3 | null): Vec3 => (props.target as () => Vec3)(),
					(value: Vec3, prev: Vec3 | null): Cleanup | null => {
						target = value;
						aim(true);
						return null;
					},
				);
			} else {
				aim(false);
			}
		});
	};
}
