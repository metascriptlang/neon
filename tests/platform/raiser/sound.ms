import { Audio, AVPlaybackStatus, Sound } from "../../../src/api/audio";
import { AudioBus, StaticSound, createAudioBus, createSound, createStreamingSound } from "../../../src/api/sound";
import { soundsLoading } from "../../../src/platform/raiser/soundLoads";

export { raiserDispatch, raiserDispose, raiserFrame } from "../../../src/platform/raiser/guest";

const music: AudioBus = createAudioBus({ volume: 0.5 });
let track: StaticSound | null = null;
let said: string = "";

async function tell(sound: StaticSound): Promise<void> {
	try {
		await sound.loaded;
		said = "loaded";
	} catch (e) { said = e.message; }
}

export function open(path: string): void {
	said = "";
	track?.dispose();
	const sound = createSound(path, { bus: music, loop: true });
	track = sound;
	tell(sound);
}

export function heardOf(): string { return said; }

export function play(volume: number): void { track?.play({ volume }); }

export function stream(path: string): void { createStreamingSound(path, { bus: music, loop: true }).play(); }

let shot: StaticSound | null = null;

export function openShot(path: string): void {
	const sound = createSound(path, { volume: 0.5, maxInstances: 2 });
	shot = sound;
	tell(sound);
}

export function shoot(volume: number): void { shot?.play({ volume }); }

export function pauseShot(): void { shot?.pause(); }

export function resumeShot(): void { shot?.resume(); }

export function loadingNow(): string { return soundsLoading().toString(); }

export function markAt(ms: number): void { setTimeout((): void => { states.push(`timer ${ms}`); }, ms); }

export function fade(volume: number): void { music.setVolume(volume); }

export function refused(): string {
	try { createAudioBus({ volume: -1 }); } catch (e) { return e.message; }
	return "";
}

let clip: Sound | null = null;
const states: string[] = [];

async function load(path: string): Promise<void> {
	try {
		const made = await Audio.Sound.createAsync({ uri: path }, { shouldPlay: true, volume: 0.5, progressUpdateIntervalMillis: 100 },
			(now: AVPlaybackStatus): void => {
				states.push(now.didJustFinish ? `finished ${now.durationMillis}` : `${now.isPlaying ? "playing" : "still"} ${now.positionMillis}`);
			});
		clip = made.sound;
	} catch (e) { states.push(e.message); }
}

async function pause(): Promise<void> {
	const playing = clip;
	if (playing !== null) { await playing.pauseAsync(); }
}

async function allowRecording(): Promise<void> {
	try { await Audio.setAudioModeAsync({ allowsRecordingIOS: true }); } catch (e) { states.push(e.message); }
}

export function loadClip(path: string): void { load(path); }

export function pauseClip(): void { pause(); }

export function record(): void { allowRecording(); }

export function clipStates(): string { return states.join(" | "); }
