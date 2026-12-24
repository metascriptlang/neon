import {
	loadSound, unloadSound, playSound, pauseSound, stopSound, seekSound, setSoundVolume, setSoundMuted,
	setSoundLooping, setSoundRate, soundStatus,
	startRecording, pauseRecording, resumeRecording, stopRecording, closeRecording, recordingStatus,
} from "../../../../ion/src/audio";
import { tmpDir } from "std/os";
import { remove, writeFileBytes } from "std/fs";
import { decodeBase64 } from "std/core/encoding";
import {
	CaptureServices, PickReply, PickRequest, RecordingSetup, RecordingState, SoundSetup, SoundState,
	idleRecording, unloadedSound,
} from "../../api/captureServices";

const FILE_SCHEME = "file://";
const DATA_SCHEME = "data:";

export function pathOfUri(uri: string): Result<string, string> {
	if (uri.startsWith(FILE_SCHEME)) {
		const rest = uri.substring(FILE_SCHEME.length, uri.length);
		if (rest.indexOf("%") >= 0) {
			return Result.err("cannot decode the escapes in " + uri + " (no decodeURIComponent: .inbox/compiler/2026-10-15-decode-uri-component-missing.md)");
		}
		const drive = rest.length >= 3 && rest.substring(0, 1) === "/" && rest.substring(2, 3) === ":";
		return Result.ok(drive ? rest.substring(1, rest.length) : rest);
	}
	const colon = uri.indexOf(":");
	if (colon > 1 && uri.indexOf("/") > colon) {
		return Result.err("the desktop plays files only, not " + uri.substring(0, colon) + ": uris");
	}
	return Result.ok(uri);
}

// A player takes files, so a data: uri becomes one until its sound is unloaded.
function fileOfData(id: int32, uri: string): Result<string, string> {
	const comma = uri.indexOf(",");
	const header = comma < 0 ? "" : uri.substring(DATA_SCHEME.length, comma);
	if (!header.endsWith(";base64")) { return Result.err("only base64 data: uris are supported"); }
	const bytes = uri.substring(comma + 1, uri.length).decodeBase64();
	if (bytes.length === 0) { return Result.err("the data: uri is not valid base64"); }
	const path = temporaryPath("neon-sound", id, "." + header.substring(header.indexOf("/") + 1, header.indexOf(";")));
	const written = writeFileBytes(path, bytes);
	return written.ok ? Result.ok(path) : Result.err("cannot write the decoded audio: " + written.error.message);
}

function temporaryPath(name: string, id: int32, extension: string): string {
	const dir = tmpDir().split("\\").join("/");
	return (dir.endsWith("/") ? dir : dir + "/") + name + "-" + id.toString() + "-" + Math.floor(Date.now()).toString() + extension;
}

function fileUri(path: string): string {
	const slashed = path.split("\\").join("/");
	return FILE_SCHEME + (slashed.startsWith("/") ? "" : "/") + slashed;
}

class DesktopSound {
	id: int32;
	ion: int32;
	update: (state: SoundState) => void;
	every: number;
	timer: number = -1;

	written: string = "";

	constructor(id: int32, ion: int32, update: (state: SoundState) => void, every: number) {
		this.id = id;
		this.ion = ion;
		this.update = update;
		this.every = every;
	}

	// Ion answers `finished` once, so the read that sees it reports the end to the listener;
	// the state it returns carries didJustFinish false.
	state(error: string): SoundState {
		const read = soundStatus(this.ion);
		if (!read.ok) { return unloadedSound(read.error); }
		const s = read.value;
		const state: SoundState = {
			isLoaded: true,
			isPlaying: s.playing,
			isBuffering: false,
			positionMillis: s.positionMs,
			durationMillis: s.durationMs,
			didJustFinish: false,
			isLooping: s.looping,
			volume: s.volume,
			isMuted: s.muted,
			rate: s.rate,
			error,
		};
		if (s.finished) {
			this.stopTicking();
			this.update({ ...state, didJustFinish: true });
		}
		return state;
	}

