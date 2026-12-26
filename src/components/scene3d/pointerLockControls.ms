import { onCleanup } from "../../core/cleanup";
import { untrack } from "../../core/signal";
import { Accessor } from "../../core/signal";
import { useContext } from "../../render/context";
import { applyRef } from "../../render/bind";
import { Host, HostNode, NeonNode } from "../../render/hostTypes";
import { PointerLockOptions } from "../../render/pointerLock";
import { Quat } from "../../../../void/src/math/math3d";
import { NodeId3D, setLocal } from "../../../../void/src/void3d/scene";
import { controlledCamera, mountOwned, requireScene, valueOr } from "./core";
import { Pointer3D, pointerScope } from "./pointer";

export interface PointerLockControlsHandle {
	lock: (options?: PointerLockOptions) => Promise<void>;
	unlock: () => void;
	isLocked: () => boolean;
}

// drei <PointerLockControls> over three's PointerLockControls: a click on the scene locks the pointer, and the mouse then
// turns the camera in place. While enabled, the scene's nodes are hit from the middle of the view.
export interface PointerLockControlsProps {
	enabled?: Accessor<boolean> | null;
	// false leaves the lock to the ref, for a game that starts from a button; drei names that button with `selector`.
	lockOnClick?: Accessor<boolean> | null;
	pointerSpeed?: Accessor<float32> | null;
	minPolarAngle?: Accessor<float32> | null;
	maxPolarAngle?: Accessor<float32> | null;
	ref?: ((handle: PointerLockControlsHandle) => void) | null;
	onChange?: (() => void) | null;
	onLock?: (() => void) | null;
	onUnlock?: (() => void) | null;
}

const PI: float32 = 3.141592653589793;
const RADIANS_PER_POINT: float32 = 0.002;
const POLE: float32 = 0.9999999;

interface Euler {
	x: float32;
	y: float32;
	z: float32;
}

// three Euler.setFromQuaternion and Quaternion.setFromEuler in the order YXZ: a turn, a nod, a roll.
function eulerOf(q: Quat): Euler {
	const m = q.toMatrix();
	const x = Math.asin(-Math.min(Math.max(m.m32, -1.0), 1.0)) as float32;
	if (Math.abs(m.m32) >= POLE) { return { x, y: Math.atan2(-m.m13, m.m11) as float32, z: 0.0 }; }
	return { x, y: Math.atan2(m.m31, m.m33) as float32, z: Math.atan2(m.m12, m.m22) as float32 };
}

function quatOf(e: Euler): Quat {
	const c1 = Math.cos(e.x * 0.5) as float32;
	const c2 = Math.cos(e.y * 0.5) as float32;
	const c3 = Math.cos(e.z * 0.5) as float32;
	const s1 = Math.sin(e.x * 0.5) as float32;
	const s2 = Math.sin(e.y * 0.5) as float32;
	const s3 = Math.sin(e.z * 0.5) as float32;
	return {
		x: s1 * c2 * c3 + c1 * s2 * s3,
		y: c1 * s2 * c3 - s1 * c2 * s3,
		z: c1 * c2 * s3 - s1 * s2 * c3,
		w: c1 * c2 * c3 + s1 * s2 * s3,
	};
}

export function PointerLockControls(props: PointerLockControlsProps): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const scope = requireScene("PointerLockControls");
		const router = useContext(pointerScope);
		if (router === null) { throw new Error("PointerLockControls: mount inside Scene3D"); }
		mountOwned((): void => {
			const pointer = router as Pointer3D;
			const area = pointer.area;
			const scene = scope.state.handle.scene;
			const enabled = (): boolean => untrack((): boolean => valueOr<boolean>(props.enabled, true));

			const look = (movementX: float32, movementY: float32): void => {
				const active = controlledCamera(scope);
				if (active === null || !scene.isLive(active as NodeId3D)) { throw new Error("PointerLockControls: needs an active Camera3D"); }
				const camera = active as NodeId3D;
				const local = scene.locals[camera.index];
				const turn = RADIANS_PER_POINT * valueOr<float32>(props.pointerSpeed, 1.0);
				const at = eulerOf(local.rotation);
				const low = PI / 2.0 - valueOr<float32>(props.maxPolarAngle, PI);
				const high = PI / 2.0 - valueOr<float32>(props.minPolarAngle, 0.0);
				const x = Math.min(Math.max(at.x - movementY * turn, low), high) as float32;
				setLocal(scene, camera, { ...local, rotation: quatOf({ x, y: at.y - movementX * turn, z: at.z }) });
				scope.state.invalidate();
				const changed = props.onChange;
				if (changed !== null) { (changed as () => void)(); }
			};

			const lock = async (): Promise<void> => {
				try {
					await area.requestPointerLock();
				} catch (e) {
					console.error(`PointerLockControls: ${(e as Error).message}`);
				}
			};

			onCleanup(pointer.addLook({
				enabled,
				click: (): void => {
					if (!area.hasPointerLock() && untrack((): boolean => valueOr<boolean>(props.lockOnClick, true))) { const _asked = lock(); }
				},
				look: (dx: float32, dy: float32): void => { untrack((): void => { look(dx, dy); }); },
			}));
			onCleanup(area.onPointerLockChange((locked: boolean): void => {
				const heard = locked ? props.onLock : props.onUnlock;
				if (heard !== null) { (heard as () => void)(); }
			}));
			onCleanup((): void => { area.exitPointerLock(); });
			const ref = props.ref;
			if (ref !== null) {
				applyRef<PointerLockControlsHandle>({
					lock: area.requestPointerLock,
					unlock: area.exitPointerLock,
					isLocked: area.hasPointerLock,
				}, ref as (handle: PointerLockControlsHandle) => void);
			}
		});
	};
}
