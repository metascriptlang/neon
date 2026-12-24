import { AudioContext, OfflineAudioContext } from "../../../ion/src/webAudio";
import { createAudioBus, createSound, createStreamingSound } from "../../src/api/sound";
import { Mixer, mixThrough } from "../../src/api/soundMixer";
import { createRoot } from "../../src/core/owner";
import { wav } from "./wavFile";

const RATE: number = 48000;

const HALF = wav(9600, (frame: int32): int32 => 16384);
const RISING = wav(9600, (frame: int32): int32 => frame * 3);

class Stage {
	context: OfflineAudioContext = new OfflineAudioContext(1, 9600, RATE);
	mixer: Mixer;

	constructor() {
		this.mixer = new Mixer(this.context);
		mixThrough(this.mixer);
	}

	async at(frame: int32, run: () => void): Promise<void> {
		await this.context.suspend(frame / RATE);
		run();
		await this.context.resume();
	}

	async heard(): Promise<Float32Array> { return (await this.context.startRendering()).getChannelData(0); }
}

function near(a: number, b: number): boolean { return Math.abs(a - b) < 0.0005; }

function refusal(run: () => void): string {
	try { run(); } catch (e) { return e.message; }
	return "";
}

test "plays of one sound add up, each at its own volume, under the sound's and the bus's" {
	const stage = new Stage();
	const effects = createAudioBus({ volume: 0.5 });
	const hit = createSound(HALF, { bus: effects, volume: 0.5 });
	await hit.loaded;
	hit.play();
	hit.play({ volume: 0.5 });
	const heard = await stage.heard();
	assert near(heard[4000], 0.5 * 0.5 * 0.5 * 1.5), `${heard[4000]}`;
}

test "a bus feeds another bus" {
	const stage = new Stage();
	const all = createAudioBus({ volume: 0.5 });
	const hit = createSound(HALF, { bus: createAudioBus({ volume: 0.5, bus: all }) });
	await hit.loaded;
	hit.play();
	const heard = await stage.heard();
	assert near(heard[4000], 0.125), `${heard[4000]}`;
}

test "past maxInstances the oldest play gives way" {
	const stage = new Stage();
	const hit = createSound(HALF, { maxInstances: 2 });
	await hit.loaded;
	hit.play({ volume: 0.1 });
	hit.play({ volume: 0.2 });
	hit.play({ volume: 0.4 });
	const heard = await stage.heard();
	assert near(heard[4000], 0.5 * 0.6), `${heard[4000]}`;
}

test "a play asked for before the file is there waits for it" {
	const stage = new Stage();
	const hit = createSound(HALF);
	hit.play();
	await hit.loaded;
	const heard = await stage.heard();
	assert near(heard[4000], 0.5), `${heard[4000]}`;
}

test "a volume reaches what plays over 10 ms, and a fade turns back from where it is" {
	const stage = new Stage();
	const music = createAudioBus();
	const track = createSound(HALF, { bus: music });
	await track.loaded;
	track.play();
	stage.at(1280, (): void => { music.setVolume(0.5); });
	stage.at(4096, (): void => { music.setVolume(0, { duration: 0.1 }); });
	stage.at(5376, (): void => { music.setVolume(1, { duration: 0.02 }); });
	const heard = await stage.heard();
	assert near(heard[1279], 0.5) && near(heard[1280 + 240], 0.375) && near(heard[1280 + 480], 0.25), `${heard[1279]} ${heard[1520]} ${heard[1760]}`;
	const turned = 0.25 * (1 - 1280 / 4800.0);
	assert near(heard[5376], turned), `${heard[5376]} for ${turned}`;
	assert near(heard[5376 + 480], (turned + 0.5) / 2) && near(heard[5376 + 960], 0.5), `${heard[5856]} ${heard[6336]}`;
	assert music.volume === 1;
}

