import { sleepAsync } from "std/core/promise";

extern function js(code: cstring): string from "String((0, eval)(#))";

js("window.__pops = 0; window.addEventListener('popstate', () => { window.__pops += 1; })");

function pops(): number {
	return Number(js("window.__pops"));
}

export async function travelled(go: () => void, moves: int32 = 1): Promise<void> {
	const target = pops() + moves;
	go();
	const deadline = performance.now() + 5000;
	while (pops() < target) {
		if (performance.now() > deadline) { throw new Error(`the browser made ${pops() - target + moves} of ${moves} history moves in 5 s`); }
		await sleepAsync(5);
	}
	await sleepAsync(0);
}

export async function landedOn(path: string): Promise<void> {
	const deadline = performance.now() + 5000;
	while (js("location.pathname") !== path) {
		if (performance.now() > deadline) { throw new Error(`the browser is at ${js("location.pathname")}, not ${path}, after 5 s`); }
		await sleepAsync(5);
	}
}
