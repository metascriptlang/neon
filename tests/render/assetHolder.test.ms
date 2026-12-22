import { createRoot } from "../../src/core/owner";
import { createEffect } from "../../src/core/effect";
import { Cleanup, Dispose } from "../../src/core/types";
import { flush } from "../../src/core/runtime";
import { AssetHolder, preloadAssets } from "../../src/render/assetHolder";
import { loadImage, releaseImage } from "../../../void/src/assets/imageLoad";
import { LoadState } from "../../../void/src/loader/load";
import { sleepAsync } from "std/core/promise";

const GREEN = "tests/device/assets/green.png";
const TILE = "examples/windowsNative/tile.png";
const MISSING = "tests/platform/fixtures/missing.png";

async function untilReady(holder: AssetHolder): Promise<void> {
	for (let turn = 0; turn < 400 && !holder.ready(); turn += 1) {
		await sleepAsync(5);
		flush();
	}
}

function stateOf(url: string): LoadState {
	const entry = loadImage(url);
	defer entry.releaseImage();
	return entry.loadState();
}

test "preloaded images report their progress to a loading screen and are there for whoever asks next" {
	const screens: string[] = [];
	const holder = preloadAssets([GREEN, TILE]);
	assert !holder.ready() && holder.progress() < 1, "a holder says at once that it is loading";
	const dispose = createRoot((done: Dispose): Dispose => {
		createEffect<string>((prev: string | null): string => holder.ready() ? "table" : "loading",
			(now: string, prev: string | null): Cleanup | null => { screens.push(now); return null; });
		return done;
	});
	flush();
	assert !holder.ready() && holder.progress() < 1, `ready ${holder.ready()} at ${holder.progress()}`;
	await untilReady(holder);
	assert holder.ready() && holder.progress() === 1 && holder.failures().length === 0, holder.failures().join(" | ");
	assert screens.join(",") === "loading,table", screens.join(",");
	assert stateOf(GREEN) === LoadState.Ready && stateOf(TILE) === LoadState.Ready, "an asset the holder keeps needs no second load";
	holder.release();
	holder.release();
	dispose();
}

test "a file that fails to load ends the wait and is named, and a released holder takes no more" {
	const holder = preloadAssets([MISSING]);
	await untilReady(holder);
	assert holder.ready() && holder.failures().length === 1 && holder.failures()[0].includes(MISSING), holder.failures().join(" | ");
	holder.release();
	let said = "";
	try { holder.add([GREEN]); } catch (error) { said = error.message; }
	assert said === "AssetHolder.add: the holder was released", said;
}

test "a path that is no image is refused by name before anything loads" {
	let said = "";
	try { preloadAssets([GREEN, "board.glb"]); } catch (error) { said = error.message; }
	assert said.includes(`"board.glb" is not a PNG`), said;
}