test "a paused sound goes on from its place, at the rate it plays" {
	const stage = new Stage();
	const track = createSound(RISING);
	await track.loaded;
	track.play({ playbackRate: 2 });
	stage.at(1280, (): void => { track.pause(); });
	stage.at(2560, (): void => { track.resume(); });
	const heard = await stage.heard();
	const at = (frame: int32): number => frame * 3 / 32768.0;
	assert near(heard[1279], at(2558)) && heard[1280 + 128] === 0 && near(heard[2560 + 100], at(2560 + 200)), `${heard[1279]} ${heard[1408]} ${heard[2660]}`;
}

test "a sound stops, and a loop goes round until it does" {
	const stage = new Stage();
	const beat = createSound(wav(1000, (frame: int32): int32 => 16384), { loop: true });
	await beat.loaded;
	beat.play();
	stage.at(5120, (): void => { beat.stop(); });
	const heard = await stage.heard();
	assert near(heard[5000], 0.5) && heard[5120 + 128] === 0, `${heard[5000]} ${heard[5248]}`;
}

test "while nothing is heard a loop waits and a one-shot is dropped" {
	const stage = new Stage();
	const track = createSound(HALF, { loop: true, volume: 0.5 });
	const hit = createSound(HALF);
	await track.loaded;
	await hit.loaded;
	stage.mixer.sleep();
	hit.play();
	track.play();
	stage.mixer.wake();
	const heard = await stage.heard();
	assert near(heard[4000], 0.25), `${heard[4000]}`;
}

test "a sound made under a component ends with it" {
	const stage = new Stage();
	let end: () => void = (): void => {};
	const hit = createRoot((dispose: () => void) => {
		end = dispose;
		return createSound(HALF);
	});
	await hit.loaded;
	hit.play();
	stage.at(2560, (): void => { end(); hit.play(); });
	const heard = await stage.heard();
	assert near(heard[2500], 0.5) && heard[2560 + 128] === 0, `${heard[2500]} ${heard[2688]}`;
}

test "a file that cannot be played names itself, and playing it does nothing" {
	const stage = new Stage();
	const missing = createSound("no/such/hit.mp3");
	missing.play();
	let why = "";
	try { await missing.loaded; } catch (e) { why = e.message; }
	assert why.includes("no/such/hit.mp3"), why;
	missing.play();
	const broken = createSound("data:audio/wav;base64,AAAA");
	let whyBroken = "";
	try { await broken.loaded; } catch (e) { whyBroken = e.message; }
	assert whyBroken.includes("data:audio/wav"), whyBroken;
	const heard = await stage.heard();
	assert heard[4000] === 0;
}

test "a volume or a rate that makes no sound is refused by name" {
	const _stage = new Stage();
	const below = refusal((): void => { createAudioBus({ volume: -1 }); });
	assert below.includes("volume") && below.includes("-1"), below;
	const still = refusal((): void => { createSound(HALF).play({ playbackRate: 0 }); });
	assert still.includes("playbackRate") && still.includes("0"), still;
	const none = refusal((): void => { createSound(HALF, { maxInstances: 0 }); });
	assert none.includes("maxInstances"), none;
}

test "a streamed sound starts, and one that cannot be read or decoded says why by its name" {
	const output = new AudioContext();
	mixThrough(new Mixer(output, output));
	const music = createStreamingSound(HALF, { loop: true, volume: 0 });
	music.play();
	const started = await music.started();
	assert started === "", started;
	music.stop();
	const missing = createStreamingSound("no/such/battle.mp3");
	assert await missing.started() === "", "nothing is loaded before the first play";
	missing.play();
	const why = await missing.started();
	assert why.startsWith("no/such/battle.mp3: "), why;
	const broken = createStreamingSound("data:audio/wav;base64,AAAA");
	broken.play();
	const whyBroken = await broken.started();
	assert whyBroken.includes("no decoder"), whyBroken;
	music.dispose();
	await output.close();
}
