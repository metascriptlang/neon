import { remove, writeFileBytes } from "std/fs";
import { IoError } from "std/io/errors";
import { Buffer } from "std/core/buffer";
import { tmpDir } from "std/os";
import { OfflineAudioContext } from "../../../ion/src/webAudio";
import {
	GuestProgram, openGuest, loadGuest, closeGuest, callGuest, hostString, hostValue, boxFloat, holdGuestClock, advanceGuestClock, releaseGuestClock,
	guestClockOf, guestSoundsOf,
} from "../../src/platform/raiser/native";
import { GuestVoice } from "../../src/platform/raiser/guestSounds";
import { RaiserHostValue, System, machineSystem } from "msc/embed/index";
import { Mixer, mixThrough } from "../../src/api/soundMixer";
import { sleepAsync } from "std/core/promise";
import { wav, wavBytes } from "../api/wavFile";
import { CaptureServices, SoundSetup, SoundState, idleRecording, installCaptureServices, unloadedSound } from "../../src/api/captureServices";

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
	return ["heardOf", "refused", "clipStates", "loadingNow"].includes(name) ? got.value.text() : "";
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

test "a guest plays a sound whose bytes are in its address, which names no file of its project" {
	const context = stage();
	const p = program();
	start(p);
	const said = await opened(p, `data:audio/wav;base64,${wavBytes(9600, (frame: int32): int32 => 16384).toBase64()}`);
	assert said === "loaded", said;
	call(p, "play", [hostValue(boxFloat(0.5))]);
	const heard = (await context.startRendering()).getChannelData(0);
	assert near(heard[2500], 0.125), `${heard[2500]}`;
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
}

function hold(p: GuestProgram): number {
	const held = holdGuestClock(p, 0);
	if (!held.ok) { throw new Error(held.error); }
	return guestClockOf(p).nowMs;
}

function advance(p: GuestProgram, toMs: number): void {
	const moved = advanceGuestClock(p, toMs);
	if (!moved.ok) { throw new Error(moved.error); }
}

// A voice with its times counted from `from`: "sounding 0-200 x0.5".
function voiceText(v: GuestVoice, from: number): string {
	const end = v.endMs;
	return `${v.id} ${v.state}${v.endedBy === null ? "" : ` by ${v.endedBy}`} ${Math.round(v.startMs - from)}-${end === null ? "" : Math.round(end - from)} x${v.volume}`;
}

function voices(p: GuestProgram, from: number): string { return guestSoundsOf(p).map((v: GuestVoice): string => voiceText(v, from)).join(", "); }

test "a held clock silences what a guest plays, an advance moves it unheard, and a release goes on from there" {
	const context = stage();
	const p = program();
	start(p);
	assert await opened(p, FILE) === "loaded";
	call(p, "play", [hostValue(boxFloat(1.0))]);
	const said: string[] = [];
	at(context, 2560, (): void => {
		const from = hold(p);
		call(p, "openShot", [hostString(FILE)]);
		said.push(call(p, "loadingNow"));
	});
	at(context, 5120, (): void => {
		const from = guestClockOf(p).nowMs;
		advance(p, from + 500);
		releaseGuestClock(p);
	});
	const heard = (await context.startRendering()).getChannelData(0);
	assert near(heard[2500], 0.25) && heard[2560 + 200] === 0 && heard[5000] === 0 && near(heard[5120 + 640], 0.25), `${heard[2500]} ${heard[2760]} ${heard[5000]} ${heard[5760]}`;
	assert said.join(",") === "1", `a sound that loads is counted: ${said.join(",")}`;
}

test "a one-shot started under a hold ends at its length on the held clock, and the list says when and why" {
	const _context = stage();
	const p = program();
	start(p);
	call(p, "openShot", [hostString(FILE)]);
	for (let turn = 0; turn < 400 && call(p, "loadingNow") !== "0"; turn++) { await sleepAsync(5); }
	const from = hold(p);
	call(p, "shoot", [hostValue(boxFloat(0.5))]);
	assert voices(p, from) === "1 sounding 0-200 x0.25", voices(p, from);
	advance(p, from + 199);
	assert voices(p, from) === "1 sounding 0-200 x0.25", voices(p, from);
	advance(p, from + 200);
	assert voices(p, from) === "1 ended by end 0-200 x0.25", voices(p, from);
	advance(p, from + 300);
	for (const volume of [1.0, 1.0, 1.0]) { call(p, "shoot", [hostValue(boxFloat(volume))]); }
	advance(p, from + 350);
	call(p, "pauseShot");
	advance(p, from + 900);
	assert voices(p, from) === "1 ended by end 0-200 x0.25, 2 ended by cut 300-300 x0.5, 3 paused 300- x0.5, 4 paused 300- x0.5", voices(p, from);
	releaseGuestClock(p);
	assert guestSoundsOf(p)[2].state === "paused", "a release does not start what the app paused";
	call(p, "resumeShot");
	assert guestSoundsOf(p).every((v: GuestVoice): boolean => !v.loop && v.error === null), "no loop and no error among them";
	const left = (guestSoundsOf(p)[2].endMs as number) - guestClockOf(p).nowMs;
	assert guestSoundsOf(p)[2].state === "sounding" && Math.round(left) === 150, `${left}`;
}

