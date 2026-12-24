import { Buffer, toBase64 } from "std/core/buffer";

// A mono 16-bit wav file at 48 kHz.
export function wavBytes(frames: int32, value: (frame: int32) => int32): Buffer {
	const file = Buffer.alloc(44 + frames * 2);
	const put = (at: int32, bytes: int32, n: int32): void => {
		for (let i: int32 = 0; i < bytes; i++) { file[at + i] = ((n >> (i * 8)) & 255) as uint8; }
	};
	const name = (at: int32, text: string): void => {
		for (let i: int32 = 0; i < 4; i++) { file[at + i] = text.charCodeAt(i) as uint8; }
	};
	name(0, "RIFF"); put(4, 4, 36 + frames * 2); name(8, "WAVE"); name(12, "fmt ");
	put(16, 4, 16); put(20, 2, 1); put(22, 2, 1); put(24, 4, 48000); put(28, 4, 96000); put(32, 2, 2); put(34, 2, 16);
	name(36, "data"); put(40, 4, frames * 2);
	for (let i: int32 = 0; i < frames; i++) { put(44 + i * 2, 2, value(i)); }
	return file;
}

export function wav(frames: int32, value: (frame: int32) => int32): string {
	return `data:audio/wav;base64,${wavBytes(frames, value).toBase64()}`;
}
