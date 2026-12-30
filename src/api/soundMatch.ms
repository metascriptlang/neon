// Where in a decoded track the last thing heard of it stands, by normalized cross-correlation around a guess, as
// gapless.js finds it (src/utils/alignment.ts @1eb8d82). Its coarse search at 6 kHz takes a held note's periods for one
// another, and the guess here is near enough to look at every frame.
import { AnalyserNode, AudioBuffer, AudioBufferSourceNode, BaseAudioContext } from "../../../ion/src/webAudio";

const RAMP_FRAMES: int32 = 32768;
const RAMP_HEARD: int32 = 32;
// A start asked for at once comes late, and the count would be off for good.
const AHEAD_S = 0.05;

// Which frame of a context a read of an AnalyserNode ends at. `currentTime` is a block of 128 frames away from it when the
// read falls between the browser's two updates, so a silent ramp counts the frames as well (gapless.js
// src/utils/frameClock.ts @1eb8d82).
export class FrameClock {
	private context: BaseAudioContext;
	private source: AudioBufferSourceNode;
	private heard: AnalyserNode;
	private from: number;

	constructor(context: BaseAudioContext) {
		this.context = context;
		const ramp = context.createBuffer(1, RAMP_FRAMES, context.sampleRate);
		const data = ramp.getChannelData(0);
		for (let i: int32 = 0; i < RAMP_FRAMES; i++) { data[i] = i as float32; }
		this.source = context.createBufferSource();
		this.source.buffer = ramp;
		this.source.loop = true;
		this.heard = context.createAnalyser();
		this.heard.fftSize = RAMP_HEARD;
		this.source.connect(this.heard);
		this.from = Math.ceil((context.currentTime + AHEAD_S) * context.sampleRate) / context.sampleRate;
		this.source.start(this.from);
	}

	private newest(): number {
		const last = new Float32Array(RAMP_HEARD);
		this.heard.getFloatTimeDomainData(last);
		return last[RAMP_HEARD - 1];
	}

	// Runs `read`, and gives the context's time where what it read ends; null when the two were not of one moment.
	timed(read: () => void): number | null {
		const rate = this.context.sampleRate;
		const before = this.newest();
		const now = this.context.currentTime;
		read();
		const counted = Math.round((now - this.from) * rate) - 1;
		return before === this.newest() && counted >= RAMP_HEARD && counted % RAMP_FRAMES === Math.round(before) ? now : null;
	}

	stop(): void { this.source.stop(); }
}

const RADIUS_S = 0.04;
const TAIL_S = 0.05;
const STEP: int32 = 8;
// About -60 dBFS: nothing is heard to match by.
const SILENT = 0.001;
const ALIKE = 0.9;

function mono(track: AudioBuffer, from: int32, count: int32): number[] {
	const channels = track.numberOfChannels;
	const out: number[] = [];
	for (let i: int32 = 0; i < count; i++) { out.push(0); }
	for (let c: int32 = 0; c < channels; c++) {
		const data = track.getChannelData(c);
		for (let i: int32 = 0; i < count; i++) { out[i] += data[from + i] / channels; }
	}
	return out;
}

function energy(x: number[], from: int32): number {
	let sum: number = 0;
	for (let i = from; i < x.length; i += STEP) { sum += x[i] * x[i]; }
	return sum;
}

// How alike `x` from `from` on is with `y` when its start is laid at `lag`: 1 is the same wave.
function likeness(x: number[], from: int32, ofX: number, y: number[], lag: int32): number {
	let dot: number = 0;
	let ofY: number = 0;
	for (let i = from; i < x.length; i += STEP) {
		const v = y[lag + i];
		dot += x[i] * v;
		ofY += v * v;
	}
	return ofX > 0 && ofY > 0 ? dot / Math.sqrt(ofX * ofY) : 0;
}

// The frame of `track` that `heard` starts at, or null when it is silent or like nothing around `guess`.
export function placeOf(heard: number[], track: AudioBuffer, guess: int32): int32 | null {
	const n = heard.length as int32;
	const radius = Math.round(RADIUS_S * track.sampleRate) as int32;
	const low = Math.max(0, guess - radius) as int32;
	const high = Math.min(track.length, guess + radius + n) as int32;
	const ofHeard = energy(heard, 0);
	if (high - low < n || Math.sqrt(ofHeard * STEP / n) < SILENT) { return null; }
	const near = mono(track, low, high - low);
	let place: int32 = 0;
	let likest: number = 0;
	for (let lag: int32 = 0; lag + n <= near.length; lag++) {
		const score = likeness(heard, 0, ofHeard, near, lag);
		if (score > likest) {
			likest = score;
			place = lag;
		}
	}
	// A stall near the end would shift the place, and the whole hardly shows it.
	const tail = Math.max(0, n - Math.round(TAIL_S * track.sampleRate)) as int32;
	if (likest < ALIKE || likeness(heard, tail, energy(heard, tail), near, place) < ALIKE) { return null; }
	return low + place;
}
