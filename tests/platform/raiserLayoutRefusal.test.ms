import { render, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { GuestProgram, GuestSlot, openGuest, loadGuest, callGuest } from "../../src/platform/raiser/native";
import { unboxFloat } from "msc/embed/index";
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

test "a guest that scrolls its own ScrollView hears onScroll once its call has returned, as a browser queues it" {
	errors.length = 0;
	const p = program();
	const vh = createVoidHost();
	const unmount = render(element(<View>
		<GuestSlot program={p} view="scrollingStrip" />
	</View>), vh.host, vh.root as HostNode);
	vh.layout(400.0, 300.0, 1.0);
	const jumped = callGuest(p, "jump", []);
	assert jumped.ok, jumped.ok ? "" : jumped.error;
	assert errors.length === 0, errors.join(" | ");
	assert unboxFloat(jumped.value.root) === -1, `onScroll ran inside the call that scrolled: ${unboxFloat(jumped.value.root)}`;
	const heard = callGuest(p, "heardScroll", []);
	assert heard.ok && unboxFloat(heard.value.root) === 40, heard.ok ? `heard ${unboxFloat(heard.value.root)}` : heard.error;
	unmount();
}
