// Sampling profile of one bench page: node bench/motion/profile.mjs <playwright index.mjs> <n> <mode> <prop> [secs]
// Prints self time per function (top 25) from Chrome's CPU profiler. Build the page first (see browser.mjs).
import { pathToFileURL } from "node:url";
const [, , playwrightPath, n, mode, prop, secs = "3"] = process.argv;
const { chromium } = await import(pathToFileURL(playwrightPath).href);
const browser = await chromium.launch({ channel: process.env.NEON_CHROME_CHANNEL ?? "chrome" });
const page = await browser.newPage({ viewport: { width: 800, height: 600 } });
const cdp = await page.context().newCDPSession(page);
await cdp.send("Profiler.enable");
await cdp.send("Profiler.setSamplingInterval", { interval: 200 });
await page.goto(`${pathToFileURL(`${process.cwd()}/out/bench-motion/page.html`).href}?n=${n}&mode=${mode}&prop=${prop}`);
await page.waitForFunction(() => globalThis.benchReady);
await page.waitForTimeout(1500);
await cdp.send("Profiler.start");
await page.waitForTimeout(Number(secs) * 1000);
const { profile } = await cdp.send("Profiler.stop");
await browser.close();
const byId = new Map(profile.nodes.map((node) => [node.id, node]));
const self = new Map();
const deltas = profile.timeDeltas;
profile.samples.forEach((id, i) => {
	const f = byId.get(id).callFrame;
	const key = `${f.functionName || "(anon)"} ${f.url.split("/").slice(-1)[0]}:${f.lineNumber + 1}`;
	self.set(key, (self.get(key) ?? 0) + (deltas[i] ?? 0));
});
const total = [...self.values()].reduce((a, b) => a + b, 0);
console.log(`total sampled ${(total / 1000 / Number(secs)).toFixed(0)} ms/s`);
for (const [key, us] of [...self.entries()].sort((a, b) => b[1] - a[1]).slice(0, 25)) {
	console.log(`${(us / 1000 / Number(secs)).toFixed(1).padStart(7)} ms/s  ${key}`);
}
