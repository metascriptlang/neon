import { Pressable, TextInput, View, ViewHandle, Void } from "../../../src/components/primitives";
import { requestPointerLock, exitPointerLock, hasPointerLock } from "../../../src/components/pointerLock";
import { NeonNode } from "../../../src/render/hostTypes";
import { NeonEvent, preventDefault } from "../../../src/render/event";
import { AreaPointerEvent, VoidAreaHandle } from "../../../src/render/voidAreaHandle";
import { element } from "../../../src/macros/ui/element";
import { mountGuest } from "../../../src/platform/raiser/guest";

export { raiserDispatch, raiserDispose } from "../../../src/platform/raiser/guest";

let heard: string[] = [];
let field: ViewHandle | null = null;
let scene: VoidAreaHandle | null = null;

export function heardSoFar(): string {
	const all = heard.join(" ");
	heard = [];
	return all;
}

async function lockField(): Promise<void> {
	try {
		await (field as ViewHandle).requestPointerLock({ unadjustedMovement: true });
		heard.push("given");
	} catch (e) {
		heard.push((e as Error).message);
	}
}

export function askField(): void { const _asked = lockField(); }
export function leaveField(): void { (field as ViewHandle).exitPointerLock(); }
export function lockScene(): void { const _asked = (scene as VoidAreaHandle).requestPointerLock(); }
export function leaveScene(): void { (scene as VoidAreaHandle).exitPointerLock(); }

export function panes(root: int32): void { mountGuest(root, Panes); }
export function bar(root: int32): void { mountGuest(root, Bar); }
export function button(root: int32): void { mountGuest(root, Button); }
export function typing(root: int32): void { mountGuest(root, Typing); }

function Panes(): NeonNode {
	return element(<View style={{ flexDirection: "row" }}>
		<View style={{ width: 100, height: 100 }} ref={(h: ViewHandle): void => { field = h; }}
			onPointerMove={(e: NeonEvent): void => { heard.push(`field ${e.x} went ${e.movementX},${e.movementY}`); }}
			onPointerLockChange={(e: NeonEvent): void => { heard.push(`field holds ${(field as ViewHandle).hasPointerLock()}`); }} />
		<Void style={{ width: 100, height: 100 }} ref={(h: VoidAreaHandle): void => {
			scene = h;
			h.onPointer((e: AreaPointerEvent): void => { heard.push(`scene went ${e.dx}`); });
			h.onPointerLockChange((locked: boolean): void => { heard.push(`scene holds ${locked}`); });
		}} />
	</View>);
}

function Button(): NeonNode {
	return element(<Pressable style={{ width: 100, height: 100 }}
		onPress={(e: NeonEvent): void => { heard.push(`press ${e.pointerType}`); }}
		onHoverIn={(e: NeonEvent): void => { heard.push(`in ${e.pointerType}`); }}
		onHoverOut={(e: NeonEvent): void => { heard.push(`out ${e.pointerType}`); }} />);
}

function Bar(): NeonNode {
	return element(<View onPointerDown={(e: NeonEvent): void => { heard.push(`around ${e.defaultPrevented}`); }}>
		<View style={{ width: 100, height: 50 }} onPointerDown={(e: NeonEvent): void => { e.preventDefault(); }} />
		<View style={{ width: 100, height: 50 }} />
	</View>);
}

function Typing(): NeonNode {
	return element(<TextInput style={{ width: 100, height: 40 }}
		onKeyDown={(e: NeonEvent): void => { if (e.key === "x") { e.preventDefault(); } }}
		onChangeText={(t: string): void => { heard.push(t); }} />);
}
