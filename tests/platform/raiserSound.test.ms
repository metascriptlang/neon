import { remove, writeFileBytes } from "std/fs";
import { IoError } from "std/io/errors";
import { Buffer } from "std/core/buffer";
import { tmpDir } from "std/os";
import { OfflineAudioContext } from "../../../ion/src/webAudio";
import { GuestProgram, openGuest, loadGuest, closeGuest, callGuest, hostString, hostValue, boxFloat } from "../../src/platform/raiser/native";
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
	return name === "heardOf" || name === "refused" || name === "clipStates" ? got.value.text() : "";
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

class HostPlayer {
	asked: SoundSetup[] = [];
	commands: string[] = [];
	update: (state: SoundState) => void = (state: SoundState): void => {};

	state(playing: boolean, positionMillis: number): SoundState {
		return { ...unloadedSound(""), isLoaded: true, isPlaying: playing, positionMillis, durationMillis: 800, volume: 0.5 };
	}

	services(): CaptureServices {
		return {
			soundLoad: async (id: int32, setup: SoundSetup, update: (state: SoundState) => void): Promise<SoundState> => {
				this.asked.push(setup);
				this.update = update;
				return setup.uri.includes("absent") ? unloadedSound(`no file at ${setup.uri}`) : this.state(setup.shouldPlay, 0);
			},
			soundCommand: (id: int32, command: string, value: number): SoundState => {
				this.commands.push(command);
				return this.state(command !== "pause", 300);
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

test "a guest's Audio.Sound that does not load says why, and its microphone is refused before the host is asked" {
	const player = new HostPlayer();
	installCaptureServices(player.services());
	const p = program();
	start(p);
	call(p, "loadClip", [hostString("absent.wav")]);
	const said = await statesUntil(p, "no file at");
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
	assert player.asked.length === 1 && player.asked[0].uri === wav(1, (frame: int32): int32 => 0), loaded;
	call(p, "loadClip", [hostString("held/chime.ogg")]);
	const refused = await statesUntil(p, "ogg");
	assert refused.includes("held/chime.ogg") && refused.includes("mp3") && player.asked.length === 1, refused;
	closeGuest(p);
	installCaptureServices(null);
}