	tick(): void {
		const state = this.state("");
		if (!state.isLoaded || !state.isPlaying) {
			this.stopTicking();
			return;
		}
		this.update(state);
	}

	stopTicking(): void {
		if (this.timer < 0) { return; }
		clearInterval(this.timer);
		this.timer = -1;
	}

	startTicking(): void {
		this.stopTicking();
		this.timer = setInterval((): void => { this.tick(); }, this.every);
	}
}

const sounds: DesktopSound[] = [];

function forget<T>(list: T[], item: T): void {
	const at = list.indexOf(item);
	if (at >= 0) { list.splice(at, 1); }
}

function findSound(id: int32): DesktopSound | null {
	for (const sound of sounds) {
		if (sound.id === id) { return sound; }
	}
	return null;
}

function setUp(ion: int32, setup: SoundSetup): Result<void, string> {
	try setSoundVolume(ion, setup.volume);
	try setSoundMuted(ion, setup.isMuted);
	try setSoundLooping(ion, setup.isLooping);
	try setSoundRate(ion, setup.rate);
	if (setup.positionMillis > 0) { try seekSound(ion, setup.positionMillis); }
	if (setup.shouldPlay) { try playSound(ion); }
	return Result.ok(null);
}

function removeWritten(path: string): void {
	if (path !== "") { const _removed = remove(path); }
}

async function soundLoad(id: int32, setup: SoundSetup, update: (state: SoundState) => void): Promise<SoundState> {
	const previous = findSound(id);
	if (previous !== null) { soundCommand(id, "unload", 0); }
	const inline = setup.uri.startsWith(DATA_SCHEME);
	const path = inline ? fileOfData(id, setup.uri) : pathOfUri(setup.uri);
	if (!path.ok) { return unloadedSound("Sound.loadAsync: " + path.error); }
	const written = inline ? path.value : "";
	const loaded = loadSound(path.value);
	if (!loaded.ok) {
		removeWritten(written);
		return unloadedSound("Sound.loadAsync: " + loaded.error);
	}
	const ready = setUp(loaded.value, setup);
	if (!ready.ok) {
		unloadSound(loaded.value);
		removeWritten(written);
		return unloadedSound("Sound.loadAsync: " + ready.error);
	}
	const sound = new DesktopSound(id, loaded.value, update, setup.progressUpdateIntervalMillis);
	sound.written = written;
	sounds.push(sound);
	if (setup.shouldPlay) { sound.startTicking(); }
	return sound.state("");
}

function act(sound: DesktopSound, command: string, value: number): Result<void, string> {
	const ion = sound.ion;
	if (command === "play") {
		try playSound(ion);
		sound.startTicking();
	} else if (command === "pause") {
		try pauseSound(ion);
		sound.stopTicking();
	} else if (command === "stop") {
		try stopSound(ion);
		sound.stopTicking();
	} else if (command === "seek") {
		try seekSound(ion, value);
	} else if (command === "volume") {
		try setSoundVolume(ion, value);
	} else if (command === "loop") {
		try setSoundLooping(ion, value === 1);
	} else if (command === "mute") {
		try setSoundMuted(ion, value === 1);
	} else if (command === "rate") {
		try setSoundRate(ion, value);
	} else if (command === "interval") {
		sound.every = value;
		if (sound.timer >= 0) { sound.startTicking(); }
	} else if (command !== "status") {
		throw new Error(`Sound: the desktop host has no command "${command}"`);
	}
	return Result.ok(null);
}

function soundCommand(id: int32, command: string, value: number): SoundState {
	const sound = findSound(id);
	if (sound === null) { return unloadedSound("Sound: no loaded sound " + id.toString()); }
	if (command === "unload") {
		sound.stopTicking();
		forget(sounds, sound);
		const unloaded = unloadSound(sound.ion);
		removeWritten(sound.written);
		return unloadedSound(unloaded.ok ? "" : unloaded.error);
	}
	const done = act(sound, command, value);
	return sound.state(done.ok ? "" : done.error);
}

async function audioMode(allowsRecording: boolean, playsInSilentMode: boolean): Promise<string> {
	return "";
}

