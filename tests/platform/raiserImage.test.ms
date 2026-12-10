import { render, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { GuestProgram, GuestSlot, openGuest, loadGuest, callGuest, unboxInt } from "../../src/platform/raiser/native";
import { createVoidHost } from "../../src/platform/void/host";

const errors: string[] = [];
let shared: GuestProgram | null = null;

function program(): GuestProgram {
	if (shared !== null) { return shared as GuestProgram; }
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/app.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	shared = p;
	return p;
}

function imageErrors(p: GuestProgram): int32 {
	const got = callGuest(p, "imageErrors", []);
	if (!got.ok) { throw new Error(got.error); }
	return unboxInt(got.value.root) as int32;
}

test "a guest Image that cannot be read is reported as the program's error, not thrown from the host's frame" {
	const p = program();
	const vh = createVoidHost();
	const unmount = render(element(<GuestSlot program={p} view="missingImage" />), vh.host, vh.root as HostNode);
	const before = errors.length;
	vh.layout(200.0, 200.0, 1.0);
	const reported = errors.slice(before);
	assert reported.length === 1 && reported[0].includes(`Image source "tests/platform/fixtures/missing.png" cannot be read`), reported.join(" | ");
	unmount();
}

test "a guest Image with its own onError hears the failure, and the program reports nothing" {
	const p = program();
	const vh = createVoidHost();
	const unmount = render(element(<GuestSlot program={p} view="heardImage" />), vh.host, vh.root as HostNode);
	const heard = imageErrors(p);
	const before = errors.length;
	vh.layout(200.0, 200.0, 1.0);
	assert imageErrors(p) === heard + 1, "the guest's onError ran";
	assert errors.length === before, errors.slice(before).join(" | ");
	unmount();
}

