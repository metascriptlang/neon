import { AudioContext, BaseAudioContext, GainNode } from "../../../ion/src/webAudio";
import { Fading, SoundTable } from "./soundTable";

when (js && !server) {
	import { watchPage } from "../platform/browser/pageWake";
} else when (emcc) {
	import { watchPage } from "../platform/sokol/pageWake";
}

// Babylon audioEngineV2.ts:207 parameterRampDuration @dafb8b0: a step in a gain is heard as a click.
const SMOOTHED_S = 0.01;

export function checkedVolume(volume: number): number {
	if (!(volume >= 0 && volume < Infinity)) { throw new Error(`volume must be 0 or more, got ${volume}`); }
	return volume;
}

export class Volume extends Fading {
	readonly node: GainNode;
	private context: BaseAudioContext;
	private table: SoundTable;
	private from: number;
	private to: number;
	private start: number = 0;
	private end: number = 0;
	// Under a held clock `to` is where the fade has come, and the clock takes it on to `goal` over `left` seconds.
	private goal: number = 0;
	private left: number = 0;

	constructor(context: BaseAudioContext, volume: number, table: SoundTable) {
		super();
		this.context = context;
		this.table = table;
		this.node = context.createGain();
		this.node.gain.value = volume;
		this.from = volume;
		this.to = volume;
	}

	private at(time: number): number {
		if (time >= this.end) { return this.to; }
		return this.from + (this.to - this.from) * (time - this.start) / (this.end - this.start);
	}

	private get place(): number { return this.at(this.context.currentTime); }

	fading(): boolean { return this.table.held ? this.left > 0 : this.context.currentTime < this.end; }

	hold(): void {
		this.goal = this.to;
		this.left = Math.max(0, this.end - this.context.currentTime);
		this.ramp(this.place, this.place, 0);
	}

	advance(ms: number): void {
		if (this.left <= 0) { return; }
		const seconds = ms / 1000;
		const next = this.to + (this.goal - this.to) * Math.min(1, seconds / this.left);
		this.left = Math.max(0, this.left - seconds);
		this.ramp(this.place, next, 0);
	}

	release(): void {
		if (this.left > 0) { this.ramp(this.to, this.goal, this.left); }
		this.left = 0;
	}

	fade(volume: number, seconds: number): void {
		const waits = this.table.held && seconds > 0;
		this.left = waits ? seconds : 0;
		if (waits) { this.goal = volume; } else { this.ramp(this.place, volume, seconds); }
		if (seconds > 0) { this.table.fade(this); }
	}

	private ramp(from: number, volume: number, seconds: number): void {
		const now = this.context.currentTime;
		this.from = from;
		this.to = volume;
		this.start = now;
		this.end = now + Math.max(seconds, SMOOTHED_S);
		this.node.gain.cancelScheduledValues(now).setValueAtTime(this.from, now).linearRampToValueAtTime(volume, this.end);
	}
}

export class Mixer {
	readonly context: BaseAudioContext;
	// The context again when it plays on a device, the one kind a stream can play in; null when it only renders.
	readonly output: AudioContext | null;
	private awake: boolean;
	private followers: ((awake: boolean) => void)[] = [];

	constructor(context: BaseAudioContext, output: AudioContext | null = null, awake: boolean = true) {
		this.context = context;
		this.output = output;
		this.awake = awake;
	}

	// A page is silent until its first tap and while it is hidden; a phone's sound, while the system holds it.
	heard(): boolean {
		const state = this.context.state;
		return state === "running" || (this.awake && state !== "interrupted");
	}

	wake(): void {
		this.awake = true;
		const output = this.output;
		if (output !== null && output.state !== "running") { settle(output.resume()); }
		this.tell();
	}

	sleep(): void {
		this.awake = false;
		const output = this.output;
		if (output !== null) { settle(output.suspend()); }
		this.tell();
	}

	private tell(): void {
		for (const follower of this.followers.slice()) { follower(this.awake); }
	}

	// Hears each tap too, inside its event: a page that refused to play an element is asked again there.
	follow(follower: (awake: boolean) => void): () => void {
		this.followers.push(follower);
		return (): void => { this.followers = this.followers.filter((other: (awake: boolean) => void): boolean => other !== follower); };
	}
}

async function settle(change: Promise<void>): Promise<void> {
	try { await change; } catch (e) { console.log(`the sound's output did not change: ${e.message}`); }
}

function openOutput(): AudioContext | null {
	try { return new AudioContext(); } catch (e) { console.log(`no sound: ${e.message}`); }
	return null;
}

when (server) {
	function openMixer(): Mixer | null { return null; }
} else when (js || emcc) {
	function openMixer(): Mixer | null {
		const output = openOutput();
		if (output === null) { return null; }
		const mixer = new Mixer(output, output, false);
		let slept = false;
		const tapped = watchPage((): void => { mixer.wake(); }, (hidden: boolean): void => {
			if (hidden) {
				slept = mixer.heard();
				if (slept) { mixer.sleep(); }
			} else if (slept) { mixer.wake(); }
		});
		if (tapped) { mixer.wake(); }
		return mixer;
	}
} else {
	function openMixer(): Mixer | null {
		const output = openOutput();
		return output === null ? null : new Mixer(output, output);
	}
}

let opened = false;
let mixer: Mixer | null = null;

export function sharedMixer(): Mixer | null {
	if (!opened) {
		opened = true;
		mixer = openMixer();
	}
	return mixer;
}

export function mixThrough(own: Mixer): void {
	opened = true;
	mixer = own;
}