test "a full list lets ended sounds go and keeps a loop that began first" {
	const _context = stage();
	const p = program();
	start(p);
	assert await opened(p, FILE) === "loaded";
	const from = hold(p);
	call(p, "play", [hostValue(boxFloat(1.0))]);
	call(p, "openShot", [hostString(FILE)]);
	for (let turn = 0; turn < 400 && call(p, "loadingNow") !== "0"; turn++) { await sleepAsync(5); }
	for (let i = 1; i <= 70; i++) {
		call(p, "shoot", [hostValue(boxFloat(1.0))]);
		advance(p, from + i * 200);
	}
	const listed = guestSoundsOf(p);
	assert listed.length === 64 && listed[0].id === 1 && listed[0].loop && listed[0].state === "sounding" && listed[0].endMs === null, `${listed.length} ${voiceText(listed[0], from)}`;
	assert listed[1].id === 9 && listed[63].id === 71, `${listed[1].id} ${listed[63].id}`;
	releaseGuestClock(p);
	const _gone = remove(FILE);
}

class HostPlayer {
	asked: SoundSetup[] = [];
	commands: string[] = [];
	sought: number = -1;
	playing: boolean = false;
	position: number = 300;
	update: (state: SoundState) => void = (state: SoundState): void => {};

	state(playing: boolean, positionMillis: number): SoundState {
		return { ...unloadedSound(""), isLoaded: true, isPlaying: playing, positionMillis, durationMillis: 800, volume: 0.5 };
	}

	services(): CaptureServices {
		return {
			soundLoad: async (id: int32, setup: SoundSetup, update: (state: SoundState) => void): Promise<SoundState> => {
				this.asked.push(setup);
				this.update = update;
				this.playing = setup.shouldPlay;
				return setup.uri.includes("absent") ? unloadedSound(`no file at ${setup.uri}`) : this.state(setup.shouldPlay, 0);
			},
			soundCommand: (id: int32, command: string, value: number): SoundState => {
				this.commands.push(command);
				if (command === "seek") { this.sought = value; }
				if (command === "play" || command === "pause") { this.playing = command === "play"; }
				return this.state(this.playing, this.position);
			},
			audioMode: async (allowsRecording: boolean, playsInSilentMode: boolean): Promise<string> => "",
			pickMedia: async (request) => ({ canceled: true, assets: [], error: "" }),
			recordingPrepare: async (id, setup, update) => idleRecording("asked the host to record"),
			recordingCommand: async (id, command, value) => idleRecording("asked the host to record"),
		};
	}
}

async function statesUntil(p: GuestProgram, wanted: string): Promise<string> {
	for (let turn = 0; turn < 400 && !call(p, "clipStates").includes(wanted); turn++) { await sleepAsync(5); }
	return call(p, "clipStates");
}

test "a guest's Audio.Sound plays through the host's player, hears its states, and ends with its run" {
	const player = new HostPlayer();
	installCaptureServices(player.services());
	const p = program();
	start(p);
	call(p, "loadClip", [hostString("tests/platform/fixtures/chime.wav")]);
	const loaded = await statesUntil(p, "playing");
	const setup = player.asked[0];
	assert setup.uri.endsWith("/tests/platform/fixtures/chime.wav") && setup.shouldPlay && setup.volume === 0.5 && setup.progressUpdateIntervalMillis === 100, setup.uri;
	player.update(player.state(true, 100));
	assert (await statesUntil(p, "playing 100")).includes("playing 100"), loaded;
	call(p, "pauseClip");
	assert (await statesUntil(p, "still 300")).endsWith("still 300"), call(p, "clipStates");
	player.update({ ...player.state(false, 800), didJustFinish: true });
	start(p);
	assert player.commands[player.commands.length - 1] === "unload", player.commands.join(",");

	call(p, "loadClip", [hostString("tests/platform/fixtures/chime.wav")]);
	await statesUntil(p, "playing");
	player.update({ ...player.state(false, 800), didJustFinish: true });
	assert (await statesUntil(p, "finished 800")).endsWith("finished 800"), call(p, "clipStates");
	installCaptureServices(null);
}

