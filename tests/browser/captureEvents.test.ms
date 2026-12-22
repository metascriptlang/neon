import { domHost, documentBody } from "../../src/platform/browser/dom";
import { render } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { NeonEvent } from "../../src/render/event";
import { View } from "../../src/components/primitives";

extern function js(code: cstring): string from "String((0, eval)(#))";

test "a View's capture handlers hear first in the browser too, and what they stop reaches no content and scrolls nothing" {
	const log: string[] = [];
	const first = (name: string): ((e: NeonEvent) => void) => (e: NeonEvent): void => {
		log.push(`${name} ${e.button} ${e.deltaY}`);
		if (e.button === 3 || e.metaKey) { e.stopPropagation(); }
	};
	const dispose = render(element(
		<View nativeID="outer" style={{ width: 200, height: 100 }} onPointerDownCapture={first("down")} onPointerMoveCapture={first("move")}
			onPointerUpCapture={first("up")} onWheelCapture={first("wheel")}>
			<View nativeID="inner" style={{ width: 100, height: 50 }} onPointerDown={(e: NeonEvent): void => { log.push("content"); }} />
		</View>
	), domHost(), documentBody());
	js(`globalThis.neonSend = (kind, init) => {
		const event = new (kind === "wheel" ? WheelEvent : PointerEvent)(kind, { bubbles: true, cancelable: true, pointerType: "mouse", ...init });
		return document.getElementById("inner").dispatchEvent(event);
	}`);
	const said = (): string => { const now = log.join("|"); log.length = 0; return now; };
	js(`neonSend("pointerdown", { button: 1, buttons: 4 })`);
	js(`neonSend("pointermove", { button: -1, buttons: 4 })`);
	js(`neonSend("pointerup", { button: 1, buttons: 0 })`);
	const middle = said();
	assert middle === "down 3 0|move 3 0|up 3 0", middle;
	js(`neonSend("pointerdown", { button: 0, buttons: 1 })`);
	const left = said();
	assert left === "down 1 0|content", left;
	assert js(`neonSend("wheel", { deltaY: 40, metaKey: true })`) === "false", "a stopped wheel scrolls nothing";
	assert js(`neonSend("wheel", { deltaY: 40 })`) === "true", "a wheel let through scrolls";
	const wheels = said();
	assert wheels === "wheel 0 -40|wheel 0 -40", wheels;
	dispose();
}