async function pickMedia(request: PickRequest): Promise<PickReply> {
	return { canceled: false, assets: [], error: "ImagePicker: the desktop host has no media picker" };
}

const RECORDED_EXTENSION = ".wav";

class DesktopRecording {
	id: int32;
	path: string;
	setup: RecordingSetup;
	update: (state: RecordingState) => void;
	every: number;
	ion: int32 = -1;
	recording: boolean = false;
	done: boolean = false;
	durationMillis: number = 0;
	timer: number = -1;

	constructor(id: int32, path: string, setup: RecordingSetup, update: (state: RecordingState) => void) {
		this.id = id;
		this.path = path;
		this.setup = setup;
		this.update = update;
		this.every = setup.progressUpdateIntervalMillis;
	}

	state(error: string): RecordingState {
		if (this.ion >= 0 && !this.done) {
			const read = recordingStatus(this.ion);
			if (!read.ok) { return idleRecording(read.error); }
			this.recording = read.value.recording;
			this.durationMillis = read.value.durationMs;
		}
		return {
			canRecord: !this.done,
			isRecording: this.recording,
			isDoneRecording: this.done,
			durationMillis: this.durationMillis,
			uri: fileUri(this.path),
			error,
		};
	}

	stopTicking(): void {
		if (this.timer < 0) { return; }
		clearInterval(this.timer);
		this.timer = -1;
	}

	startTicking(): void {
		this.stopTicking();
		this.timer = setInterval((): void => { this.update(this.state("")); }, this.every);
	}
}

const recordings: DesktopRecording[] = [];

function findRecording(id: int32): DesktopRecording | null {
	for (const recording of recordings) {
		if (recording.id === id) { return recording; }
	}
	return null;
}

async function recordingPrepare(id: int32, setup: RecordingSetup, update: (state: RecordingState) => void): Promise<RecordingState> {
	if (setup.extension !== RECORDED_EXTENSION) {
		return idleRecording(`Recording: the desktop records ${RECORDED_EXTENSION} only, not ${setup.extension}; pass extension: "${RECORDED_EXTENSION}"`);
	}
	if (findRecording(id) !== null) { return idleRecording("Recording: recording " + id.toString() + " is already prepared"); }
	const path = temporaryPath("neon-recording", id, RECORDED_EXTENSION);
	const recording = new DesktopRecording(id, path, setup, update);
	recordings.push(recording);
	return recording.state("");
}

function record(recording: DesktopRecording, command: string, value: number): Result<void, string> {
	if (command === "start") {
		if (recording.ion < 0) {
			recording.ion = try startRecording(recording.path, recording.setup.sampleRate as int32, recording.setup.numberOfChannels as int32);
		} else {
			try resumeRecording(recording.ion);
		}
		recording.startTicking();
	} else if (command === "pause") {
		if (recording.ion >= 0) { try pauseRecording(recording.ion); }
		recording.stopTicking();
	} else if (command === "stop") {
		recording.stopTicking();
		if (recording.ion >= 0) {
			try stopRecording(recording.ion);
			recording.state("");
			recording.done = true;
			recording.recording = false;
			try closeRecording(recording.ion);
		} else {
			recording.done = true;
		}
		forget(recordings, recording);
	} else if (command === "interval") {
		recording.every = value;
		if (recording.timer >= 0) { recording.startTicking(); }
	} else if (command !== "status") {
		throw new Error(`Recording: the desktop host has no command "${command}"`);
	}
	return Result.ok(null);
}

async function recordingCommand(id: int32, command: string, value: number): Promise<RecordingState> {
	const recording = findRecording(id);
	if (recording === null) { return idleRecording("Recording: no prepared recording " + id.toString()); }
	const done = record(recording, command, value);
	if (!done.ok) { return { ...recording.state(""), error: done.error }; }
	return recording.state("");
}

export const ionCaptureServices: CaptureServices = {
	pickMedia,
	soundLoad,
	soundCommand,
	audioMode,
	recordingPrepare,
	recordingCommand,
};
