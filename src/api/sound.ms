// A game's sounds, over Ion's Web Audio: short ones that play over themselves and music decoded while it plays, on buses
// whose volume reaches what plays.
//
//     const effects = createAudioBus({ volume: 0.8 });
//     const hit = createSound(asset("./hit.mp3"), { bus: effects, maxInstances: 4 });
//     hit.play();
//     effects.setVolume(0.3);
//
//     const battle = createStreamingSound(asset("./battle.mp3"), { loop: true });
//     battle.play();
//     battle.setVolume(0, { duration: 2 });
//
// One file with a position and a status, and recording, are audio.ms.

import { onCleanup } from "../core/cleanup";
import { getOwner } from "../core/runtime";

export interface AudioBusOptions {
	volume?: number | null;
	bus?: AudioBus | null;
}

export interface SoundOptions {
	volume?: number | null;
	bus?: AudioBus | null;
	loop?: boolean | null;
	maxInstances?: int32 | null;
}

export interface StreamingSoundOptions {
	volume?: number | null;
	bus?: AudioBus | null;
	loop?: boolean | null;
}

export interface SoundPlayOptions {
	volume?: number | null;
	playbackRate?: number | null;
}

export interface VolumeFade {
	duration?: number | null;
}

when (raiser) {
	extern function uiOpenBus(volume: number, bus: int32): int32 from "ui.openBus";
	extern function uiOpenSound(path: string, volume: number, bus: int32, loop: boolean, most: int32): int32 from "ui.openSound";
	extern function uiOpenStream(path: string, volume: number, bus: int32, loop: boolean): int32 from "ui.openStream";
	extern function uiSoundLoaded(sound: int32): boolean from "ui.soundLoaded";
	extern function uiSoundError(sound: int32): string from "ui.soundError";
	extern function uiPlaySound(sound: int32, volume: number, rate: number): void from "ui.playSound";
	extern function uiPauseSound(sound: int32): void from "ui.pauseSound";
	extern function uiResumeSound(sound: int32): void from "ui.resumeSound";
	extern function uiStopSound(sound: int32): void from "ui.stopSound";
	extern function uiSetVolume(key: int32, volume: number, duration: number): void from "ui.setVolume";
	extern function uiCloseSound(key: int32): void from "ui.closeSound";

	const LOADED_EVERY_MS = 16;

	// The host plays for a guest, and ends what a guest plays when it closes or starts over.
	export class AudioBus {
		readonly key: int32;
		private set: number;
		private disposed: boolean = false;

		constructor(options: AudioBusOptions) {
			this.set = options.volume ?? 1;
			this.key = uiOpenBus(this.set, options.bus?.key ?? 0);
		}

		get volume(): number { return this.set; }

		setVolume(volume: number, fade: VolumeFade = {}): void {
			if (!this.disposed) { uiSetVolume(this.key, volume, fade.duration ?? 0); }
			this.set = volume;
		}

		dispose(): void {
			if (this.disposed) { return; }
			this.disposed = true;
			uiCloseSound(this.key);
		}
	}

	class GuestSound {
		protected key: int32;
		protected disposed: boolean = false;
		private set: number;

		constructor(key: int32, volume: number) {
			this.key = key;
			this.set = volume;
		}

		pause(): void { if (!this.disposed) { uiPauseSound(this.key); } }

		resume(): void { if (!this.disposed) { uiResumeSound(this.key); } }

		stop(): void { if (!this.disposed) { uiStopSound(this.key); } }

		get volume(): number { return this.set; }

		setVolume(volume: number, fade: VolumeFade = {}): void {
			if (!this.disposed) { uiSetVolume(this.key, volume, fade.duration ?? 0); }
			this.set = volume;
		}

		dispose(): void {
			if (this.disposed) { return; }
			this.disposed = true;
			uiCloseSound(this.key);
		}
	}

	export class StaticSound extends GuestSound {
		constructor(url: string, name: string, options: SoundOptions) {
			super(uiOpenSound(url, options.volume ?? 1, options.bus?.key ?? 0, options.loop ?? false, options.maxInstances ?? -1), options.volume ?? 1);
		}

		get loaded(): Promise<void> { return this.settled(); }

		private async settled(): Promise<void> {
			while (!this.disposed && !uiSoundLoaded(this.key)) {
				await new Promise<void>((resolve): void => { setTimeout((): void => { resolve(); }, LOADED_EVERY_MS); });
			}
			const error = this.disposed ? "" : uiSoundError(this.key);
			if (error !== "") { throw new Error(error); }
		}

		play(options: SoundPlayOptions = {}): void {
			if (!this.disposed) { uiPlaySound(this.key, options.volume ?? 1, options.playbackRate ?? 1); }
		}
	}

	export class StreamingSound extends GuestSound {
		constructor(url: string, name: string, options: StreamingSoundOptions) {
			super(uiOpenStream(url, options.volume ?? 1, options.bus?.key ?? 0, options.loop ?? false), options.volume ?? 1);
		}

		play(): void { if (!this.disposed) { uiPlaySound(this.key, 1, 1); } }
	}
} else {
	import { Buffer } from "std/core/buffer";
	import { sleepAsync } from "std/core/promise";
	import { AudioBuffer, AudioBufferSourceNode, AudioElement, AudioNode, GainNode } from "../../../ion/src/webAudio";
	import { loadFile, releaseFile } from "../../../void/src/loader/file";
	when (js || emcc) {
		import { resolvedUrl } from "../../../void/src/loader/file";
	}
	import { Mixer, Volume, checkedVolume, sharedMixer } from "./soundMixer";

	function outputOf(mixer: Mixer, bus: AudioBus | null): AudioNode {
		return bus?.input()?.node ?? mixer.context.destination;
	}

	export class AudioBus {
		private gain: Volume | null = null;
		private set: number;

		constructor(options: AudioBusOptions) {
			this.set = checkedVolume(options.volume ?? 1);
			const mixer = sharedMixer();
			if (mixer === null) { return; }
			const gain = new Volume(mixer.context, this.set);
			gain.node.connect(outputOf(mixer, options.bus));
			this.gain = gain;
		}

		input(): Volume | null { return this.gain; }

		hold(): void { this.gain?.hold(); }

		advance(ms: number): void { this.gain?.advance(ms / 1000); }

		release(): void { this.gain?.release(); }

		get volume(): number { return this.set; }

		setVolume(volume: number, fade: VolumeFade = {}): void {
			this.set = checkedVolume(volume);
			this.gain?.fade(volume, fade.duration ?? 0);
		}

		dispose(): void { this.gain?.node.disconnect(); }
	}

	function checkedMost(most: int32 | null): int32 | null {
		if (most !== null && most < 1) { throw new Error(`maxInstances must be 1 or more, got ${most}`); }
		return most;
	}

	export type SoundEnd = "end" | "stop" | "cut" | "closed" | "error";

	// Two times this close are one: a place moved in several steps gathers rounding a sound's end must not wait for.
	export const SAME_TIME_MS = 0.001;

	// One play of a sound, for a host that lists what an app plays.
	export class SoundPlay {
		readonly rate: number;
		readonly volume: number;
		readonly into: AudioNode | null;
		readonly own: GainNode | null;
		source: AudioBufferSourceNode | null = null;
		startedAt: number = 0;
		offset: number = 0;
		paused: boolean = false;
		// Told once, with the milliseconds from now to the end where an advance passes it.
		onEnded: (by: SoundEnd, inMs: number) => void = (by: SoundEnd, inMs: number): void => {};

		constructor(rate: number, volume: number, into: AudioNode | null = null, own: GainNode | null = null) {
			this.rate = rate;
			this.volume = volume;
			this.into = into;
			this.own = own;
		}

		silence(): void {
			const source = this.source;
			if (source === null) { return; }
			this.source = null;
			source.onended = null;
			source.stop();
		}
	}

	// `hold`, `advance` and `release` are a held clock's: what plays goes silent in its place, moves by the time that
	// passes, and is heard again from there. A pause of the app's stays apart from them.
	class HostSound {
		onPlay: (play: SoundPlay) => void = (play: SoundPlay): void => {};
		protected held: boolean = false;
		protected url: string;
		// What an error calls the file: a guest's is played from an address of the host's own.
		protected name: string;
		protected mixer: Mixer | null;
		protected gain: Volume | null = null;
		protected loop: boolean;
		protected error: string = "";
		protected disposed: boolean = false;
		private set: number;

		constructor(url: string, name: string, volume: number, bus: AudioBus | null, loop: boolean) {
			this.url = url;
			this.name = name;
			this.set = checkedVolume(volume);
			this.loop = loop;
			const mixer = sharedMixer();
			this.mixer = mixer;
			if (mixer === null) { return; }
			const gain = new Volume(mixer.context, this.set);
			gain.node.connect(outputOf(mixer, bus));
			this.gain = gain;
		}

		protected fail(why: string): void {
			this.error = `${this.name}: ${why.replace(`${this.url}: `, "")}`;
			console.log(`a sound cannot be played: ${this.error}`);
		}

		protected lost(mixer: Mixer): boolean { return !this.loop && !mixer.heard(); }

		get volume(): number { return this.set; }

		get loops(): boolean { return this.loop; }

		setVolume(volume: number, fade: VolumeFade = {}): void {
			this.set = checkedVolume(volume);
			this.gain?.fade(volume, fade.duration ?? 0);
		}
	}

	export class StaticSound extends HostSound {
		private most: int32 | null;
		private buffer: AudioBuffer | null = null;
		private plays: SoundPlay[] = [];
		private loading: Promise<void>;

		constructor(url: string, name: string, options: SoundOptions) {
			super(url, name, options.volume ?? 1, options.bus, options.loop ?? false);
			this.most = checkedMost(options.maxInstances);
			const mixer = this.mixer;
			this.loading = mixer === null ? Promise.resolve() : this.load(mixer);
		}

		// Rejected with an error that names the file when it cannot be read or decoded.
		get loaded(): Promise<void> { return this.settled(); }

		private async settled(): Promise<void> {
			await this.loading;
			if (this.error !== "") { throw new Error(this.error); }
		}

		private async load(mixer: Mixer): Promise<void> {
			const file = loadFile(this.url);
			try {
				await file.loaded;
				this.buffer = await mixer.context.decodeAudioData(Buffer.from(file.bytes()).buffer);
			} catch (e) { this.fail(e.message); }
			releaseFile(file);
			if (this.buffer === null || this.lost(mixer)) {
				for (const play of this.plays.slice()) { this.end(play, this.buffer === null ? "error" : "stop"); }
				return;
			}
			for (const play of this.plays) {
				if (!play.paused) { this.begin(mixer, play); }
			}
		}

		play(options: SoundPlayOptions = {}): void {
			const volume = checkedVolume(options.volume ?? 1);
			const rate = options.playbackRate ?? 1;
			if (!(rate > 0 && rate < Infinity)) { throw new Error(`play: playbackRate must be above 0, got ${rate}`); }
			const mixer = this.mixer;
			const gain = this.gain;
			if (mixer === null || gain === null || this.disposed || this.error !== "") { return; }
			if (this.buffer !== null && this.lost(mixer)) { return; }
			let own: GainNode | null = null;
			if (volume !== 1) {
				own = mixer.context.createGain();
				own.gain.value = volume;
				own.connect(gain.node);
			}
			const play = new SoundPlay(rate, volume, own ?? gain.node, own);
			this.plays.push(play);
			this.onPlay(play);
			if (this.most !== null && this.plays.length > this.most) { this.end(this.plays[0], "cut"); }
			if (this.buffer !== null) { this.begin(mixer, play); }
		}

		private begin(mixer: Mixer, play: SoundPlay): void {
			const into = play.into;
			if (this.held || into === null) { return; }
			const source = mixer.context.createBufferSource();
			source.buffer = this.buffer;
			source.loop = this.loop;
			source.playbackRate.value = play.rate;
			source.connect(into);
			source.onended = (): void => { this.end(play, "end"); };
			source.start(0, play.offset);
			play.source = source;
			play.startedAt = mixer.context.currentTime;
		}

		private end(play: SoundPlay, by: SoundEnd, inMs: number = 0): void {
			play.silence();
			play.own?.disconnect();
			this.plays = this.plays.filter((other: SoundPlay): boolean => other !== play);
			play.onEnded(by, inMs);
		}

		// The seconds the file lasts, or null until it is loaded.
		get duration(): number | null { return this.buffer?.duration ?? null; }

		placeOf(play: SoundPlay): number {
			const mixer = this.mixer;
			const buffer = this.buffer;
			if (play.source === null || buffer === null || mixer === null) { return play.offset; }
			const place = play.offset + (mixer.context.currentTime - play.startedAt) * play.rate;
			return this.loop ? place % buffer.duration : place;
		}

		private rest(play: SoundPlay): void {
			play.offset = this.placeOf(play);
			play.silence();
		}

		hold(): void {
			this.held = true;
			this.gain?.hold();
			for (const play of this.plays) { this.rest(play); }
		}

		advance(ms: number): void {
			this.gain?.advance(ms / 1000);
			const buffer = this.buffer;
			if (buffer === null) { return; }
			for (const play of this.plays.slice()) {
				if (play.paused) { continue; }
				const left = (buffer.duration - play.offset) / play.rate * 1000;
				if (!this.loop && left <= ms + SAME_TIME_MS) {
					this.end(play, "end", Math.min(left, ms));
				} else {
					play.offset = (play.offset + ms / 1000 * play.rate) % buffer.duration;
				}
			}
		}

		release(): void {
			this.held = false;
			this.gain?.release();
			const mixer = this.mixer;
			if (mixer === null || this.buffer === null) { return; }
			for (const play of this.plays) {
				if (!play.paused) { this.begin(mixer, play); }
			}
		}

		pause(): void {
			for (const play of this.plays) {
				this.rest(play);
				play.paused = true;
			}
		}

		resume(): void {
			const mixer = this.mixer;
			if (mixer === null) { return; }
			for (const play of this.plays) {
				if (!play.paused) { continue; }
				play.paused = false;
				if (this.buffer !== null) { this.begin(mixer, play); }
			}
		}

		stop(): void { this.endAll("stop"); }

		private endAll(by: SoundEnd): void {
			for (const play of this.plays.slice()) { this.end(play, by); }
		}

		dispose(): void {
			this.disposed = true;
			this.endAll("closed");
			this.gain?.node.disconnect();
		}
	}

	export class StreamingSound extends HostSound {
		private element: AudioElement | null = null;
		private opening: Promise<void> | null = null;
		private asked: Promise<void> = Promise.resolve();
		private wanted: boolean = false;
		private paused: boolean = false;
		private current: SoundPlay | null = null;
		// Where a held clock has it, in seconds.
		private place: number = 0;
		private unfollow: () => void = (): void => {};

		constructor(url: string, name: string, options: StreamingSoundOptions) {
			super(url, name, options.volume ?? 1, options.bus, options.loop ?? false);
			const mixer = this.mixer;
			if (mixer === null) { return; }
			this.unfollow = mixer.follow((awake: boolean): void => {
				if (awake) { this.go(mixer); } else { this.element?.pause(); }
			});
		}

		play(): void {
			const mixer = this.mixer;
			if (mixer === null || this.disposed || this.error !== "" || (this.wanted && !this.paused) || (!this.wanted && this.lost(mixer))) { return; }
			if (!this.wanted) { this.begin(); }
			this.wanted = true;
			this.setPaused(false);
			this.go(mixer);
		}

		private begin(): void {
			const play = new SoundPlay(1, 1);
			this.current = play;
			this.place = 0;
			this.onPlay(play);
		}

		private setPaused(paused: boolean): void {
			this.paused = paused;
			const play = this.current;
			if (play !== null) { play.paused = paused; }
		}

		private end(by: SoundEnd, inMs: number = 0): void {
			this.wanted = false;
			const play = this.current;
			this.current = null;
			play?.onEnded(by, inMs);
		}

		// The seconds the file lasts, or null while they are not known.
		get duration(): number | null {
			const seconds = this.element?.duration ?? 0;
			return seconds > 0 && seconds < Infinity ? seconds : null;
		}

		placeOf(play: SoundPlay): number { return play !== this.current ? 0 : this.held ? this.place : this.element?.currentTime ?? 0; }

		hold(): void {
			this.gain?.hold();
			if (this.wanted) { this.place = this.element?.currentTime ?? 0; }
			this.held = true;
			this.element?.pause();
		}

		advance(ms: number): void {
			this.gain?.advance(ms / 1000);
			if (!this.wanted || this.paused || this.element === null) { return; }
			const duration = this.duration;
			const next = this.place + ms / 1000;
			if (duration === null || next < duration - SAME_TIME_MS / 1000) {
				this.place = next;
			} else if (this.loop) {
				this.place = next % duration;
			} else {
				const left = (duration - this.place) * 1000;
				this.place = 0;
				this.end("end", Math.min(left, ms));
			}
		}

		release(): void {
			this.held = false;
			this.gain?.release();
			const mixer = this.mixer;
			const element = this.element;
			if (element !== null) { element.currentTime = this.place; }
			if (mixer !== null) { this.go(mixer); }
		}

		private go(mixer: Mixer): void {
			if (this.wanted && !this.paused && this.error === "") { this.asked = this.start(mixer); }
		}

		// Up to `element.play` nothing waits in a browser, because a page lets sound start only inside the tap's event.
		private async start(mixer: Mixer): Promise<void> {
			if (this.element === null) {
				when (js || emcc) {
					this.take(mixer, resolvedUrl(this.url));
				} else {
					if (this.opening === null) { this.opening = this.read(mixer); }
					await this.opening;
				}
			}
			when (js || emcc) {
				if (!mixer.heard()) { return; }
			}
			const element = this.element;
			if (element === null || !this.wanted || this.paused || !element.paused) { return; }
			if (this.held) {
				await this.opened(element);
				return;
			}
			try { await element.play(); } catch (e) {
				if (this.disposed) { return; }
				if (element.error !== null) { this.refuse(e.message); } else if (this.lost(mixer)) { this.end("stop"); }
			}
		}

		// A held clock needs its length, which is not a number until the file is open, and playing it would be heard.
		private async opened(element: AudioElement): Promise<void> {
			while (this.element === element && Number.isNaN(element.duration) && element.error === null) { await sleepAsync(2); }
			const error = this.element === element ? element.error : null;
			if (error !== null) { this.refuse(error.message); }
		}

		private refuse(why: string): void {
			this.fail(why);
			this.end("error");
		}

		private take(mixer: Mixer, source: ArrayBuffer | string): void {
			const gain = this.gain;
			const output = mixer.output;
			if (gain === null || output === null || this.disposed) { return; }
			try {
				const element = new AudioElement(source);
				element.loop = this.loop;
				element.onended = (): void => { this.end("end"); };
				output.createMediaElementSource(element).connect(gain.node);
				this.element = element;
			} catch (e) { this.refuse(e.message); }
		}

		private async read(mixer: Mixer): Promise<void> {
			const file = loadFile(this.url);
			try {
				await file.loaded;
				this.take(mixer, Buffer.from(file.bytes()).buffer);
			} catch (e) { this.refuse(e.message); }
			releaseFile(file);
		}

		// Why the last play did not start, or "".
		async started(): Promise<string> {
			await this.asked;
			return this.error;
		}

		pause(): void {
			if (!this.wanted) { return; }
			this.setPaused(true);
			this.element?.pause();
		}

		resume(): void { if (this.wanted && this.paused) { this.play(); } }

		stop(): void {
			this.end("stop");
			this.paused = false;
			this.place = 0;
			const element = this.element;
			if (element === null) { return; }
			element.pause();
			element.currentTime = 0;
		}

		dispose(): void {
			this.disposed = true;
			this.end("closed");
			this.unfollow();
			this.element?.close();
			this.element = null;
			this.gain?.node.disconnect();
		}
	}
}

export function createAudioBus(options: AudioBusOptions = {}): AudioBus {
	const bus = new AudioBus(options);
	if (getOwner() !== null) { onCleanup((): void => { bus.dispose(); }); }
	return bus;
}

export function createSound(url: string, options: SoundOptions = {}): StaticSound {
	const sound = new StaticSound(url, url, options);
	if (getOwner() !== null) { onCleanup((): void => { sound.dispose(); }); }
	return sound;
}

export function createStreamingSound(url: string, options: StreamingSoundOptions = {}): StreamingSound {
	const sound = new StreamingSound(url, url, options);
	if (getOwner() !== null) { onCleanup((): void => { sound.dispose(); }); }
	return sound;
}
