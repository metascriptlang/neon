// Exact's rule (@13baecf13): an effect and a fade are on the app's clock (runner/src/sound.rs), a player, for music, stays on
// real time and is only listed (docs/contract-for-agents.md:9379). Import nothing of the sound library here: the native
// clock names this table in apps that play no sound.

// "cut": a later play of a sound with `maxInstances` let it go.
export type SoundEnd = "end" | "stop" | "cut" | "closed" | "error";

export interface SoundVoice {
	id: int32;
	path: string;
	startMs: number;
	// Where an effect is expected to end while it plays, and where anything did once it has; null for a loop, for what is
	// paused or still loads, and for a player.
	endMs: number | null;
	// The sound's times the play's; a bus is not counted.
	volume: number;
	rate: number;
	loop: boolean;
	// "waiting" while its file loads.
	state: "waiting" | "sounding" | "paused" | "ended";
	endedBy: SoundEnd | null;
	error: string | null;
}

export interface Heard {
	volume: number;
	rate: number;
	loop: boolean;
	state: "waiting" | "sounding" | "paused";
	leftMs: number | null;
}

export abstract class Timed {
	hold(): void {}

	advance(ms: number): void {}

	release(): void {}
}

export abstract class Playing extends Timed {
	abstract heard(): Heard;
}

export abstract class Fading extends Timed {
	abstract fading(): boolean;
}

// How many plays the list keeps, as Exact's state shows (runner/src/agent/sound.rs SHOWN); more while more go on.
const LISTED: int32 = 64;

// A data: uri is the file itself, so its header stands for it in what is shown.
export function shownPath(path: string): string {
	return path.startsWith("data:") ? `${path.slice(0, path.indexOf(",") + 1)}…` : path;
}

class Voice {
	readonly id: int32;
	readonly path: string;
	readonly startMs: number;
	// Let go at the end, so the list keeps no sound's bytes.
	play: Playing | null;
	ended: SoundVoice | null = null;

	constructor(id: int32, path: string, startMs: number, play: Playing) {
		this.id = id;
		this.path = path;
		this.startMs = startMs;
		this.play = play;
	}
}

export class SoundTable {
	held: boolean = false;
	// The effects whose files are still on their way: until one is here a held clock does not know when it ends.
	loading: int32 = 0;
	private now: () => number;
	private voices: Voice[] = [];
	private fades: Fading[] = [];
	private lastId: int32 = 0;

	constructor(now: () => number) { this.now = now; }

	begin(path: string, play: Playing): void {
		this.lastId += 1;
		this.voices.push(new Voice(this.lastId, shownPath(path), this.now(), play));
		const over = this.voices.length > LISTED ? this.voices.findIndex((each: Voice): boolean => each.play === null) : -1;
		if (over >= 0) { this.voices.splice(over, 1); }
	}

	// `inMs` is how far off the end is where an advance passes it.
	end(play: Playing, by: SoundEnd, inMs: number = 0, error: string | null = null): void {
		const at = this.voices.findIndex((each: Voice): boolean => each.play === play);
		if (at < 0) { return; }
		const voice = this.voices[at];
		voice.ended = { ...this.shown(voice, play), state: "ended", endedBy: by, endMs: this.now() + inMs, error };
		voice.play = null;
	}

	fade(volume: Fading): void {
		this.fades = this.fades.filter((other: Fading): boolean => other !== volume && other.fading());
		this.fades.push(volume);
	}

	private shown(voice: Voice, play: Playing): SoundVoice {
		const heard = play.heard();
		const left = heard.state === "sounding" ? heard.leftMs : null;
		return {
			id: voice.id, path: voice.path, startMs: voice.startMs, endMs: left === null ? null : this.now() + left,
			volume: heard.volume, rate: heard.rate, loop: heard.loop, state: heard.state, endedBy: null, error: null,
		};
	}

	// The last plays, oldest first.
	list(): SoundVoice[] {
		const listed: SoundVoice[] = [];
		for (const voice of this.voices) {
			const play = voice.play;
			const ended = voice.ended;
			if (play !== null) { listed.push(this.shown(voice, play)); } else if (ended !== null) { listed.push(ended); }
		}
		return listed;
	}

	private moving(): Timed[] {
		const moving: Timed[] = [];
		for (const volume of this.fades) { moving.push(volume); }
		for (const voice of this.voices) {
			const play = voice.play;
			if (play !== null) { moving.push(play); }
		}
		return moving;
	}

	hold(): void {
		if (this.held) { return; }
		this.held = true;
		for (const each of this.moving()) { each.hold(); }
	}

	// The held clock is about to pass `ms`; what ends in it ends at its own time.
	advance(ms: number): void {
		if (ms <= 0) { return; }
		for (const each of this.moving()) { each.advance(ms); }
	}

	release(): void {
		if (!this.held) { return; }
		this.held = false;
		for (const each of this.moving()) { each.release(); }
	}
}

// The app's own, which animation/nativeClock.ms holds and moves with its clock.
export const appSounds: SoundTable = new SoundTable((): number => performance.now());
