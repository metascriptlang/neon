import { AudioBus, StaticSound, StreamingSound } from "../../api/sound";
import { AssetUrl } from "../../render/assetScope";

class HeldSound {
	sound: StaticSound | null = null;
	stream: StreamingSound | null = null;
	settled: boolean = false;
	error: string = "";
	failed: (why: string) => void = (why: string): void => {};

	end(error: string): void {
		this.settled = true;
		if (error === "" || this.error !== "") { return; }
		this.error = error;
		this.failed(error);
	}

	dispose(): void {
		this.sound?.dispose();
		this.stream?.dispose();
	}
}

async function settle(held: HeldSound, sound: StaticSound): Promise<void> {
	let error = "";
	try { await sound.loaded; } catch (e) { error = e.message; }
	held.end(error);
}

async function start(held: HeldSound, stream: StreamingSound): Promise<void> {
	stream.play();
	held.end(await stream.started());
}

// One count for every run: a component of the run before still lets its sounds go once the next has begun.
let last: int32 = 0;

// What one run of a guest's program plays: a program that starts over gets sounds of its own, and those before it end.
export class GuestSounds {
	private buses: Map<int32, AudioBus> = new Map<int32, AudioBus>();
	private sounds: Map<int32, HeldSound> = new Map<int32, HeldSound>();

	private busOf(key: int32): AudioBus | null {
		if (key === 0) { return null; }
		const bus = this.buses.get(key);
		if (bus === null) { throw new Error(`the program has no audio bus ${key}`); }
		return bus;
	}

	openBus(volume: number, bus: int32): int32 {
		const made = new AudioBus({ volume, bus: this.busOf(bus) });
		last += 1;
		this.buses.set(last, made);
		return last;
	}

	private open(path: string, urls: AssetUrl, failed: (why: string) => void, make: (held: HeldSound, url: string) => void): int32 {
		const held = new HeldSound();
		held.failed = failed;
		last += 1;
		this.sounds.set(last, held);
		let url = "";
		try { url = urls(path); } catch (e) { held.end(`${path}: ${e.message}`); }
		if (!held.settled) { make(held, url); }
		return last;
	}

	openSound(path: string, urls: AssetUrl, volume: number, bus: int32, loop: boolean, most: int32, failed: (why: string) => void): int32 {
		return this.open(path, urls, failed, (held: HeldSound, url: string): void => {
			const sound = new StaticSound(url, path, { volume, bus: this.busOf(bus), loop, maxInstances: most < 0 ? null : most });
			held.sound = sound;
			settle(held, sound);
		});
	}

	openStream(path: string, urls: AssetUrl, volume: number, bus: int32, loop: boolean, failed: (why: string) => void): int32 {
		return this.open(path, urls, failed, (held: HeldSound, url: string): void => {
			held.stream = new StreamingSound(url, path, { volume, bus: this.busOf(bus), loop });
		});
	}

	loaded(key: int32): boolean { return this.sounds.get(key)?.settled ?? true; }

	error(key: int32): string { return this.sounds.get(key)?.error ?? ""; }

	play(key: int32, volume: number, playbackRate: number): void {
		const held = this.sounds.get(key);
		held?.sound?.play({ volume, playbackRate });
		const stream = held?.stream;
		if (held !== null && stream !== null) { start(held, stream); }
	}

	pause(key: int32): void {
		const held = this.sounds.get(key);
		held?.sound?.pause();
		held?.stream?.pause();
	}

	resume(key: int32): void {
		const held = this.sounds.get(key);
		held?.sound?.resume();
		held?.stream?.resume();
	}

	stop(key: int32): void {
		const held = this.sounds.get(key);
		held?.sound?.stop();
		held?.stream?.stop();
	}

	setVolume(key: int32, volume: number, duration: number): void {
		const held = this.sounds.get(key);
		this.buses.get(key)?.setVolume(volume, { duration });
		held?.sound?.setVolume(volume, { duration });
		held?.stream?.setVolume(volume, { duration });
	}

	close(key: int32): void {
		this.buses.get(key)?.dispose();
		this.sounds.get(key)?.dispose();
		this.buses.delete(key);
		this.sounds.delete(key);
	}

	closeAll(): void {
		for (const held of this.sounds.values()) { held.dispose(); }
		for (const bus of this.buses.values()) { bus.dispose(); }
		this.sounds.clear();
		this.buses.clear();
	}
}
