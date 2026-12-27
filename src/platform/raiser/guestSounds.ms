import { AudioBus, StaticSound, StreamingSound } from "../../api/sound";
import { Heard, Playing, SoundEnd, SoundTable, SoundVoice, shownPath } from "../../api/soundTable";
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

export type GuestVoice = SoundVoice;

class HeldSound {
	readonly path: string;
	sound: StaticSound | null = null;
	stream: StreamingSound | null = null;
	audio: int32 = 0;
	updates: number[] = [];
	// The play of expo-av's Sound that has not ended.
	playing: AudioPlay | null = null;
	disposed: boolean = false;
	settled: boolean = false;
	error: string = "";
	failed: (why: string) => void = (why: string): void => {};

	constructor(path: string) { this.path = path; }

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

class AudioPlay extends Playing {
	private held: HeldSound;

	constructor(held: HeldSound) {
		super();
		this.held = held;
	}

	heard(): Heard {
		const held = this.held;
		const state = held.settled && held.error === "" && !held.disposed ? player(held.audio, "status") : null;
		if (state === null || !state.isLoaded) { return { volume: 1, rate: 1, loop: false, state: held.settled ? "sounding" : "waiting", leftMs: null }; }
		return { volume: state.isMuted ? 0 : state.volume, rate: state.rate, loop: state.isLooping, state: state.isPlaying ? "sounding" : "paused", leftMs: null };
	}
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
	stream.play();
	held.end(await stream.started());
}

// One count for every run: a component of the run before still lets its sounds go once the next has begun.
let last: int32 = 0;

// What one run of a guest's program plays: a program that starts over gets sounds of its own, and those before it end.
export class GuestSounds {
	private buses: Map<int32, AudioBus> = new Map<int32, AudioBus>();
	private sounds: Map<int32, HeldSound> = new Map<int32, HeldSound>();
	readonly table: SoundTable;

	constructor(now: () => number) { this.table = new SoundTable(now); }

	private busOf(key: int32): AudioBus | null {
		if (key === 0) { return null; }
		const bus = this.buses.get(key);
		if (bus === null) { throw new Error(`the program has no audio bus ${key}`); }
		return bus;
	}

	openBus(volume: number, bus: int32): int32 {
		const made = new AudioBus({ volume, bus: this.busOf(bus) }, this.table);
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
			const sound = new StaticSound(url, held.path, { volume, bus: this.busOf(bus), loop, maxInstances: most < 0 ? null : most }, this.table);
			held.sound = sound;
			settle(held, sound);
		});
	}

	openStream(path: string, urls: AssetUrl, volume: number, bus: int32, loop: boolean, failed: (why: string) => void): int32 {
		return this.open(path, urls, failed, (held: HeldSound, url: string): void => {
			held.stream = new StreamingSound(url, held.path, { volume, bus: this.busOf(bus), loop }, this.table);
		});
	}

	// The Audio.Sound of expo-av, played by the service the host plays its own with.
	openAudio(path: string, urls: AssetUrl, setup: number[]): int32 {
		return this.open(path, urls, (why: string): void => {}, (held: HeldSound, url: string): void => {
			held.audio = takeSoundId();
			this.loadAudio(held, url, setup);
		});
	}

	private async loadAudio(held: HeldSound, url: string, sent: number[]): Promise<void> {
		const setup = setupOfNumbers(url, sent);
		if (setup.shouldPlay) { this.beginAudio(held); }
		let error = "";
		try {
			const state = await hostCapture("Sound.loadAsync").soundLoad(held.audio, setup, (now: SoundState): void => {
				held.error = now.error;
				if (now.didJustFinish && !now.isLooping) { this.endAudio(held, "end"); }
				for (const each of numbersOfState(now)) { held.updates.push(each); }
			});
			if (!state.isLoaded) { error = state.error === "" ? "the sound did not load" : state.error; }
		} catch (e) { error = e.message; }
		if (held.disposed && error === "") { unload(held.audio); }
		held.end(error);
		held.error = held.error.replace(url, held.path);
		if (error !== "") { this.endAudio(held, "error"); }
	}

	private beginAudio(held: HeldSound): void {
		const play = new AudioPlay(held);
		held.playing = play;
		this.table.begin(held.path, play);
	}

	private endAudio(held: HeldSound, by: SoundEnd): void {
		const play = held.playing;
		held.playing = null;
		if (play !== null) { this.table.end(play, by, 0, by === "error" ? held.error : null); }
	}

	audioCommand(key: int32, command: string, value: number): number[] {
		const held = this.sounds.get(key);
		if (held === null) { throw new Error(`the program has no loaded sound ${key}`); }
		if (command === "play" && held.playing === null) { this.beginAudio(held); }
		if (command === "stop") { this.endAudio(held, "stop"); }
		const state = player(held.audio, command, value);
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
		const held = this.sounds.get(key);
		if (held !== null) {
			this.endAudio(held, "closed");
			held.dispose();
		}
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
