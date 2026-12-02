// Chrome motion bench: main-thread cost, compositor eligibility and presentation under a blocked main thread.
// Usage: node bench/motion/browser.mjs <playwright index.mjs> [--n=100,1000] [--modes=handed,evaluator,raw,raf]
//        [--props=translate,opacity,width,backgroundColor,spring] [--secs=3] [--headed] [--out=file.json]
// The page is built first: msc build --target=js bench/motion/app.ms --output=out/bench-motion/app.js
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { compositing } from "../../tests/browser/compositing.mjs";

const [, , playwrightPath, ...rest] = process.argv;
const flag = (name, fallback) => rest.find((a) => a.startsWith(`--${name}=`))?.slice(name.length + 3) ?? fallback;
const counts = flag("n", "100,1000,5000").split(",").map(Number);
const modes = flag("modes", "handed,evaluator,raw,raf").split(",");
const props = flag("props", "translate,opacity,width,backgroundColor,spring").split(",");
const secs = Number(flag("secs", "3"));
const headed = rest.includes("--headed");
const outFile = flag("out", "");
const page_html = "out/bench-motion/page.html";
mkdirSync("out/bench-motion", { recursive: true });
// Motion (bench/motion/package.json, pinned) and anime (the reference checkout's UMD bundle) are loaded for the motion and anime modes.
const animeBundle = process.env.ANIME_BUNDLE ?? `${process.env.HOME}/projects/refs-animation/anime/dist/bundles/anime.umd.min.js`;
execFileSync("bench/motion/node_modules/.bin/esbuild", ["bench/motion/libs.entry.js", "--bundle", "--format=iife", "--minify", "--outfile=out/bench-motion/motion.js", "--log-level=error"], { stdio: "inherit" });
copyFileSync(animeBundle, "out/bench-motion/anime.js");
writeFileSync(page_html, `<!doctype html><meta charset="utf-8"><body><script src="motion.js"></script><script src="anime.js"></script><script src="app.js"></script></body>`);

const { chromium } = await import(pathToFileURL(playwrightPath).href);
const browser = await chromium.launch({
	channel: process.env.NEON_CHROME_CHANNEL ?? "chrome",
	headless: !headed,
	args: ["--enable-gpu-rasterization"],
});

// Modes with no counterpart for a property are skipped: a spring has no raw WAAPI form here.
const applicable = (mode, prop) => (mode !== "rawoklab" || prop === "backgroundColor") && !(prop === "spring" && ["raw", "raf", "motion", "anime"].includes(mode)) &&
	!(["motion", "anime"].includes(mode) && !["translate", "width", "left"].includes(prop));

async function run(n, mode, prop) {
	const context = await browser.newContext({ viewport: { width: 800, height: 600 } });
	const page = await context.newPage();
	const errors = [];
	page.on("pageerror", (e) => errors.push(String(e)));
	const tracePath = `out/bench-motion/trace-${n}-${mode}-${prop}.json`;
	await browser.startTracing(page, {
		categories: ["devtools.timeline", "disabled-by-default-devtools.timeline", "cc", "blink.animations"],
		path: tracePath,
	});
	const cdp = await context.newCDPSession(page);
	await cdp.send("Performance.enable");
	await page.goto(`${pathToFileURL(`${process.cwd()}/${page_html}`).href}?n=${n}&mode=${mode}&prop=${prop}`);
	await page.waitForFunction(() => globalThis.benchReady, null, { timeout: 60000 });
	await page.waitForTimeout(1500);
	const metric = async () => Object.fromEntries((await cdp.send("Performance.getMetrics")).metrics.map((m) => [m.name, m.value]));
	const a = await metric();
	await page.waitForTimeout(secs * 1000);
	const b = await metric();
	const per = (k) => +(((b[k] - a[k]) * 1000) / secs).toFixed(1);
	const animations = await page.evaluate(() => document.getAnimations().length);

	// Presentation: screencast frames come from the browser process; distinct pixels while the page is blocked.
	const frames = [];
	cdp.on("Page.screencastFrame", (f) => {
		frames.push({ t: f.metadata.timestamp * 1000, hash: createHash("md5").update(f.data).digest("hex") });
		cdp.send("Page.screencastFrameAck", { sessionId: f.sessionId }).catch(() => {});
	});
	await cdp.send("Page.startScreencast", { format: "jpeg", quality: 20, everyNthFrame: 1 });
	await page.waitForTimeout(400);
	const freeStart = Date.now();
	await page.waitForTimeout(300);
	const freeEnd = Date.now();
	const blockStart = Date.now();
	await page.evaluate(() => globalThis.block(300));
	const blockEnd = Date.now();
	await page.waitForTimeout(200);
	await cdp.send("Page.stopScreencast");
	const distinct = (from, to) => new Set(frames.filter((f) => f.t >= from && f.t <= to).map((f) => f.hash)).size;
	const presentedFree = distinct(freeStart, freeEnd);
	const presentedBlocked = distinct(blockStart, blockEnd);

	await browser.stopTracing();
	await context.close();
	const trace = JSON.parse(readFileSync(tracePath, "utf8"));
	const events = trace.traceEvents ?? trace;
	const { traced, failed: failedCount, unsupported } = compositing(events);
	return {
		n, mode, prop,
		taskMs: per("TaskDuration"), scriptMs: per("ScriptDuration"),
		layoutMs: per("LayoutDuration"), styleMs: per("RecalcStyleDuration"),
		animations, traced, compositeFailed: failedCount, unsupported,
		presentedFree, presentedBlocked, errors,
	};
}

const results = [];
for (const prop of props) for (const n of counts) for (const mode of modes) {
	if (!applicable(mode, prop)) continue;
	try {
		const r = await run(n, mode, prop);
		results.push(r);
		console.log(JSON.stringify(r));
	} catch (e) {
		console.log(JSON.stringify({ n, mode, prop, error: String(e) }));
	}
}
await browser.close();
if (outFile) writeFileSync(outFile, JSON.stringify(results, null, 1));
console.log("| prop | n | mode | task ms/s | script | layout | style | animations | compositeFailed | presented free/blocked |");
console.log("|---|---|---|---|---|---|---|---|---|---|");
for (const r of results) {
	console.log(`| ${r.prop} | ${r.n} | ${r.mode} | ${r.taskMs} | ${r.scriptMs} | ${r.layoutMs} | ${r.styleMs} | ${r.animations} | ${r.compositeFailed}/${r.traced}${r.unsupported.length ? " " + r.unsupported.join("+") : ""} | ${r.presentedFree}/${r.presentedBlocked} |`);
}
