import { domHost, documentBody } from "../../src/platform/browser/dom";
import { render } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { Text, View, ViewHandle } from "../../src/components/primitives";
import { requestPointerLock, exitPointerLock, hasPointerLock } from "../../src/components/pointerLock";
import { createSignal } from "../../src/core/signal";
import { NeonEvent } from "../../src/render/event";

extern function onPage(name: string, call: () => void): void from "((name, call) => { globalThis[name] = call; })(#, #)";

const [log, setLog] = createSignal("");
const say = (s: string): void => { setLog(log() + s); };

let field: ViewHandle | null = null;
let turned: number = 0;

async function lock(): Promise<void> {
	try {
		await (field as ViewHandle).requestPointerLock();
		say("given;");
	} catch (e) {
		say(`refused ${(e as Error).message};`);
	}
}

render(element(<View>
	<View accessibilityLabel="Field" style={{ width: 200, height: 70, backgroundColor: "#dddddd" }}
		ref={(h: ViewHandle): void => { field = h; }}
		onPointerDown={(e: NeonEvent): void => { const _asked = lock(); }}
		onPointerMove={(e: NeonEvent): void => { if ((field as ViewHandle).hasPointerLock()) { turned += e.movementX; } }}
		onPointerUp={(e: NeonEvent): void => { say(`up at ${e.x} turned ${turned};`); turned = 0; (field as ViewHandle).exitPointerLock(); }}
		onPointerLockChange={(e: NeonEvent): void => { say((field as ViewHandle).hasPointerLock() ? "locked;" : "free;"); }} />
	<Text>Other</Text>
	<span id="log">{log()}</span>
</View>), domHost(), documentBody());

extern class PageLocation { hash: string; }
extern const location: PageLocation;
if (location.hash === "#unasked") { const _asked = lock(); }
onPage("lockThenLeave", (): void => { const _asked = lock(); (field as ViewHandle).exitPointerLock(); });
