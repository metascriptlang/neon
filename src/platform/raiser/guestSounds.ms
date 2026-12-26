import { AudioBus, SAME_TIME_MS, SoundEnd, SoundPlay, StaticSound, StreamingSound } from "../../api/sound";
import { AssetUrl } from "../../render/assetScope";
import { CaptureServices, SoundState, captureServices, takeSoundId } from "../../api/captureServices";
import { numbersOfState, setupOfNumbers } from "./soundWire";

when (macos || windows || linux) {
	import { ionCaptureServices as platform } from "../ion/audio";
} else {
	const platform: CaptureServices | null = null;
}

export function hostCapture(api: string): CaptureServices {
	return captureServices(platform, api);
}

// One play of a sound, on the count of the program's clock.
export interface GuestVoice {
	id: int32;
	path: string;
	startMs: number;
	// Where it is expected to end while it plays, and where it did once it has; null for a loop and for a paused sound
	// that still may go on, and while the file's length is not known.
	endMs: number | null;
	// The sound's times the play's; a bus is not counted.
	volume: number;
	rate: number;
	loop: boolean;
	// "waiting" while its file loads.
	state: "waiting" | "sounding" | "paused" | "ended";
	// "cut": a later play of a sound with `maxInstances` let it go.
	endedBy: SoundEnd | null;
	error: string | null;
}

// How many plays a program's list keeps, as Exact's state shows (host/web-js/sounds.js SHOWN); more while more go on.
const LISTED: int32 = 64;

// A data: uri is the file itself, so its header stands for it in what is shown.
function shownPath(path: string): string {
	return path.startsWith("data:") ? `${path.slice(0, path.indexOf(",") + 1)}…` : path;
}

class Voice {
	readonly id: int32;
	readonly held: HeldSound;
	readonly play: SoundPlay | null;
	readonly startMs: number;
	endMs: number = 0;
	volume: number = 0;
	rate: number = 1;
	loop: boolean = false;
	endedBy: SoundEnd | null = null;

	constructor(id: int32, held: HeldSound, play: SoundPlay | null, startMs: number) {
		this.id = id;
		this.held = held;
		this.play = play;
		this.startMs = startMs;
	}
}

class HeldSound {
	readonly path: string;
	sound: StaticSound | null = null;
	stream: StreamingSound | null = null;
	audio: int32 = 0;
	// Whether the program waits for the file: from the start, but for a stream, which opens when it first plays.
	asked: boolean = false;
	updates: number[] = [];
	// The state a held clock keeps for expo-av's Sound, whose player is paused meanwhile; null while it plays by itself.
	state: SoundState | null = null;
	updateEvery: number = 1;
	untilUpdate: number = 0;
	// The play of expo-av's Sound that has not ended.
	voice: Voice | null = null;
	disposed: boolean = false;
	settled: boolean = false;
	error: string = "";
	failed: (why: string) => void = (why: string): void => {};

	constructor(path: string) { this.path = path; }

	get loading(): boolean { return this.asked && !this.settled; }

	end(error: string): void {
		this.settled = true;
		if (error === "" || this.error !== "") { return; }
		this.error = error;
		this.failed(error);
	}

	dispose(): void {
		this.disposed = true;
		this.sound?.dispose();
		this.stream?.dispose();
		if (this.audio !== 0 && this.settled && this.error === "") { unload(this.audio); }
	}
}

interface Heard {
	volume: number;
	rate: number;
	loop: boolean;
	paused: boolean;
	leftMs: number | null;
}

function player(audio: int32, command: string, value: number = 0): SoundState {
	return hostCapture("Sound").soundCommand(audio, command, value);
}

function unload(audio: int32): void { const _unloaded = player(audio, "unload"); }

async function settle(held: HeldSound, sound: StaticSound): Promise<void> {
	let error = "";
	try { await sound.loaded; } catch (e) { error = e.message; }
	held.end(error);
}

async function start(held: HeldSound, stream: StreamingSound): Promise<void> {
	held.asked = true;
	stream.play();
	held.end(await stream.started());
}

// One count for every run: a component of the run before still lets its sounds go once the next has begun.
let last: int32 = 0;

// What one run of a guest's program plays: a program that starts over gets sounds of its own, and those before it end.
export class GuestSounds {
	private buses: Map<int32, AudioBus> = new Map<int32, AudioBus>();
	private sounds: Map<int32, HeldSound> = new Map<int32, HeldSound>();
	private voices: Voice[] = [];
	private lastVoice: int32 = 0;
	private held: boolean = false;
	private now: () => number;

