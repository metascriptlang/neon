import { NeonNode } from "../../render/node";
import { render } from "../../render/host";
import { HostNode } from "../../render/hostTypes";
import { FrameDriver, framePending, requestFrame, setFrameDriver, wallClockWake } from "../../animation/frame";
import { terminalHost } from "./host";
import { paintTree } from "./paint";
import { ENTER, RESTORE, ScreenDiff } from "./screen";
import { TerminalSurface, ttySurface } from "./tty";
import { createTerminalNode } from "./types";

export interface TerminalClock {
	now: () => number;
	wakeAt: (time: number, wake: () => void) => (() => void);
}

export interface TerminalOptions {
	surface?: TerminalSurface;
	clock?: TerminalClock;
	frameMs?: number;
}

export interface TerminalRun {
	present: () => void;
	stop: () => void;
}

const TERMINAL_FRAME_MS = 16;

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
	const root = createTerminalNode("box");
	const screen = new ScreenDiff();
	let live = true;
	let owed = true;
	let requested = false;
	let inFrame = false;
	let lastFrame = -Infinity;
	let frameWake: (() => void) | null = null;
	let unmount: (() => void) | null = null;
	let detach: (() => void) | null = null;

	const presentNow = (): void => {
		owed = false;
		const size = surface.size();
		const chunk = screen.draw(paintTree(root, size.columns), size.columns, size.rows);
		if (chunk !== "") { surface.write(chunk); }
	};

	const invalidate = (): void => {
		owed = true;
		if (live && !inFrame && !requested) {
			requested = true;
			requestFrame((time: number): void => { requested = false; });
		}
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
			setFrameDriver(null);
			surface.write(RESTORE);
			if (detach !== null) { detach(); }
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

	const driver: FrameDriver = {
		now: clock.now,
		schedule: (fire: (target: number) => void): void => {
			const due = Math.max(clock.now(), lastFrame + frameMs);
			frameWake = clock.wakeAt(due, (): void => {
				frameWake = null;
				if (!live) { return; }
				lastFrame = clock.now();
				inFrame = true;
				try {
					fire(lastFrame);
					inFrame = false;
					if (live && owed) { presentNow(); }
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
		detach = surface.attach(RESTORE, invalidate);
		surface.write(ENTER);
		lastFrame = clock.now();
		inFrame = true;
		unmount = render(app, terminalHost(invalidate), root as unknown as HostNode);
		inFrame = false;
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
