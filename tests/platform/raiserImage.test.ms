import { render, HostNode } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { GuestProgram, GuestSlot, openGuest, loadGuest, closeGuest, callGuest, hostString, unboxInt } from "../../src/platform/raiser/native";
import { RaiserHostValue } from "msc/embed/index";
import { imagesLoading } from "../../src/render/imageLoads";
import { System, machineSystem } from "msc/embed/index";
import { IoError } from "std/io/errors";
import { readFileBytes } from "../../../void/src/assets/imageFile";
import { loadImage, releaseImage } from "../../../void/src/assets/imageLoad";
import { LoadState } from "../../../void/src/loader/load";
import { createVoidHost, VoidHost } from "../../src/platform/void/host";
import { Cursor } from "../../src/render/style";
import { sleepAsync } from "std/core/promise";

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

async function laidOutUntil(vh: VoidHost, done: () => boolean): Promise<void> {
	for (let turn = 0; turn < 400 && !done(); turn += 1) {
		await sleepAsync(5);
		vh.layout(200.0, 200.0, 1.0);
	}
}

test "a guest Image that cannot be read is reported as the program's error, not thrown from the host's frame" {
	const p = program();
	const vh = createVoidHost();
	const unmount = render(element(<GuestSlot program={p} view="missingImage" />), vh.host, vh.root as HostNode);
	const before = errors.length;
	await laidOutUntil(vh, (): boolean => errors.length > before);
	const reported = errors.slice(before);
	assert reported.length === 1 && reported[0].includes("fixtures/missing.png\" did not load"), reported.join(" | ");
	unmount();
}

test "a guest Image with its own onError hears the failure, and the program reports nothing" {
	const p = program();
	const vh = createVoidHost();
	const unmount = render(element(<GuestSlot program={p} view="heardImage" />), vh.host, vh.root as HostNode);
	const heard = imageErrors(p);
	const before = errors.length;
	await laidOutUntil(vh, (): boolean => imageErrors(p) > heard);
	assert imageErrors(p) === heard + 1, "the guest's onError ran";
	assert errors.length === before, errors.slice(before).join(" | ");
	unmount();
}

test "a guest's image cursor names a file of its project" {
	const p = program();
	const vh = createVoidHost();
	const shown: string[] = [];
	vh.onCursor((cursor: Cursor): void => { shown.push(cursor); });
	const unmount = render(element(<GuestSlot program={p} view="pointedView" />), vh.host, vh.root as HostNode);
	vh.layout(200.0, 200.0, 1.0);
	vh.pointerMove(5.0, 5.0, 0, false);
	assert shown.join(" | ") === `url(${p.root}/tests/platform/fixtures/missing.png) 2 3, pointer`, shown.join(" | ");
	unmount();
}

const SMALL = "../void/tests/fixtures/png/alpha2x2.png";
const TILE = "examples/windowsNative/tile.png";
const UNWRITTEN = "tests/platform/fixtures/missing.png";

async function widthOf(url: string): Promise<int32> {
	const image = loadImage(url);
	defer image.releaseImage();
	await image.loaded;
	return image.width;
}

function urlOf(p: GuestProgram): string {
	const asset = p.assetUrls.get(UNWRITTEN);
	if (asset === null) { throw new Error("the guest asked for no URL of its image"); }
	return asset.url;
}