	constructor(now: () => number) { this.now = now; }

	private busOf(key: int32): AudioBus | null {
		if (key === 0) { return null; }
		const bus = this.buses.get(key);
		if (bus === null) { throw new Error(`the program has no audio bus ${key}`); }
		return bus;
	}

	openBus(volume: number, bus: int32): int32 {
		const made = new AudioBus({ volume, bus: this.busOf(bus) });
		if (this.held) { made.hold(); }
		last += 1;
		this.buses.set(last, made);
		return last;
	}

	private open(path: string, urls: AssetUrl, failed: (why: string) => void, make: (held: HeldSound, url: string) => void): int32 {
		const held = new HeldSound(shownPath(path));
		held.failed = failed;
		last += 1;
		this.sounds.set(last, held);
		let url = "";
		try { url = urls(path); } catch (e) { held.end(`${held.path}: ${e.message}`); }
		if (!held.settled) { make(held, url); }
		return last;
	}

	openSound(path: string, urls: AssetUrl, volume: number, bus: int32, loop: boolean, most: int32, failed: (why: string) => void): int32 {
		return this.open(path, urls, failed, (held: HeldSound, url: string): void => {
			const sound = new StaticSound(url, held.path, { volume, bus: this.busOf(bus), loop, maxInstances: most < 0 ? null : most });
			held.sound = sound;
			held.asked = true;
			sound.onPlay = (play: SoundPlay): void => { this.hear(held, play); };
			if (this.held) { sound.hold(); }
			settle(held, sound);
		});
	}

	openStream(path: string, urls: AssetUrl, volume: number, bus: int32, loop: boolean, failed: (why: string) => void): int32 {
		return this.open(path, urls, failed, (held: HeldSound, url: string): void => {
			const stream = new StreamingSound(url, held.path, { volume, bus: this.busOf(bus), loop });
			held.stream = stream;
			stream.onPlay = (play: SoundPlay): void => { this.hear(held, play); };
			if (this.held) { stream.hold(); }
		});
	}

	// The Audio.Sound of expo-av, played by the service the host plays its own with.
	openAudio(path: string, urls: AssetUrl, setup: number[]): int32 {
		return this.open(path, urls, (why: string): void => {}, (held: HeldSound, url: string): void => {
			held.audio = takeSoundId();
			held.asked = true;
			this.loadAudio(held, url, setup);
		});
	}

	// Under a held clock the player loads and does not start; `state` says it plays, and `release` starts it.
	private async loadAudio(held: HeldSound, url: string, sent: number[]): Promise<void> {
		const setup = setupOfNumbers(url, sent);
		held.updateEvery = Math.max(1, setup.progressUpdateIntervalMillis);
		if (setup.shouldPlay) { this.hear(held, null); }
		let error = "";
		try {
			const state = await hostCapture("Sound.loadAsync").soundLoad(held.audio, { ...setup, shouldPlay: setup.shouldPlay && !this.held }, (now: SoundState): void => {
				held.error = now.error;
				if (now.didJustFinish && !now.isLooping) { this.endVoice(held.voice, "end", 0); }
				for (const each of numbersOfState(now)) { held.updates.push(each); }
			});
			if (!state.isLoaded) { error = state.error === "" ? "the sound did not load" : state.error; }
		} catch (e) { error = e.message; }
		if (held.disposed && error === "") { unload(held.audio); }
		held.end(error);
		held.error = held.error.replace(url, held.path);
		if (error !== "") {
			this.endVoice(held.voice, "error", 0);
		} else if (this.held) {
			this.holdAudio(held, setup.shouldPlay);
		} else if (setup.shouldPlay && !held.disposed && !player(held.audio, "status").isPlaying) {
			player(held.audio, "play");
		}
	}

	private hear(held: HeldSound, play: SoundPlay | null): void {
		this.lastVoice += 1;
		const voice = new Voice(this.lastVoice, held, play, this.now());
		if (play === null) { held.voice = voice; } else { play.onEnded = (by: SoundEnd, inMs: number): void => { this.endVoice(voice, by, inMs); }; }
		this.voices.push(voice);
		const over = this.voices.length > LISTED ? this.voices.findIndex((each: Voice): boolean => each.endedBy !== null) : -1;
		if (over >= 0) { this.voices.splice(over, 1); }
	}

