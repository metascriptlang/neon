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
	import { AnalyserNode, AudioBuffer, AudioBufferSourceNode, AudioElement, AudioNode, BaseAudioContext, GainNode } from "../../../ion/src/webAudio";
	import { loadFile, releaseFile } from "../../../void/src/loader/file";
	when (js || emcc) {
		import { resolvedUrl } from "../../../void/src/loader/file";
	}
	import { FrameClock, placeOf } from "./soundMatch";
	import { Mixer, Volume, checkedVolume, sharedMixer } from "./soundMixer";
	import { Heard, Playing, SoundEnd, SoundTable, appSounds } from "./soundTable";

	function outputOf(mixer: Mixer, bus: AudioBus | null): AudioNode {
		return bus?.input()?.node ?? mixer.context.destination;
	}

	export class AudioBus {
		private gain: Volume | null = null;
		private set: number;

		constructor(options: AudioBusOptions, table: SoundTable = appSounds) {
			this.set = checkedVolume(options.volume ?? 1);
			const mixer = sharedMixer();
			if (mixer === null) { return; }
			const gain = new Volume(mixer.context, this.set, table);
			gain.node.connect(outputOf(mixer, options.bus));
			this.gain = gain;
		}

		input(): Volume | null { return this.gain; }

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

	// Two times this close are one: a place moved in several steps gathers rounding a sound's end must not wait for.
	const SAME_TIME_MS = 0.001;

	class HostSound {
		protected url: string;
		// What an error calls the file: a guest's is played from an address of the host's own.
		protected name: string;
		protected table: SoundTable;
		protected mixer: Mixer | null;
		protected gain: Volume | null = null;
		protected loop: boolean;
		protected error: string = "";
		protected disposed: boolean = false;
		private set: number;

		constructor(url: string, name: string, volume: number, bus: AudioBus | null, loop: boolean, table: SoundTable) {
			this.url = url;
			this.name = name;
			this.table = table;
			this.set = checkedVolume(volume);
			this.loop = loop;
			const mixer = sharedMixer();
			this.mixer = mixer;
			if (mixer === null) { return; }
			const gain = new Volume(mixer.context, this.set, table);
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

	async function decoded(url: string, mixer: Mixer): Promise<AudioBuffer> {
		const file = loadFile(url);
		try {
			await file.loaded;
			return await mixer.context.decodeAudioData(Buffer.from(file.bytes()).buffer);
		} finally { releaseFile(file); }
	}

	// A decoded file at a place it keeps while it is silent.
	class BufferPlay {
		offset: number = 0;
		private context: BaseAudioContext;
		private loop: boolean;
		private rate: number;
		private into: AudioNode;
		private source: AudioBufferSourceNode | null = null;
		private startedAt: number = 0;
		private seconds: number = 0;

		constructor(context: BaseAudioContext, loop: boolean, rate: number, into: AudioNode) {
			this.context = context;
			this.loop = loop;
			this.rate = rate;
			this.into = into;
		}

		begin(buffer: AudioBuffer, ended: () => void, at: number = 0): void {
			if (this.source !== null) { return; }
			const source = this.context.createBufferSource();
			source.buffer = buffer;
			source.loop = this.loop;
			source.playbackRate.value = this.rate;
			source.connect(this.into);
			source.onended = ended;
			source.start(at, this.offset);
			this.source = source;
			this.startedAt = Math.max(at, this.context.currentTime);
			this.seconds = buffer.duration;
		}

		get place(): number {
			if (this.source === null) { return this.offset; }
			const place = this.offset + Math.max(0, this.context.currentTime - this.startedAt) * this.rate;
			return this.loop ? place % this.seconds : place;
		}

		silence(): void {
			const source = this.source;
			if (source === null) { return; }
			this.source = null;
			source.onended = null;
			source.stop();
		}

		hold(): void {
			this.offset = this.place;
			this.silence();
		}
	}

	// One play of a `StaticSound`. A pause of the app's stays apart from a held clock: a release starts nothing it paused.
	class EffectPlay extends Playing {
		private sound: StaticSound;
		private table: SoundTable;
		private rate: number;
		private volume: number;
		private own: GainNode | null = null;
		private track: BufferPlay;
		private paused: boolean = false;

		constructor(sound: StaticSound, table: SoundTable, context: BaseAudioContext, rate: number, volume: number, output: AudioNode) {
			super();
			this.sound = sound;
			this.table = table;
			this.rate = rate;
			this.volume = volume;
			let into = output;
			if (volume !== 1) {
				const own = context.createGain();
				own.gain.value = volume;
				own.connect(output);
				this.own = own;
				into = own;
			}
			this.track = new BufferPlay(context, sound.loops, rate, into);
		}

		begin(): void {
			const buffer = this.sound.buffer;
			if (buffer === null || this.paused || this.table.held) { return; }
			this.track.begin(buffer, (): void => { this.sound.end(this, "end"); });
		}

		close(): void {
			this.track.silence();
			this.own?.disconnect();
		}

		heard(): Heard {
			const buffer = this.sound.buffer;
			return {
				volume: this.volume * this.sound.volume, rate: this.rate, loop: this.sound.loops,
				state: buffer === null ? "waiting" : this.paused ? "paused" : "sounding",
				leftMs: buffer === null || this.sound.loops ? null : Math.max(0, buffer.duration - this.track.place) / this.rate * 1000,
			};
		}

		hold(): void { this.track.hold(); }

		advance(ms: number): void {
			const buffer = this.sound.buffer;
			if (buffer === null || this.paused) { return; }
			const left = (buffer.duration - this.track.offset) / this.rate * 1000;
			if (!this.sound.loops && left <= ms + SAME_TIME_MS) {
				this.sound.end(this, "end", Math.min(left, ms));
			} else {
				this.track.offset = (this.track.offset + ms / 1000 * this.rate) % buffer.duration;
			}
		}

		release(): void { this.begin(); }

		pause(): void {
			this.hold();
			this.paused = true;
		}

		resume(): void {
			this.paused = false;
			this.begin();
		}
	}

	export class StaticSound extends HostSound {
		buffer: AudioBuffer | null = null;
		private most: int32 | null;
		private plays: EffectPlay[] = [];
		private loading: Promise<void>;

		constructor(url: string, name: string, options: SoundOptions, table: SoundTable = appSounds) {
			super(url, name, options.volume ?? 1, options.bus, options.loop ?? false, table);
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
			this.table.loading += 1;
			try { this.buffer = await decoded(this.url, mixer); } catch (e) { this.fail(e.message); }
			this.table.loading -= 1;
			if (this.buffer === null || this.lost(mixer)) {
				this.endAll(this.buffer === null ? "error" : "stop");
				return;
			}
			for (const play of this.plays) { play.begin(); }
		}

		play(options: SoundPlayOptions = {}): void {
			const volume = checkedVolume(options.volume ?? 1);
			const rate = options.playbackRate ?? 1;
			if (!(rate > 0 && rate < Infinity)) { throw new Error(`play: playbackRate must be above 0, got ${rate}`); }
			const mixer = this.mixer;
			const gain = this.gain;
			if (mixer === null || gain === null || this.disposed || this.error !== "") { return; }
			if (this.buffer !== null && this.lost(mixer)) { return; }
			const play = new EffectPlay(this, this.table, mixer.context, rate, volume, gain.node);
			this.plays.push(play);
			this.table.begin(this.name, play);
			if (this.most !== null && this.plays.length > this.most) { this.end(this.plays[0], "cut"); }
			play.begin();
		}

		end(play: EffectPlay, by: SoundEnd, inMs: number = 0): void {
			this.table.end(play, by, inMs, by === "error" ? this.error : null);
			play.close();
			this.plays = this.plays.filter((other: EffectPlay): boolean => other !== play);
		}

		pause(): void { for (const play of this.plays) { play.pause(); } }

		resume(): void { for (const play of this.plays) { play.resume(); } }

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

	class StreamPlay extends Playing {
		private stream: StreamingSound;

		constructor(stream: StreamingSound) {
			super();
			this.stream = stream;
		}

		heard(): Heard { return { volume: this.stream.volume, rate: 1, loop: this.stream.loops, state: this.stream.state, leftMs: null }; }
	}

	const HEARD_FRAMES: int32 = 32768;
	const HEARD_S = 0.4;
	const LEAD_S = 0.02;
	const CROSS_S = 0.03;
	const LOOK_AGAIN_MS = 50;
	const LOOKS_AT_MOST = 40;

	// A looping track in a browser starts on the page's own <audio>, which plays while it downloads but is silent for 5 to
	// 9 ms at each start over, and crosses to its decoded samples once they are in (gapless.js @1eb8d82 Track.ts). Where
	// the element's sound stands is read off the sound itself: its `currentTime` is up to 23 ms away in Safari.
	export class StreamingSound extends HostSound {
		private element: AudioElement | null = null;
		private leaving: AudioElement | null = null;
		private elementGain: GainNode | null = null;
		private heard: AnalyserNode | null = null;
		private heardSince: number = 0;
		private looks: int32 = 0;
		private clock: FrameClock | null = null;
		private whole: AudioBuffer | null = null;
		private track: BufferPlay | null = null;
		private opening: Promise<void> | null = null;
		private asked: Promise<void> = Promise.resolve();
		private wanted: boolean = false;
		private paused: boolean = false;
		private current: StreamPlay | null = null;
		private unfollow: () => void = (): void => {};

		constructor(url: string, name: string, options: StreamingSoundOptions, table: SoundTable = appSounds) {
			super(url, name, options.volume ?? 1, options.bus, options.loop ?? false, table);
			const mixer = this.mixer;
			if (mixer === null) { return; }
			this.unfollow = mixer.follow((awake: boolean): void => {
				if (awake) { this.go(mixer); } else { this.silence(); }
			});
		}

		play(): void {
			const mixer = this.mixer;
			if (mixer === null || this.disposed || this.error !== "" || (this.wanted && !this.paused) || (!this.wanted && this.lost(mixer))) { return; }
			if (!this.wanted) { this.begin(); }
			this.wanted = true;
			this.paused = false;
			this.go(mixer);
		}

		private begin(): void {
			const play = new StreamPlay(this);
			this.current = play;
			this.table.begin(this.name, play);
		}

		private end(by: SoundEnd): void {
			this.wanted = false;
			const play = this.current;
			this.current = null;
			if (play !== null) { this.table.end(play, by, 0, by === "error" ? this.error : null); }
		}

		get state(): "waiting" | "sounding" | "paused" { return this.element === null && this.track === null ? "waiting" : this.paused ? "paused" : "sounding"; }

		private go(mixer: Mixer): void {
			if (this.wanted && !this.paused && this.error === "") { this.asked = this.start(mixer); }
		}

		// Up to `element.play` nothing waits in a browser, because a page lets sound start only inside the tap's event.
		private async start(mixer: Mixer): Promise<void> {
			if (this.element === null && this.track === null) {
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
			if (!this.wanted || this.paused) { return; }
			const element = this.element;
			if (element !== null && !element.paused) { return; }
			if (this.whole !== null) {
				if (this.track === null) { this.settle(mixer, this.whole); }
				this.track?.begin(this.whole, (): void => {});
				return;
			}
			if (element === null) { return; }
			try {
				await element.play();
				when (js || emcc) {
					if (this.loop) { this.follow(mixer); }
				}
			} catch (e) {
				if (this.disposed) { return; }
				if (element.error !== null) { this.refuse(e.message); } else if (this.lost(mixer)) { this.end("stop"); }
			}
		}

		private follow(mixer: Mixer): void {
			this.heardSince = mixer.context.currentTime;
			this.looks = 0;
			if (this.clock === null && this.track === null) { this.clock = new FrameClock(mixer.context); }
			if (this.opening === null) { this.opening = this.keep(mixer); }
		}

		private async keep(mixer: Mixer): Promise<void> {
			try {
				const whole = await decoded(this.url, mixer);
				if (this.disposed) { return; }
				this.whole = whole;
				this.look(mixer);
			} catch (e) {
				if (!this.disposed) { console.log(`a looping sound keeps the browser's gap: ${this.name}: ${e.message}`); }
			}
		}

		// How far the track is ahead of the context's clock, by what was just heard of it.
		private aheadNow(mixer: Mixer, element: AudioElement, whole: AudioBuffer): number | null {
			const rate = whole.sampleRate;
			const samples = new Float32Array(HEARD_FRAMES);
			const now = this.clock?.timed((): void => { this.heard?.getFloatTimeDomainData(samples); }) ?? null;
			if (now === null) { return null; }
			const count = Math.min(HEARD_FRAMES, Math.round(HEARD_S * rate));
			const last: number[] = [];
			for (let i = HEARD_FRAMES - count; i < HEARD_FRAMES; i++) { last.push(samples[i]); }
			const place = placeOf(last, whole, Math.round(element.currentTime * rate - count) as int32);
			return place === null ? null : (place + count) / rate - now;
		}

		private look(mixer: Mixer): void {
			const whole = this.whole;
			const element = this.element;
			if (this.disposed || whole === null || element === null || this.track !== null || element.paused) { return; }
			let ahead: number | null = null;
			if (mixer.context.currentTime - this.heardSince > HEARD_S + CROSS_S) {
				this.looks += 1;
				ahead = this.aheadNow(mixer, element, whole);
			}
			if (ahead === null && this.looks >= LOOKS_AT_MOST) { ahead = element.currentTime - mixer.context.currentTime; }
			if (ahead !== null) {
				this.cross(mixer, element, whole, ahead);
			} else {
				setTimeout((): void => { this.look(mixer); }, LOOK_AGAIN_MS);
			}
		}

		private cross(mixer: Mixer, element: AudioElement, whole: AudioBuffer, ahead: number): void {
			const gain = this.gain;
			const old = this.elementGain;
			if (gain === null || old === null) { return; }
			const from = mixer.context.currentTime + LEAD_S;
			const own = mixer.context.createGain();
			own.connect(gain.node);
			own.gain.setValueAtTime(0, 0).setValueAtTime(0, from).linearRampToValueAtTime(1, from + CROSS_S);
			old.gain.setValueAtTime(1, from).linearRampToValueAtTime(0, from + CROSS_S);
			const track = new BufferPlay(mixer.context, true, 1, own);
			track.offset = (from + ahead + whole.duration) % whole.duration;
			track.begin(whole, (): void => {}, from);
			this.track = track;
			this.leaving = element;
			this.element = null;
			this.stopClock();
			setTimeout((): void => { this.leave(); }, (LEAD_S + CROSS_S) * 1000 + LOOK_AGAIN_MS);
		}

		private stopClock(): void {
			this.clock?.stop();
			this.clock = null;
		}

		private leave(): void {
			this.leaving?.close();
			this.leaving = null;
		}

		// The element is silent, so the decoded track goes on from its place unheard.
		private settle(mixer: Mixer, whole: AudioBuffer): void {
			const element = this.element;
			const gain = this.gain;
			if (element === null || gain === null) { return; }
			const track = new BufferPlay(mixer.context, true, 1, gain.node);
			track.offset = element.currentTime % whole.duration;
			this.track = track;
			this.element = null;
			element.close();
			this.stopClock();
		}

		private silence(): void {
			this.element?.pause();
			this.track?.hold();
			this.leave();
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
				const node = output.createMediaElementSource(element);
				this.element = element;
				if (!this.loop) {
					node.connect(gain.node);
					return;
				}
				const own = output.createGain();
				const heard = output.createAnalyser();
				heard.fftSize = HEARD_FRAMES;
				node.connect(heard).connect(own).connect(gain.node);
				this.elementGain = own;
				this.heard = heard;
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
			this.paused = true;
			this.silence();
		}

		resume(): void { if (this.wanted && this.paused) { this.play(); } }

		stop(): void {
			this.end("stop");
			this.paused = false;
			this.silence();
			if (this.element !== null) { this.element.currentTime = 0; }
			if (this.track !== null) { this.track.offset = 0; }
		}

		dispose(): void {
			this.disposed = true;
			this.end("closed");
			this.unfollow();
			this.silence();
			this.stopClock();
			this.element?.close();
			this.element = null;
			this.track = null;
			this.whole = null;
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

// With `loop: true` a browser holds the whole track decoded once it has played it for a moment, about 23 MB a minute of
// stereo at 48 kHz; every other stream is decoded while it plays.
export function createStreamingSound(url: string, options: StreamingSoundOptions = {}): StreamingSound {
	const sound = new StreamingSound(url, url, options);
	if (getOwner() !== null) { onCleanup((): void => { sound.dispose(); }); }
	return sound;
}