test "a guest Image shows a file only its embedder's System holds, under one URL until its bytes change" {
	let held = readFileBytes(SMALL);
	const machine = machineSystem();
	const system: System = { ...machine, readFileBytes: (path: string): Result<Buffer, IoError> =>
		path.endsWith(UNWRITTEN) ? Result.ok(held) : machine.readFileBytes(path) };
	const opened = openGuest({ projectRoot: ".", system });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	const said: string[] = [];
	p.onError = (message: string): void => { said.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/app.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	const before = imagesLoading();
	const vh = createVoidHost();
	const first = render(element(<GuestSlot program={p} view="missingImage" />), vh.host, vh.root as HostNode);
	const url = urlOf(p);
	const twin = render(element(<GuestSlot program={p} view="missingImage" />), vh.host, vh.root as HostNode);
	assert urlOf(p) === url, `the same bytes got ${urlOf(p)} after ${url}`;
	const small = await widthOf(url);
	await laidOutUntil(vh, (): boolean => imagesLoading() === before);
	first();
	twin();
	held = readFileBytes(TILE);
	const again = render(element(<GuestSlot program={p} view="missingImage" />), vh.host, vh.root as HostNode);
	const changed = urlOf(p);
	const large = await widthOf(changed);
	await laidOutUntil(vh, (): boolean => imagesLoading() === before);
	again();
	assert said.length === 0 && imagesLoading() === before, said.join(" | ");
	assert small === 2 && large === 8 && changed !== url, `widths ${small}, ${large}; ${url}, ${changed}`;
	closeGuest(p);
	assert p.assetUrls.size === 0, "closing the guest forgets its URLs";
}

test "a guest's asset is read again only when its file changed, or was saved too lately to tell" {
	const small = readFileBytes(SMALL);
	const tile = readFileBytes(TILE);
	let held = small;
	let stamp = "first";
	let changed: number = 0;
	let reads = 0;
	const machine = machineSystem();
	const system: System = {
		...machine,
		readFileBytes: (path: string): Result<Buffer, IoError> => {
			if (!path.endsWith(UNWRITTEN)) { return machine.readFileBytes(path); }
			reads += 1;
			return Result.ok(held);
		},
		changeStamp: (path: string): string => path.endsWith(UNWRITTEN) ? stamp : machine.changeStamp(path),
		changedTime: (path: string): number => path.endsWith(UNWRITTEN) ? changed : machine.changedTime(path),
	};
	const opened = openGuest({ projectRoot: ".", system });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	const loaded = loadGuest(p, "tests/platform/raiser/app.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	const vh = createVoidHost();
	const unmounts: (() => void)[] = [];
	const shown = (): string => {
		unmounts.push(render(element(<GuestSlot program={p} view="missingImage" />), vh.host, vh.root as HostNode));
		return urlOf(p);
	};
	const first = shown();
	assert shown() === first && shown() === first && reads === 1, `three mounts of one file read it ${reads} times`;
	stamp = "touched";
	assert shown() === first && shown() === first && reads === 2, `a file with a new stamp and the same bytes: ${reads} reads`;
	stamp = "second";
	held = tile;
	const second = shown();
	assert second !== first && reads === 3, `a file saved again: ${reads} reads`;
	changed = Date.now() / 1000;
	stamp = "third";
	const third = shown();
	assert third === second && reads === 4, `a file saved just now with the same bytes: ${reads} reads`;
	held = small;
	assert shown() !== third && reads === 5, `a second save under the same stamp: ${reads} reads`;
	for (const unmount of unmounts) { unmount(); }
	closeGuest(p);
}

function told(p: GuestProgram, name: string, args: RaiserHostValue[]): string {
	const got = callGuest(p, name, args);
	if (!got.ok) { throw new Error(`${name}: ${got.error}`); }
	return got.value.text();
}

test "a guest preloads images into the entries the host's own Images take, and hears when they are in and which failed" {
	const p = program();
	const small = `${p.root}/${SMALL}`;
	const _started = callGuest(p, "preload", [hostString(`${SMALL},${UNWRITTEN}`)]);
	assert told(p, "preloadState", []).startsWith("loading"), told(p, "preloadState", []);
	for (let turn = 0; turn < 400 && told(p, "preloadState", []).startsWith("loading"); turn += 1) { await sleepAsync(5); }
	const state = told(p, "preloadState", []);
	assert state.startsWith("ready ") && state.includes(UNWRITTEN) && !state.includes(SMALL), state;
	const entry = loadImage(small);
	const found = entry.loadState();
	entry.releaseImage();
	assert found === LoadState.Ready, "the host takes the image the guest preloaded without a second load";
	assert p.assetHolds.size === 1, `${p.assetHolds.size} holders`;
	const _released = callGuest(p, "releasePreload", []);
	assert p.assetHolds.size === 0, "a released holder leaves the program";
}