	private endVoice(voice: Voice | null, by: SoundEnd, inMs: number): void {
		if (voice === null || voice.endedBy !== null) { return; }
		const now = this.heardOf(voice);
		voice.volume = now.volume;
		voice.rate = now.rate;
		voice.loop = now.loop;
		voice.endMs = this.now() + inMs;
		voice.endedBy = by;
		if (voice.held.voice === voice) { voice.held.voice = null; }
	}

	private heardOf(voice: Voice): Heard {
		const held = voice.held;
		const play = voice.play;
		const sound = held.sound;
		const stream = held.stream;
		if (play !== null) {
			const seconds = sound?.duration ?? stream?.duration ?? null;
			const place = sound?.placeOf(play) ?? stream?.placeOf(play) ?? 0;
			const loops = sound?.loops ?? stream?.loops ?? false;
			return {
				volume: play.volume * (sound?.volume ?? stream?.volume ?? 1), rate: play.rate, loop: loops, paused: play.paused,
				leftMs: seconds === null || loops ? null : Math.max(0, seconds - place) / play.rate * 1000,
			};
		}
		const state = held.state ?? (held.settled && held.error === "" && !held.disposed ? player(held.audio, "status") : null);
		if (state === null || !state.isLoaded) { return { volume: 1, rate: 1, loop: false, paused: false, leftMs: null }; }
		return {
			volume: state.isMuted ? 0 : state.volume, rate: state.rate, loop: state.isLooping, paused: !state.isPlaying,
			leftMs: state.isLooping || state.durationMillis <= 0 ? null : Math.max(0, state.durationMillis - state.positionMillis) / state.rate,
		};
	}

	// The last plays, oldest first.
	list(): GuestVoice[] {
		return this.voices.slice().map((voice: Voice): GuestVoice => {
			const heard = this.heardOf(voice);
			const ended = voice.endedBy !== null;
			const waiting = !ended && voice.held.loading;
			const left = heard.leftMs;
			return {
				id: voice.id, path: voice.held.path, startMs: voice.startMs,
				endMs: ended ? voice.endMs : waiting || heard.paused || left === null ? null : this.now() + (left as number),
				volume: ended ? voice.volume : heard.volume,
				rate: ended ? voice.rate : heard.rate,
				loop: ended ? voice.loop : heard.loop,
				state: ended ? "ended" : waiting ? "waiting" : heard.paused ? "paused" : "sounding",
				endedBy: voice.endedBy, error: voice.endedBy === "error" ? voice.held.error : null,
			};
		});
	}

	loadingCount(): int32 {
		let count: int32 = 0;
		for (const held of this.sounds.values()) { if (held.loading) { count += 1; } }
		return count;
	}

	// The program's clock stops: what plays goes silent and keeps its place.
	hold(): void {
		if (this.held) { return; }
		this.held = true;
		for (const bus of this.buses.values()) { bus.hold(); }
		for (const held of this.sounds.values()) {
			held.sound?.hold();
			held.stream?.hold();
			if (held.audio !== 0 && held.settled && held.error === "") { this.holdAudio(held); }
		}
	}

	// The held clock is about to pass `ms`; what ends in it ends at its own time.
	advance(ms: number): void {
		if (ms <= 0) { return; }
		for (const bus of this.buses.values()) { bus.advance(ms); }
		for (const held of this.sounds.values()) {
			held.sound?.advance(ms);
			held.stream?.advance(ms);
			this.advanceAudio(held, ms);
		}
	}

	release(): void {
		if (!this.held) { return; }
		this.held = false;
		for (const bus of this.buses.values()) { bus.release(); }
		for (const held of this.sounds.values()) {
			held.sound?.release();
			held.stream?.release();
			const state = held.state;
			held.state = null;
			if (state === null) { continue; }
			player(held.audio, "seek", state.positionMillis);
			if (state.isPlaying) { player(held.audio, "play"); }
		}
	}

	private holdAudio(held: HeldSound, starts: boolean = false): void {
		const state = player(held.audio, "status");
		if (!state.isLoaded) { return; }
		const still = state.isPlaying ? player(held.audio, "pause") : state;
		held.state = { ...still, isPlaying: state.isPlaying || starts };
		held.untilUpdate = held.updateEvery;
	}

