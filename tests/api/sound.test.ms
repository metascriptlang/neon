import { AudioContext, OfflineAudioContext } from "../../../ion/src/webAudio";
import { advanceNativeClock, holdNativeClock, releaseNativeClock } from "../../src/animation/nativeClock";
import { createAudioBus, createSound, createStreamingSound } from "../../src/api/sound";
import { Mixer, Volume, mixThrough } from "../../src/api/soundMixer";
import { SoundVoice, appSounds } from "../../src/api/soundTable";
import { createRoot } from "../../src/core/owner";
import { wav, wavBytes } from "./wavFile";
import { Buffer } from "std/core/buffer";
import { sleepAsync } from "std/core/promise";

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

function risen(frame: number): number { return frame * 3 / 32768; }

// The plays listed since `first`, their times counted from `from`: "sounding 0-200".
function listed(first: int32, from: number): string {
	return appSounds.list().filter((v: SoundVoice): boolean => v.id > first).map((v: SoundVoice): string => {
		const end = v.endMs;
		return `${v.state}${v.endedBy === null ? "" : ` by ${v.endedBy}`} ${Math.round(v.startMs - from)}-${end === null ? "" : Math.round(end - from)}`;
	}).join(", ");
}

function lastId(): int32 {
	const voices = appSounds.list();
	return voices.length === 0 ? 0 : voices[voices.length - 1].id;
}

test "a held native clock silences an effect in its place, an advance moves it, and a release goes on from there" {
	const stage = new Stage();
	const hit = createSound(RISING);
	await hit.loaded;
	hit.play();
	stage.at(2560, (): void => { holdNativeClock(0); });
	stage.at(5120, (): void => { advanceNativeClock(performance.now() + 1280 / RATE * 1000); releaseNativeClock(); });
	const heard = await stage.heard();
	assert near(heard[2500], risen(2500)) && heard[2560 + 200] === 0 && heard[5000] === 0, `${heard[2500]} ${heard[2760]} ${heard[5000]}`;
	assert near(heard[5120 + 640], risen(3840 + 640)), `${heard[5760]} is not ${risen(4480)}`;
}

test "under a held clock a loop goes round, a play started then runs with the clock, and what the app paused stays so" {
	const stage = new Stage();
	const loop = createSound(RISING, { loop: true });
	const late = createSound(HALF);
	const still = createSound(HALF);
	await loop.loaded; await late.loaded; await still.loaded;
	loop.play();
	still.play();
	still.pause();
	holdNativeClock(0);
	late.play();
	advanceNativeClock(performance.now() + 250);
	releaseNativeClock();
	const heard = await stage.heard();
	assert near(heard[640], risen(2400 + 640)), `50 ms into the loop of 200 after 250, the one-shot over, the paused one silent: ${heard[640]}`;
}

test "an effect ends at its own time inside an advance, before a timer due later, and one a timer starts does too" {
	const _stage = new Stage();
	const hit = createSound(HALF);
	await hit.loaded;
	const first = lastId();
	holdNativeClock(0);
	const from = performance.now();
	hit.play();
	advanceNativeClock(from + 199);
	assert listed(first, from) === "sounding 0-200", listed(first, from);
	const seen: string[] = [];
	setTimeout((): void => { seen.push(listed(first, from)); hit.play({ playbackRate: 2 }); }, 51);
	advanceNativeClock(from + 500);
	releaseNativeClock();
	assert seen.join(",") === "ended by end 0-200", seen.join(",");
	assert listed(first, from) === "ended by end 0-200, ended by end 250-350", listed(first, from);
}

test "a file on its way is counted until it is there, and its play waits" {
	const _stage = new Stage();
	const first = lastId();
	const hit = createSound(HALF);
	hit.play();
	const before = appSounds.loading;
	const waiting = listed(first, 0).startsWith("waiting");
	await hit.loaded;
	assert before === 1 && waiting && appSounds.loading === 0, `${before} ${waiting} ${appSounds.loading}`;
	hit.dispose();
	assert appSounds.list().filter((v: SoundVoice): boolean => v.id > first)[0].endedBy === "closed";
}

test "a fade under a held clock goes as far as the clock does" {
	const stage = new Stage();
	const hit = createSound(HALF, { loop: true });
	await hit.loaded;
	hit.play();
	appSounds.hold();
	hit.setVolume(0, { duration: 0.2 });
	appSounds.advance(100);
	appSounds.release();
	const heard = await stage.heard();
	assert near(heard[0], 0.25) && Math.abs(heard[2400] - 0.125) < 0.002 && near(heard[4900], 0), `half gone at the release, the rest over the 100 ms left: ${heard[0]} ${heard[2400]} ${heard[4900]}`;
}

test "a player heard through a bus under a held clock hears its volume at once, and its fade as far as the clock went" {
	const stage = new Stage();
	const music = createAudioBus();
	const player = stage.context.createBufferSource();
	player.buffer = await stage.context.decodeAudioData(Buffer.from(wavBytes(9600, (frame: int32): int32 => 16384)).buffer);
	player.connect((music.input() as Volume).node);
	player.start(0, 0);
	stage.at(1280, (): void => { appSounds.hold(); music.setVolume(0.5); });
	stage.at(2560, (): void => { music.setVolume(0, { duration: 0.2 }); });
	stage.at(5120, (): void => { appSounds.advance(100); });
	stage.at(7680, (): void => { appSounds.advance(100); appSounds.release(); });
	const heard = await stage.heard();
	assert near(heard[1200], 0.5) && near(heard[2500], 0.25) && near(heard[5000], 0.25), `${heard[1200]} ${heard[2500]} ${heard[5000]}`;
	assert near(heard[7600], 0.125) && near(heard[9500], 0), `${heard[7600]} ${heard[9500]}`;
}

test "a streamed sound is a player: it plays on under a held clock and an advance does not move it" {
	const output = new AudioContext();
	mixThrough(new Mixer(output, output));
	const first = lastId();
	appSounds.hold();
	const music = createStreamingSound(HALF, { volume: 0 });
	music.play();
	const started = await music.started();
	assert started === "", started;
	const from = performance.now();
	appSounds.advance(5000);
	const playing = appSounds.list().filter((v: SoundVoice): boolean => v.id > first)[0];
	assert playing.state === "sounding" && playing.endMs === null, `${playing.state} ${playing.endMs}`;
	for (let turn = 0; turn < 400 && appSounds.list().some((v: SoundVoice): boolean => v.id > first && v.state === "sounding"); turn++) { await sleepAsync(5); }
	const ended = appSounds.list().filter((v: SoundVoice): boolean => v.id > first)[0];
	assert ended.endedBy === "end" && performance.now() - from > 100, `ended by ${ended.endedBy} after ${performance.now() - from} ms of the 200 it lasts`;
	music.play();
	music.dispose();
	const broken = createStreamingSound("data:audio/wav;base64,AAAA");
	broken.play();
	const why = await broken.started();
	appSounds.release();
	const plays = appSounds.list().filter((v: SoundVoice): boolean => v.id > first);
	assert plays.map((v: SoundVoice): string => v.endedBy ?? "").join(",") === "end,closed,error", plays.map((v: SoundVoice): string => v.endedBy ?? "").join(",");
	assert why.includes("no decoder") && (plays[2].error as string).includes("no decoder") && plays[2].path === "data:audio/wav;base64,…", `${why} ${plays[2].path}`;
	await output.close();
}
