import { NeonNode } from "../../render/node";
import { render } from "../../render/host";
import { HostNode } from "../../render/hostTypes";
import { FrameDriver, framePending, requestFrame, setFrameDriver, wallClockWake } from "../../animation/frame";
import { terminalHost } from "./host";
import { InputRouter } from "./input";
import { KeyDecoder, TerminalInput } from "./keys";
import { hitTest, paintTree } from "./paint";
import { ENTER, ENTER_INPUT, RESTORE, RESTORE_INPUT, ScreenDiff } from "./screen";
import { TerminalSurface, ttySurface } from "./tty";
import { TerminalNode, createTerminalNode } from "./types";

export interface TerminalClock {
	now: () => number;
	wakeAt: (time: number, wake: () => void) => (() => void);
}

export interface TerminalOptions {
	surface?: TerminalSurface;
	clock?: TerminalClock;
	frameMs?: number;
	input?: boolean;
}

export interface TerminalRun {
	present: () => void;
	stop: () => void;
}

// A terminal has no refresh rate to read, so it is capped at 60 frames a second.
const TERMINAL_FRAME_MS = 1000.0 / 60.0;
const NEOVIM_TTIMEOUTLEN_MS = 50;

function wallClock(): TerminalClock {
	return { now: (): number => performance.now(), wakeAt: wallClockWake };
}

export function runTerminal(app: NeonNode, options: TerminalOptions = {}): TerminalRun {
	const frameMs = options.frameMs ?? TERMINAL_FRAME_MS;
	if (!(frameMs > 0)) {
		throw new Error(`runTerminal: frameMs must be above zero, got ${frameMs}`);
	}
	if (framePending()) {
		throw new Error("runTerminal: a frame was requested before the terminal took the frame clock; start the app's motion inside it");
	}
	const surface = options.surface ?? ttySurface();
	const clock = options.clock ?? wallClock();
	const withInput = options.input !== false;
	const enter = withInput ? ENTER_INPUT : ENTER;
	const restore = withInput ? RESTORE_INPUT : RESTORE;
	const root = createTerminalNode("box");
	const screen = new ScreenDiff();
	const decoder = new KeyDecoder();
	let live = true;
	let owed = true;
	let requested = false;
	let inFrame = false;
	let lastFrame = -Infinity;
	let paintedColumns: int32 = 0;
	let lastPresent = -Infinity;
	let presentWake: (() => void) | null = null;
	let frameWake: (() => void) | null = null;
	let unmount: (() => void) | null = null;
	let detach: (() => void) | null = null;
	let stopInput: (() => void) | null = null;
	let escapeWake: (() => void) | null = null;

	const invalidate = (): void => {
		owed = true;
		if (live && !inFrame && !requested) {
			requested = true;
			requestFrame((time: number): void => { requested = false; });
		}
	};

	const router = new InputRouter(root, invalidate, (): void => { surface.interrupt(); }, clock.now);
	router.hit = (x: int32, y: int32): TerminalNode | null => hitTest(root, paintedColumns, x, y);

	const presentNow = (): void => {
		owed = false;
		const size = surface.size();
		const startedAt = clock.now();
		const chunk = screen.draw(paintTree(root, size.columns), size.columns, size.rows);
		paintedColumns = size.columns;
		if (chunk !== "") {
			surface.write(chunk);
			lastPresent = startedAt;
		}
	};

	const cancelPresent = (): void => {
		const cancel = presentWake;
		presentWake = null;
		if (cancel !== null) { cancel(); }
	};

	const shutdown = (): void => {
		if (!live) { return; }
		live = false;
		try {
			if (unmount !== null) { unmount(); }
		} finally {
			const cancel = frameWake;
			frameWake = null;
			if (cancel !== null) { cancel(); }
			cancelPresent();
			const cancelEscape = escapeWake;
			escapeWake = null;
			if (cancelEscape !== null) { cancelEscape(); }
			setFrameDriver(null);
			try {
				if (stopInput !== null) { stopInput(); }
			} finally {
				surface.write(restore);
				if (detach !== null) { detach(); }
			}
		}
	};

	const fail = (error: string): void => {
		let message = error;
		try {
			shutdown();
		} catch (again) {
			message += `; restoring the terminal failed: ${String(again)}`;
		}
		surface.crash(message);
	};

	// The cap is on what the terminal sees: two screens at least frameMs apart, measured from the start of one
	// present to the start of the next. A frame that starts on time but costs more than the one before it would
	// otherwise write early, so its screen waits for the interval; the present's own paint and write stay inside
	// the interval, or a screen that costs 5 ms to write comes every 21 ms (herdr `can_render_now`,
	// `src/app/runtime.rs:74-79`, compares `last_render_at + MIN_RENDER_INTERVAL` with the next render's time,
	// and `src/server/headless.rs:599` records the `now` read before rendering).
	const presentWhenDue = (): void => {
		if (!live || !owed) { return; }
		const due = lastPresent + frameMs;
		if (clock.now() >= due) {
			cancelPresent();
			presentNow();
			return;
		}
		if (presentWake !== null) { return; }
		presentWake = clock.wakeAt(due, (): void => {
			presentWake = null;
			try {
				presentWhenDue();
			} catch (e) {
				fail(String(e));
			}
		});
	};

	const deliver = (inputs: TerminalInput[]): void => {
		for (const input of inputs) {
			if (!live) { return; }
			router.handle(input);
		}
	};

	const armEscape = (): void => {
		const cancel = escapeWake;
		escapeWake = null;
		if (cancel !== null) { cancel(); }
		if (!live || !decoder.waiting()) { return; }
		escapeWake = clock.wakeAt(clock.now() + NEOVIM_TTIMEOUTLEN_MS, (): void => {
			escapeWake = null;
			if (!live) { return; }
			try {
				deliver(decoder.flush());
			} catch (e) {
				fail(String(e));
			}
		});
	};

	const onBytes = (bytes: int32[]): void => {
		if (!live) { return; }
		try {
			deliver(decoder.feed(bytes));
		} catch (e) {
			fail(String(e));
			return;
		}
		armEscape();
	};

	const driver: FrameDriver = {
		now: clock.now,
		schedule: (fire: (target: number) => void): void => {
			const due = Math.max(clock.now(), lastFrame + frameMs);
			frameWake = clock.wakeAt(due, (): void => {
				frameWake = null;
				if (!live) { return; }
				if (clock.now() < due) {
					driver.schedule(fire);
					return;
				}
				lastFrame = clock.now();
				inFrame = true;
				try {
					fire(lastFrame);
					inFrame = false;
					presentWhenDue();
				} catch (e) {
					inFrame = false;
					fail(String(e));
				}
			});
		},
		wakeAt: clock.wakeAt,
	};

	setFrameDriver(driver);
	try {
		detach = surface.attach(restore, invalidate);
		surface.write(enter);
		lastFrame = clock.now();
		inFrame = true;
		unmount = render(app, terminalHost(invalidate, (node: TerminalNode, focused: boolean): void => {
			if (focused) { router.focusNode(node); }
			else if (router.focused === node) { router.focusNode(null); }
		}), root as unknown as HostNode);
		inFrame = false;
		if (withInput) { stopInput = surface.readInput(onBytes); }
		presentNow();
	} catch (e) {
		inFrame = false;
		if (detach !== null) {
			shutdown();
		} else {
			live = false;
			setFrameDriver(null);
		}
		throw e;
	}
	return {
		present: (): void => { if (live) { presentNow(); } },
		stop: shutdown,
	};
}