test "a guest's Audio.Sound follows the held clock: its updates and its end come between the timers around them" {
	const player = new HostPlayer();
	player.position = 0;
	installCaptureServices(player.services());
	const p = program();
	start(p);
	const from = hold(p);
	call(p, "loadClip", [hostString("tests/platform/fixtures/chime.wav")]);
	for (let turn = 0; turn < 400 && call(p, "loadingNow") !== "0"; turn++) { await sleepAsync(5); }
	assert !player.asked[0].shouldPlay, "the player loads and does not start";
	assert voices(p, from) === "1 sounding 0-800 x0.5", voices(p, from);
	call(p, "markAt", [hostValue(boxFloat(400))]);
	call(p, "markAt", [hostValue(boxFloat(900))]);
	advance(p, from + 799);
	assert voices(p, from) === "1 sounding 0-800 x0.5" && !player.commands.includes("play"), `${voices(p, from)} ${player.commands.join(",")}`;
	advance(p, from + 1000);
	const states = call(p, "clipStates").split(" | ");
	const order = [states.indexOf("playing 300"), states.indexOf("timer 400"), states.indexOf("playing 700"), states.indexOf("finished 800"), states.indexOf("timer 900")];
	assert order.every((at: number, i: number): boolean => at >= 0 && (i === 0 || at > order[i - 1])), `${order.join(",")} in ${states.join(" | ")}`;
	assert voices(p, from) === "1 ended by end 0-800 x0.5", voices(p, from);
	releaseGuestClock(p);
	assert !player.commands.includes("play"), player.commands.join(",");
	installCaptureServices(null);
}

test "a guest's Audio.Sound held while it plays goes on from where the clock left it, and one the app paused does not" {
	const player = new HostPlayer();
	installCaptureServices(player.services());
	const p = program();
	start(p);
	call(p, "loadClip", [hostString("tests/platform/fixtures/chime.wav")]);
	await statesUntil(p, "playing");
	const from = hold(p);
	assert player.commands[player.commands.length - 1] === "pause", player.commands.join(",");
	advance(p, from + 200);
	releaseGuestClock(p);
	assert player.commands.slice(-2).join(",") === "seek,play" && player.sought === 500, `${player.commands.join(",")} at ${player.sought}`;

	call(p, "pauseClip");
	await statesUntil(p, "still 300");
	const again = hold(p);
	advance(p, again + 200);
	assert guestSoundsOf(p)[0].state === "paused", guestSoundsOf(p)[0].state;
	releaseGuestClock(p);
	assert player.commands[player.commands.length - 1] === "seek" && player.sought === 300, `what the app paused stays so: ${player.commands.join(",")} at ${player.sought}`;
	installCaptureServices(null);
}

test "a guest's Audio.Sound that does not load says why, and its microphone is refused before the host is asked" {
	const player = new HostPlayer();
	installCaptureServices(player.services());
	const p = program();
	start(p);
	call(p, "loadClip", [hostString("absent.wav")]);
	const said = await statesUntil(p, "no file at");
	const failed = guestSoundsOf(p)[0];
	assert failed.endedBy === "error" && (failed.error as string).includes("absent.wav") && failed.path === "absent.wav", `${failed.endedBy} ${failed.error}`;
	assert said.includes("no file at") && said.includes("absent.wav"), said;
	call(p, "record");
	const refused = await statesUntil(p, "microphone");
	assert refused.includes("an app running as a guest has no microphone"), refused;
	installCaptureServices(null);
}

test "a guest whose files only its System holds sends their bytes, and a kind no player opens is refused by name" {
	const player = new HostPlayer();
	installCaptureServices(player.services());
	const machine = machineSystem();
	const system: System = { ...machine, readFileBytes: (path: string): Result<Buffer, IoError> =>
		path.includes("held/") ? Result.ok(wavBytes(1, (frame: int32): int32 => 0)) : machine.readFileBytes(path) };
	const made = openGuest({ projectRoot: ".", system });
	if (!made.ok) { throw new Error(made.error); }
	const p = made.value;
	start(p);
	call(p, "loadClip", [hostString("held/Chime.WAV")]);
	const loaded = await statesUntil(p, "playing");
	assert guestSoundsOf(p)[0].path === "held/Chime.WAV", guestSoundsOf(p)[0].path;
	assert player.asked.length === 1 && player.asked[0].uri === wav(1, (frame: int32): int32 => 0), loaded;
	call(p, "loadClip", [hostString("held/chime.ogg")]);
	const refused = await statesUntil(p, "ogg");
	assert refused.includes("held/chime.ogg") && refused.includes("mp3") && player.asked.length === 1, refused;
	closeGuest(p);
	installCaptureServices(null);
}