	private advanceAudio(held: HeldSound, ms: number): void {
		const state = held.state;
		if (state === null) { return; }
		let left = ms;
		while (state.isPlaying && left > 0) {
			const end = state.isLooping || state.durationMillis <= 0 ? Infinity : (state.durationMillis - state.positionMillis) / state.rate;
			const step = Math.min(left, Math.min(held.untilUpdate, end));
			left -= step;
			held.untilUpdate -= step;
			state.positionMillis += step * state.rate;
			if (state.isLooping && state.durationMillis > 0) { state.positionMillis = state.positionMillis % state.durationMillis; }
			const finished = end - step <= SAME_TIME_MS;
			if (finished) {
				state.isPlaying = false;
				state.positionMillis = state.durationMillis;
				this.endVoice(held.voice, "end", ms - left);
			}
			if (!finished && held.untilUpdate > SAME_TIME_MS) { continue; }
			held.untilUpdate = held.updateEvery;
			for (const each of numbersOfState({ ...state, didJustFinish: finished })) { held.updates.push(each); }
		}
	}

	private heldCommand(held: HeldSound, state: SoundState, command: string, value: number): SoundState {
		if (command === "play") {
			if (state.durationMillis > 0 && state.positionMillis >= state.durationMillis) { state.positionMillis = 0; }
			if (!state.isPlaying) { held.untilUpdate = held.updateEvery; }
			state.isPlaying = true;
		} else if (command === "pause") {
			state.isPlaying = false;
		} else if (command === "stop") {
			state.isPlaying = false;
			state.positionMillis = 0;
		} else if (command === "seek") {
			state.positionMillis = state.durationMillis > 0 ? Math.min(value, state.durationMillis) : value;
		} else if (command !== "status") {
			const told = player(held.audio, command, value);
			state.volume = told.volume;
			state.isMuted = told.isMuted;
			state.isLooping = told.isLooping;
			state.rate = told.rate;
			return { ...state, error: told.error };
		}
		return { ...state };
	}

	audioCommand(key: int32, command: string, value: number): number[] {
		const held = this.sounds.get(key);
		if (held === null) { throw new Error(`the program has no loaded sound ${key}`); }
		if (command === "interval") {
			held.updateEvery = Math.max(1, value);
			held.untilUpdate = held.updateEvery;
		}
		if (command === "play" && held.voice === null) { this.hear(held, null); }
		if (command === "stop") { this.endVoice(held.voice, "stop", 0); }
		const kept = held.state;
		const state = kept === null ? player(held.audio, command, value) : this.heldCommand(held, kept, command, value);
		held.error = state.error;
		return numbersOfState(state);
	}

	audioUpdates(key: int32): number[] {
		const held = this.sounds.get(key);
		if (held === null) { return []; }
		const heard = held.updates;
		held.updates = [];
		return heard;
	}

	loaded(key: int32): boolean { return this.sounds.get(key)?.settled ?? true; }

	error(key: int32): string { return this.sounds.get(key)?.error ?? ""; }

	play(key: int32, volume: number, playbackRate: number): void {
		const held = this.sounds.get(key);
		held?.sound?.play({ volume, playbackRate });
		const stream = held?.stream;
		if (held !== null && stream !== null) { start(held, stream); }
	}

	pause(key: int32): void {
		const held = this.sounds.get(key);
		held?.sound?.pause();
		held?.stream?.pause();
	}

	resume(key: int32): void {
		const held = this.sounds.get(key);
		held?.sound?.resume();
		held?.stream?.resume();
	}

	stop(key: int32): void {
		const held = this.sounds.get(key);
		held?.sound?.stop();
		held?.stream?.stop();
	}

	setVolume(key: int32, volume: number, duration: number): void {
		const held = this.sounds.get(key);
		this.buses.get(key)?.setVolume(volume, { duration });
		held?.sound?.setVolume(volume, { duration });
		held?.stream?.setVolume(volume, { duration });
	}

	close(key: int32): void {
		this.buses.get(key)?.dispose();
		this.endVoice(this.sounds.get(key)?.voice ?? null, "closed", 0);
		this.sounds.get(key)?.dispose();
		this.buses.delete(key);
		this.sounds.delete(key);
	}

	closeAll(): void {
		for (const held of this.sounds.values()) { held.dispose(); }
		for (const bus of this.buses.values()) { bus.dispose(); }
		this.sounds.clear();
		this.buses.clear();
	}
}
