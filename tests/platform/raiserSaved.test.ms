import { render, mockHost, mockNode, mockToString, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { View } from "../../src/components/primitives";
import { mkdir } from "std/fs";
import { GuestProgram, GuestSlot, openGuest, compileGuest, loadGuest, callGuest, closeGuest, saveGuest, loadSavedGuest, GuestOptions, hostString, boxInt, unboxInt } from "../../src/platform/raiser/native";
import { declareRoutine, implementRoutine, HostCall, RaiserValue } from "msc/embed/index";
import { installedProjectConfig } from "msc/checker/prelude";
import { errors, opened, loaded, written, messages } from "./guestRig";

function shown(p: GuestProgram): string {
	const root = mockNode("root");
	const unmount = render(element(<View><GuestSlot program={p} view="card" args={[hostString("saved")]} /></View>), mockHost(), root as unknown as HostNode);
	const tree = mockToString(root);
	unmount();
	return tree;
}

test "a saved guest loads from its bytes into a new guest and mounts the tree its source mounts" {
	const source = loaded(opened(), "app.ms");
	const saved = saveGuest(source, "tests/platform/raiser/app.ms");
	assert saved.ok, saved.ok ? "" : saved.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n");
	const copy = opened();
	const got = loadSavedGuest(copy, saved.value);
	assert got.ok, got.ok ? "" : got.error.map((d) => d.message).join("\n");
	assert errors.length === 0, errors.join("\n");
	assert shown(copy) === shown(source), `loaded ${shown(copy)} source ${shown(source)}`;
	assert shown(copy).includes("saved"), shown(copy);
	closeGuest(source);
	closeGuest(copy);
}

test "opening a guest and loading a saved program leave the process's project configuration to a compile under way" {
	const source = loaded(opened(), "app.ms");
	const saved = saveGuest(source, "tests/platform/raiser/app.ms");
	assert saved.ok, saved.ok ? "" : saved.error.map((d) => d.message).join("\n");
	const underWay = installedProjectConfig();
	const copy = opened();
	assert installedProjectConfig() === underWay, "openGuest replaced it";
	const got = loadSavedGuest(copy, saved.value);
	assert got.ok, messages(got);
	assert installedProjectConfig() === underWay, "loadSavedGuest replaced it";
	closeGuest(source);
	closeGuest(copy);
}

test "a build.ms the compiler refuses is told by the first compile, and the guest still opens and runs saved programs" {
	const dir = "out/raiserBadBuild";
	mkdir("out");
	mkdir(dir);
	written(`${dir}/build.ms`, `const config = { defines: { macos: true } };\nexport default config;\n`);
	written(`${dir}/app.ms`, `export function start(): void {}\n`);
	const made = openGuest({ projectRoot: dir });
	assert made.ok, made.ok ? "" : made.error;
	if (!made.ok) { return; }
	const got = loadGuest(made.value, `${dir}/app.ms`);
	assert !got.ok && messages(got).includes("define 'macos' is a name msc sets"), messages(got);
	const saved = saveGuest(made.value, `${dir}/app.ms`);
	assert !saved.ok && saved.error[0].message.includes("define 'macos' is a name msc sets"), saved.ok ? "saved" : saved.error[0].message;
	closeGuest(made.value);
}

test "a saved guest calling a host routine registered without a signature does not load, and names the routine" {
	implementRoutine("test.unsigned", (call, a) => boxInt(1));
	const compiler = opened();
	declareRoutine(compiler.interp, "test.unsigned");
	const saved = saveGuest(compiler, "tests/platform/raiser/unsigned.ms");
	assert saved.ok, saved.ok ? "" : saved.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n");
	const got = loadSavedGuest(opened(), saved.value);
	assert !got.ok, "an unsigned host routine loads";
	assert !got.ok && got.error[0].message.includes("test.unsigned"), got.ok ? "" : got.error[0].message;
}

function hostApp(): GuestOptions {
	return {
		projectRoot: ".",
		routines: [{ name: "test.hostAnswer", signature: "() => int32", routine: (call: HostCall, a: RaiserValue[]): RaiserValue => boxInt(41) }],
	};
}

function answerOf(p: GuestProgram): int32 {
	const got = callGuest(p, "answer", []);
	if (!got.ok) { throw new Error(got.error); }
	return unboxInt(got.value.root) as int32;
}

test "a host app's own routines reach every interpreter of its guest: opened, saved and loaded, and compiled" {
	const made = openGuest(hostApp());
	assert made.ok, made.ok ? "" : made.error;
	const p = made.value;
	const loadedHere = loadGuest(p, "tests/platform/raiser/hostRoutine.ms");
	assert loadedHere.ok, loadedHere.ok ? "" : loadedHere.error.map((d) => d.message).join("\n");
	assert answerOf(p) === 42, `the opened guest called the host routine: ${answerOf(p)}`;
	const saved = saveGuest(p, "tests/platform/raiser/hostRoutine.ms");
	assert saved.ok, saved.ok ? "" : saved.error.map((d) => d.message).join("\n");
	const copy = openGuest(hostApp());
	assert copy.ok, copy.ok ? "" : copy.error;
	const got = loadSavedGuest(copy.value, saved.value);
	assert got.ok, got.ok ? "" : got.error.map((d) => d.message).join("\n");
	assert answerOf(copy.value) === 42, "the saved program's new interpreter has the host routine";
	const compiled = compileGuest(hostApp(), "tests/platform/raiser/hostRoutine.ms");
	assert compiled.ok, compiled.ok ? "" : compiled.error.map((d) => d.message).join("\n");
	closeGuest(p);
	closeGuest(copy.value);
}

test "a host routine named as one Neon gives every guest is refused by name" {
	const made = openGuest({ projectRoot: ".", routines: [{ name: "ui.setStyle", signature: "", routine: (call: HostCall, a: RaiserValue[]): RaiserValue => boxInt(0) }] });
	assert !made.ok && made.error === "openGuest: the host routine ui.setStyle is one Neon gives every guest", made.ok ? "opened" : made.error;
}

test "a guest saved for another OS does not load on this one, and the refusal names the OS it was saved for" {
	const saved = saveGuest(loaded(opened(), "app.ms"), "tests/platform/raiser/app.ms", "ios");
	assert saved.ok, saved.ok ? "" : saved.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n");
	const got = loadSavedGuest(opened(), saved.value);
	assert !got.ok && got.error[0].message.includes("saved for ios"), got.ok ? "loaded" : got.error[0].message;
}
