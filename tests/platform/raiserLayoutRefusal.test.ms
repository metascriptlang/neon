import { render, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { GuestProgram, GuestSlot, openGuest, loadGuest } from "../../src/platform/raiser/native";
import { createVoidHost } from "../../src/platform/void/host";

const errors: string[] = [];

function program(): GuestProgram {
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/app.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return p;
}

test "a guest onLayout that never settles is the program's error, not thrown from the host's frame, and the window keeps laying out" {
	const p = program();
	const vh = createVoidHost();
	const unmount = render(element(<View>
		<GuestSlot program={p} view="loopingLayout" />
	</View>), vh.host, vh.root as HostNode);
	let thrown = "";
	try { vh.layout(400.0, 300.0, 1.0); } catch (e) { thrown = e.message; }
	assert thrown === "", `the refusal escaped the frame: ${thrown}`;
	assert errors.length === 1 && errors[0].includes("still change the layout after 8 passes"), errors.join(" | ");
	unmount();
	vh.layout(300.0, 300.0, 1.0);
}
