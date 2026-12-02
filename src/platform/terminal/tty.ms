export interface TerminalSize {
	columns: int32;
	rows: int32;
}

export interface TerminalSurface {
	size: () => TerminalSize;
	write: (chunk: string) => void;
	attach: (restore: string, resized: () => void) => (() => void);
	readInput: (onBytes: (bytes: int32[]) => void) => (() => void);
	interrupt: () => void;
	crash: (message: string) => never;
}

const DEFAULT_COLUMNS: int32 = 80;
const DEFAULT_ROWS: int32 = 24;
const EXIT_UNHANDLED_ERROR: int32 = 1;
const RESIZE_READ_BYTES: int32 = 64;
const ATTACH_ALREADY_TAKEN: int32 = -2;
const INPUT_NOT_THE_TERMINAL: int32 = -1;
const INPUT_READ_BYTES: int32 = 4096;

when (js) {
	export function ttySurface(): TerminalSurface {
		throw new Error("terminal: the terminal runtime needs a native terminal, and this is the JS backend");
	}
} else {
	when (windows) {
		export function ttySurface(): TerminalSurface {
			throw new Error("terminal: the Windows console is not wired yet");
		}
	} else {
		import {
			neonTtyAttach, neonTtyColumns, neonTtyDetach, neonTtyInputFd, neonTtyInputStart, neonTtyInputStop,
			neonTtyInterrupt, neonTtyIsTerminal, neonTtyResizeFd, neonTtyRows,
		} from "./tty.h";
		import { close, recvAsync } from "std/net";
		import { writeStderr, writeStdout } from "std/io";
		import { exit } from "std/process";

		async function watchResize(fd: int32, resized: () => void): Promise<void> {
			while (true) {
				const signalled = await recvAsync(fd, RESIZE_READ_BYTES);
				if (signalled.length === 0) { break; }
				resized();
			}
			close(fd);
		}

		async function watchInput(fd: int32, onBytes: (bytes: int32[]) => void): Promise<void> {
			while (true) {
				const chunk = await recvAsync(fd, INPUT_READ_BYTES);
				if (chunk.length === 0) { break; }
				const bytes: int32[] = [];
				for (let i = 0; i < chunk.length; i += 1) { bytes.push(chunk[i] as int32); }
				onBytes(bytes);
			}
			close(fd);
		}

		export function ttySurface(): TerminalSurface {
			if (neonTtyIsTerminal() === 0) {
				throw new Error("terminal: standard output is not a terminal");
			}
			return {
				size: (): TerminalSize => {
					const columns = neonTtyColumns();
					const rows = neonTtyRows();
					return {
						columns: columns > 0 ? columns : DEFAULT_COLUMNS,
						rows: rows > 0 ? rows : DEFAULT_ROWS,
					};
				},
				write: (chunk: string): void => { writeStdout(chunk); },
				attach: (restore: string, resized: () => void): (() => void) => {
					const taken = neonTtyAttach(restore);
					if (taken === ATTACH_ALREADY_TAKEN) {
						throw new Error("terminal: another terminal app already runs in this process");
					}
					if (taken !== 0) {
						throw new Error(`terminal: could not take the terminal, code ${taken}`);
					}
					watchResize(neonTtyResizeFd(), resized);
					return (): void => { neonTtyDetach(); };
				},
				readInput: (onBytes: (bytes: int32[]) => void): (() => void) => {
					const started = neonTtyInputStart();
					if (started === INPUT_NOT_THE_TERMINAL) {
						throw new Error("terminal: standard input is not the terminal; pass input: false to run without keys");
					}
					if (started !== 0) {
						throw new Error(`terminal: could not read the keyboard, code ${started}`);
					}
					watchInput(neonTtyInputFd(), onBytes);
					return (): void => { neonTtyInputStop(); };
				},
				interrupt: (): void => { neonTtyInterrupt(); },
				crash: (message: string): never => {
					writeStderr("terminal: unhandled error: " + message + "\n");
					return exit(EXIT_UNHANDLED_ERROR);
				},
			};
		}
	}
}
