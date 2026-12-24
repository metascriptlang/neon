import { AudioBus, StaticSound, createAudioBus, createSound, createStreamingSound } from "../../../src/api/sound";

export { raiserDispatch, raiserDispose } from "../../../src/platform/raiser/guest";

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

export function fade(volume: number): void { music.setVolume(volume); }

export function refused(): string {
	try { createAudioBus({ volume: -1 }); } catch (e) { return e.message; }
	return "";
}
