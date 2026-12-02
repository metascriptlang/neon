import { pathToFileURL } from "node:url";
import { readFileSync } from "node:fs";
import { compositing } from "../../bench/motion/trace.mjs";

const [, , playwrightPath, port, label, pagePath] = process.argv;
const { chromium } = await import(pathToFileURL(playwrightPath).href);

const args = (readFileSync(label, "utf8").match(/^\/\/ chrome-args: (.*)$/m)?.[1] ?? "").split(" ").filter(Boolean);
const browser = await chromium.launch({ channel: process.env.NEON_CHROME_CHANNEL ?? "chrome", args });
const page = await browser.newPage();
// `// chrome-trace: compositing` in a test file gives it globalThis.neonCompositing(): a Promise of "" or a
// description of every animation that failed to run on the compositor since the previous call.
if (/^\/\/ chrome-trace: compositing$/m.test(readFileSync(label, "utf8"))) {
	const categories = ["blink.animations", "devtools.timeline"];
	await browser.startTracing(page, { categories });
	await page.exposeFunction("neonCompositing", async () => {
		await page.evaluate(() => new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r))));
		const trace = JSON.parse((await browser.stopTracing()).toString());
		await browser.startTracing(page, { categories });
		const { failures } = compositing(trace.traceEvents ?? trace);
		return failures.map((f) => `animation ${f.id}: compositeFailed ${f.mask} (${f.unsupported.join(", ") || "no unsupported property"})`).join("; ");
	});
}
const pageErrors = [];
page.on("pageerror", (e) => pageErrors.push(String(e)));
const warnings = [];
page.on("console", (m) => { if (m.type() === "warning") warnings.push(m.text()); });

const url = `http://127.0.0.1:${port}/${pagePath}`;
for (let attempt = 0; ; attempt++) {
	try {
		await page.goto(url);
		break;
	} catch (e) {
		if (attempt >= 50) throw e;
		await new Promise((r) => setTimeout(r, 100));
	}
}
await page.waitForFunction("globalThis.__neonDone !== undefined", { timeout: 60000 });
const done = await page.evaluate("globalThis.__neonDone");
await browser.close();

console.log(done.lines.join("\n"));
for (const w of warnings) console.log(`== console.warn: ${w}`);
if (done.crashed) {
	console.log(`\n== ${label}: the page threw before the suite finished\n${done.error}`);
	process.exit(1);
}
for (const e of pageErrors) console.log(`== uncaught: ${e}`);
process.exit(done.exitCode === 0 && pageErrors.length === 0 ? 0 : 1);
