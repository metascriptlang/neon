import {
	CaptureServices, PickReply, PickRequest, RecordingSetup, RecordingState, SoundSetup, SoundState, idleRecording, unloadedSound,
} from "../../api/captureServices";
import { STATE_NUMBERS, numbersOfSetup, stateOfNumbers } from "./soundWire";

extern function uiLoadAudio(path: string, setup: number[]): int32 from "ui.loadAudio";
extern function uiAudioCommand(sound: int32, command: string, value: number): number[] from "ui.audioCommand";
extern function uiAudioUpdates(sound: int32): number[] from "ui.audioUpdates";
extern function uiAudioMode(playsInSilentMode: boolean): void from "ui.audioMode";
extern function uiSoundLoaded(sound: int32): boolean from "ui.soundLoaded";
extern function uiSoundError(sound: int32): string from "ui.soundError";
extern function uiCloseSound(key: int32): void from "ui.closeSound";

const LISTEN_EVERY_MS = 16;
const NO_MICROPHONE = "Recording: an app running as a guest has no microphone";

class GuestAudio {
	readonly key: int32;
	private update: (state: SoundState) => void;
	private wanted: boolean;
	private listening: boolean = false;

	constructor(key: int32, wanted: boolean, update: (state: SoundState) => void) {
		this.key = key;
		this.wanted = wanted;
		this.update = update;
	}

	want(playing: boolean): void {
		this.wanted = playing;
		if (playing && !this.listening) { this.listen(); }
	}

	take(): void {
		const sent = uiAudioUpdates(this.key);
		for (let at = 0; at < sent.length; at += STATE_NUMBERS) {
			const state = stateOfNumbers(sent, at, uiSoundError(this.key));
			if (!state.isLoaded || (state.didJustFinish && !state.isLooping)) { this.wanted = false; }
			this.update(state);
		}
	}

	private async listen(): Promise<void> {
		this.listening = true;
		while (this.wanted) {
			await wait();
			this.take();
		}
		this.listening = false;
	}
}

function wait(): Promise<void> {
	return new Promise<void>((resolve): void => { setTimeout((): void => { resolve(); }, LISTEN_EVERY_MS); });
}

const sounds: Map<int32, GuestAudio> = new Map<int32, GuestAudio>();

async function soundLoad(id: int32, setup: SoundSetup, update: (state: SoundState) => void): Promise<SoundState> {
	const key = uiLoadAudio(setup.uri, numbersOfSetup(setup));
	while (!uiSoundLoaded(key)) { await wait(); }
	const error = uiSoundError(key);
	if (error !== "") {
		uiCloseSound(key);
		return unloadedSound(error);
	}
	const sound = new GuestAudio(key, false, update);
	sounds.set(id, sound);
	const state = stateOfNumbers(uiAudioCommand(key, "status", 0), 0, "");
	sound.want(setup.shouldPlay);
	return state;
}

function soundCommand(id: int32, command: string, value: number): SoundState {
	const sound = sounds.get(id);
	if (sound === undefined) { return unloadedSound("Sound: no loaded sound " + id.toString()); }
	if (command === "unload") {
		sound.want(false);
		sounds.delete(id);
		uiCloseSound(sound.key);
		return unloadedSound("");
	}
	sound.take();
	const sent = uiAudioCommand(sound.key, command, value);
	const state = stateOfNumbers(sent, 0, uiSoundError(sound.key));
	if (command === "play") { sound.want(true); }
	if (command === "pause" || command === "stop") { sound.want(false); }
	return state;
}

// The host plays for a guest through the service it plays its own sounds with. What would record or read the person's
// photos stays refused: a guest is someone else's code.
export const guestCaptureServices: CaptureServices = {
	soundLoad,
	soundCommand,
	audioMode: async (allowsRecording: boolean, playsInSilentMode: boolean): Promise<string> => {
		if (allowsRecording) { return NO_MICROPHONE; }
		uiAudioMode(playsInSilentMode);
		return "";
	},
	pickMedia: async (request: PickRequest): Promise<PickReply> =>
		({ canceled: false, assets: [], error: "ImagePicker: an app running as a guest has no camera or photo library" }),
	recordingPrepare: async (id: int32, setup: RecordingSetup, update: (state: RecordingState) => void): Promise<RecordingState> =>
		idleRecording(NO_MICROPHONE),
	recordingCommand: async (id: int32, command: string, value: number): Promise<RecordingState> => idleRecording(NO_MICROPHONE),
};
