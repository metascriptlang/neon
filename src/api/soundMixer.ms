import { AudioContext, BaseAudioContext, GainNode } from "../../../ion/src/webAudio";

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

export class Volume {
	readonly node: GainNode;
	private context: BaseAudioContext;
	private from: number;
	private to: number;
	private start: number = 0;
	private end: number = 0;
	// The seconds of the fade still to come while a held clock drives it, or null while the output's time does.
	private left: number | null = null;

	constructor(context: BaseAudioContext, volume: number) {
		this.context = context;
		this.node = context.createGain();
		this.node.gain.value = volume;
		this.from = volume;
		this.to = volume;
	}

	private at(time: number): number {
		if (time >= this.end) { return this.to; }
		return this.from + (this.to - this.from) * (time - this.start) / (this.end - this.start);
	}

	hold(): void {
		const now = this.context.currentTime;
		this.from = this.at(now);
		this.left = Math.max(0, this.end - now);
	}

	advance(seconds: number): void {
		const left = this.left ?? 0;
		if (left > 0) { this.from += (this.to - this.from) * Math.min(1, seconds / left); }
		this.left = Math.max(0, left - seconds);
	}

	release(): void {
		const left = this.left;
		this.left = null;
		if (left !== null) { this.ramp(this.from, this.to, left); }
	}

	fade(volume: number, seconds: number): void {
		if (this.left !== null) {
			this.to = volume;
			this.left = seconds;
			if (seconds <= 0) { this.from = volume; }
			return;
		}
		this.ramp(this.at(this.context.currentTime), volume, seconds);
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
