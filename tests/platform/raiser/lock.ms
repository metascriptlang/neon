import { View, ViewHandle, Void } from "../../../src/components/primitives";
import { NeonNode } from "../../../src/render/hostTypes";
import { NeonEvent } from "../../../src/render/event";
import { AreaPointerEvent, VoidAreaHandle } from "../../../src/render/voidAreaHandle";
import { element } from "../../../src/macros/ui/element";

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

export function Panes(): NeonNode {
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
