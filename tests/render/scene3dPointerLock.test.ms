import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { element } from "../../src/macros/ui/element";
import { Show } from "../../src/macros/ui/flow";
import { AreaPointerKind } from "../../src/render/voidAreaHandle";
import { Void } from "../../src/components/primitives";
import { Scene3D, Scene3DHandle, Camera3D, PointerLockControls, PointerLockControlsHandle } from "../../src/components/scene3d";
import { WindowArea, deliverPointer, drainInput } from "../../src/platform/void/windowHost";
import { NodeId3D } from "../../../void/src/void3d/scene";
import { Vec3, vec3 } from "../../../void/src/math/math3d";
import { FakeLock, openLockable } from "../platform/lockWindow";

const TURN = 0.002;

interface Rig {
	area: WindowArea;
	lock: FakeLock;
	scene: Scene3DHandle;
	camera: NodeId3D;
	controls: PointerLockControlsHandle;
	log: string[];
	setShown: (shown: boolean) => void;
}

function rig(lockOnClick: boolean): Rig {
	const lock = new FakeLock();
	const scenes: Scene3DHandle[] = [];
	const cameras: NodeId3D[] = [];
	const handles: PointerLockControlsHandle[] = [];
	const log: string[] = [];
	const [shown, setShown] = createSignal(true);
	// A scene in a <Void> of its own hears the pointer before anything is painted.
	const area = openLockable(element(<Void><Void style={{ width: 400, height: 200 }}>
		<Scene3D ref={(value: Scene3DHandle): void => { scenes.push(value); }}>
			<Camera3D active={true} position={vec3(0.0, 1.0, 5.0)} ref={(value: NodeId3D): void => { cameras.push(value); }} />
			<Show when={shown()}>
				<PointerLockControls lockOnClick={lockOnClick} maxPolarAngle={2.0}
					ref={(value: PointerLockControlsHandle): void => { handles.push(value); }}
					onChange={(): void => { log.push("change"); }}
					onLock={(): void => { log.push("lock"); }}
					onUnlock={(): void => { log.push("unlock"); }} />
			</Show>
		</Scene3D>
	</Void></Void>), lock);
	flush();
	return { area, lock, scene: scenes[0], camera: cameras[0], controls: handles[0], log, setShown: (on: boolean): void => { setShown(on); } };
}

function click(r: Rig): void {
	for (const pressed of [true, false]) {
		deliverPointer(r.area, { kind: AreaPointerKind.Button, pixelX: 30.0, pixelY: 40.0, button: 1 as int32, pressed, dx: 0.0, dy: 0.0 });
	}
}

function turn(r: Rig, dx: float64, dy: float64): void {
	deliverPointer(r.area, { kind: AreaPointerKind.Motion, pixelX: 30.0, pixelY: 40.0, button: 0 as int32, pressed: false, dx, dy });
	drainInput(r.area);
}

// Where the camera looks: a row vector times its rotation, from -z.
function gaze(r: Rig): Vec3 {
	const m = r.scene.scene.locals[r.camera.index].rotation.toMatrix();
	return vec3(-m.m31, -m.m32, -m.m33);
}

function near(a: float64, b: float64): boolean { return Math.abs(a - b) < 0.0001; }

test "a click locks the pointer, and the mouse then turns the camera where it stands" {
	const r = rig(true);
	turn(r, 100.0, 0.0);
	assert near(gaze(r).x, 0.0) && r.log.length === 0, "a free pointer turns nothing";
	click(r);
	assert r.lock.held && r.controls.isLocked() && r.log.join(",") === "lock", r.log.join(",");
	turn(r, 100.0, 0.0);
	const right = gaze(r);
	assert near(right.x, Math.sin(100.0 * TURN)) && near(right.y, 0.0), `the mouse goes right, the view turns right: ${right.x}, ${right.y}`;
	turn(r, 0.0, -50.0);
	assert near(gaze(r).y, Math.sin(50.0 * TURN)), `the mouse goes up, the view looks up: ${gaze(r).y}`;
	assert r.scene.scene.locals[r.camera.index].position == vec3(0.0, 1.0, 5.0), "the camera stays where it is";
	assert r.log.join(",") === "lock,change,change", r.log.join(",");
	r.controls.unlock();
	assert !r.lock.held && r.log.join(",") === "lock,change,change,unlock", r.log.join(",");
}

test "the view stops at maxPolarAngle and straight up, and turns on from there" {
	const r = rig(true);
	click(r);
	turn(r, 0.0, 5000.0);
	assert near(gaze(r).y, Math.cos(2.0)), `down to 2 radians from up: ${gaze(r).y}`;
	turn(r, 0.0, -5000.0);
	assert near(gaze(r).y, 1.0), `straight up: ${gaze(r).y}`;
	turn(r, 100.0, 0.0);
	turn(r, 0.0, 785.398);
	const at = gaze(r);
	assert near(at.y, 0.0) && near(at.x, Math.sin(100.0 * TURN)), `the turn made while looking up is kept: ${at.x}, ${at.y}`;
}

test "without lockOnClick only the ref locks, and controls that unmount give the pointer back" {
	const r = rig(false);
	click(r);
	assert !r.lock.held && r.log.length === 0;
	const asked = r.controls.lock();
	assert r.lock.held;
	await asked;
	flush((): void => { r.setShown(false); });
	assert !r.lock.held, "nobody turns the camera now, so the cursor is back";
	turn(r, 100.0, 0.0);
	assert near(gaze(r).x, 0.0);
}
