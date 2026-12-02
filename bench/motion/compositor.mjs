// Every Neon track handed to WAAPI for a compositor property must compose in Chrome (no compositeFailed).
// Usage: node bench/motion/compositor.mjs <playwright index.mjs>   (build first: msc build --target=js bench/motion/app.ms --output=out/bench-motion/app.js)
// Exit 1 when a compositor property is not handed or fails to compose, or when a main-thread property is handed.
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { compositing } from "../../tests/browser/compositing.mjs";

const [, , playwrightPath] = process.argv;
const COMPOSITOR = ["opacity", "translate", "rotate", "scale"];
const MAIN_THREAD = ["width", "height", "left", "borderRadius", "color"];
const PAINT_WORKLET = ["backgroundColor"];
const n = 10;

mkdirSync("out/bench-motion", { recursive: true });
writeFileSync("out/bench-motion/page.html", `<!doctype html><meta charset="utf-8"><body><script src="app.js"></script></body>`);
const { chromium } = await import(pathToFileURL(playwrightPath).href);
const browser = await chromium.launch({ channel: process.env.NEON_CHROME_CHANNEL ?? "chrome" });
let failed = 0;
for (const prop of [...COMPOSITOR, ...PAINT_WORKLET, ...MAIN_THREAD]) {
	const context = await browser.newContext({ viewport: { width: 800, height: 600 } });
	const page = await context.newPage();
	const path = `out/bench-motion/compositor-${prop}.json`;
	await browser.startTracing(page, { categories: ["devtools.timeline", "blink.animations", "cc"], path });
	await page.goto(`${pathToFileURL(`${process.cwd()}/out/bench-motion/page.html`).href}?n=${n}&mode=handed&prop=${prop}`);
	await page.waitForFunction(() => globalThis.benchReady, null, { timeout: 30000 });
	await page.waitForTimeout(800);
	const handed = await page.evaluate(() => document.getAnimations().length);
	await browser.stopTracing();
	await context.close();
	const trace = JSON.parse(readFileSync(path, "utf8"));
	const c = compositing(trace.traceEvents ?? trace);
	const expectCompose = COMPOSITOR.includes(prop);
	const bad = expectCompose || PAINT_WORKLET.includes(prop)
		? handed !== n || c.failed !== 0 || c.traced !== n
		: handed !== 0;
	console.log(`${bad ? "FAIL" : "ok  "} ${prop}: handed ${handed}/${n}, traced ${c.traced}, compositeFailed ${c.failed}${c.unsupported.length ? " (" + c.unsupported.join(",") + ")" : ""}`);
	if (bad) failed = 1;
}
await browser.close();
process.exit(failed);
