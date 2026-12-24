import { remove, writeFileBytes } from "std/fs";
import { tmpDir } from "std/os";
import { OfflineAudioContext } from "../../../ion/src/webAudio";
import { GuestProgram, openGuest, loadGuest, closeGuest, callGuest, hostString, hostValue, boxFloat } from "../../src/platform/raiser/native";
import { RaiserHostValue } from "msc/embed/index";
import { Mixer, mixThrough } from "../../src/api/soundMixer";
import { sleepAsync } from "std/core/promise";
import { wavBytes } from "../api/wavFile";

const FIXTURE = "tests/platform/raiser/sound.ms";
const RATE: number = 48000;
const errors: string[] = [];
let shared: GuestProgram | null = null;

function program(): GuestProgram {
	if (shared !== null) { return shared; }
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	start(p);
	shared = p;
	return p;
}

function start(p: GuestProgram): void {
	const loaded = loadGuest(p, FIXTURE);
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
}

function call(p: GuestProgram, name: string, args: RaiserHostValue[] = []): string {
	const got = callGuest(p, name, args);
	if (!got.ok) { throw new Error(got.error); }
	return name === "heardOf" || name === "refused" ? got.value.text() : "";
}

const FILE = `${tmpDir()}/neonGuestSound${performance.now()}.wav`;
const written = writeFileBytes(FILE, wavBytes(9600, (frame: int32): int32 => 16384));
if (!written.ok) { throw new Error(`cannot write ${FILE}`); }

function stage(): OfflineAudioContext {
	const context = new OfflineAudioContext(1, 9600, RATE);
	mixThrough(new Mixer(context));
	return context;
}

async function opened(p: GuestProgram, path: string): Promise<string> {
	call(p, "open", [hostString(path)]);
	for (let turn = 0; turn < 400 && call(p, "heardOf") === ""; turn++) { await sleepAsync(5); }
	return call(p, "heardOf");
}

async function at(context: OfflineAudioContext, frame: int32, run: () => void): Promise<void> {
	await context.suspend(frame / RATE);
	run();
	await context.resume();
}

function near(a: number, b: number): boolean { return Math.abs(a - b) < 0.0005; }

test "a guest plays its project's sound through its own bus" {
	const context = stage();
	const p = program();
	start(p);
	const said = await opened(p, FILE);
	assert said === "loaded", said;
	call(p, "play", [hostValue(boxFloat(0.5))]);
	at(context, 2560, (): void => { call(p, "fade", [hostValue(boxFloat(1.0))]); });
	const heard = (await context.startRendering()).getChannelData(0);
	assert near(heard[2500], 0.125) && near(heard[4000], 0.25), `${heard[2500]} ${heard[4000]}`;
}

test "a guest that starts over, and one that closes, ends its loops" {
	const context = stage();
	const p = program();
	start(p);
	assert await opened(p, FILE) === "loaded";
	call(p, "play", [hostValue(boxFloat(1.0))]);
	at(context, 2560, (): void => { start(p); });
	const over = (await context.startRendering()).getChannelData(0);
	assert near(over[2500], 0.25) && over[2560 + 128] === 0, `${over[2500]} ${over[2688]}`;

	const after = stage();
	start(p);
	assert await opened(p, FILE) === "loaded";
	call(p, "play", [hostValue(boxFloat(1.0))]);
	at(after, 2560, (): void => { closeGuest(p); });
	shared = null;
	const closed = (await after.startRendering()).getChannelData(0);
	assert near(closed[2500], 0.25) && closed[2560 + 128] === 0, `${closed[2500]} ${closed[2688]}`;
}

test "a sound a guest cannot play is refused by its name, and what makes no sense by why" {
	const _context = stage();
	const p = program();
	const before = errors.length;
	const said = await opened(p, "no/such/hit.mp3");
	assert said.includes("no/such/hit.mp3"), said;
	const reported = errors.slice(before);
	assert reported.length === 1 && reported[0].includes("no/such/hit.mp3"), reported.join(" | ");
	call(p, "stream", [hostString("no/such/battle.mp3")]);
	for (let turn = 0; turn < 400 && errors.length < before + 2; turn++) { await sleepAsync(5); }
	assert errors.length === before + 2 && errors[before + 1].includes("no/such/battle.mp3"), errors.slice(before).join(" | ");
	const refused = call(p, "refused");
	assert refused.includes("volume") && refused.includes("-1"), refused;
	const _gone = remove(FILE);
}
