import { SoundSetup, SoundState } from "../../api/captureServices";

export const STATE_NUMBERS = 10;

export function numbersOfSetup(setup: SoundSetup): number[] {
	return [
		setup.shouldPlay ? 1 : 0, setup.volume, setup.isLooping ? 1 : 0, setup.isMuted ? 1 : 0, setup.positionMillis, setup.rate,
		setup.progressUpdateIntervalMillis,
	];
}

export function setupOfNumbers(uri: string, sent: number[]): SoundSetup {
	return {
		uri, shouldPlay: sent[0] === 1, volume: sent[1], isLooping: sent[2] === 1, isMuted: sent[3] === 1, positionMillis: sent[4],
		rate: sent[5], progressUpdateIntervalMillis: sent[6],
	};
}

export function numbersOfState(state: SoundState): number[] {
	return [
		state.isLoaded ? 1 : 0, state.isPlaying ? 1 : 0, state.isBuffering ? 1 : 0, state.positionMillis, state.durationMillis,
		state.didJustFinish ? 1 : 0, state.isLooping ? 1 : 0, state.volume, state.isMuted ? 1 : 0, state.rate,
	];
}

export function stateOfNumbers(sent: number[], at: number, error: string): SoundState {
	return {
		isLoaded: sent[at] === 1, isPlaying: sent[at + 1] === 1, isBuffering: sent[at + 2] === 1, positionMillis: sent[at + 3],
		durationMillis: sent[at + 4], didJustFinish: sent[at + 5] === 1, isLooping: sent[at + 6] === 1, volume: sent[at + 7],
		isMuted: sent[at + 8] === 1, rate: sent[at + 9], error,
	};
}
