import { render, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { GuestProgram, GuestSlot, openGuest, loadGuest } from "../../src/platform/raiser/native";
import { createVoidHost } from "../../src/platform/void/host";

const errors: string[] = [];

test "a guest style with a grid track list is refused by name, not dropped" {
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/app.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	const vh = createVoidHost();
	const unmount = render(element(<View><GuestSlot program={p} view="gridView" /></View>), vh.host, vh.root as HostNode);
	try { vh.layout(400.0, 300.0, 1.0); } catch (e) { errors.push(e.message); }
	assert errors.join(" | ").includes("gridTemplateColumns"), `got: ${errors.join(" | ")}`;
	unmount();
}
