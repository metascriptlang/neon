import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { startServer } from "./server.mjs";

const [, , playwrightPath] = process.argv;
execFileSync(process.env.MSC ?? "msc", ["build", "--target=js", "tests/browser/pressKeepsFocus.ms", "--output=out/press-keeps-focus/app.js"], { stdio: "inherit" });
const { server, port } = await startServer(process.cwd());
const { chromium } = await import(pathToFileURL(playwrightPath).href);
const browser = await chromium.launch({ channel: process.env.NEON_CHROME_CHANNEL ?? "chrome" });
console.log(`Chrome ${browser.version()}`);
let failed = 0;
try {
	const context = await browser.newContext({ hasTouch: true });
	const page = await context.newPage();
	page.on("pageerror", (e) => { failed++; console.log(`uncaught ${e}`); });
	for (const by of ["click", "tap"]) {
		for (const [label, keeps] of [["Keeps", true], ["Keeps first", true], ["Takes", false]]) {
			await page.goto(`http://127.0.0.1:${port}/tests/browser/pressKeepsFocus.html`);
			const field = page.locator('[aria-label="Field"]');
			await field.click();
			await page.locator(`[aria-label="${label}"]`)[by]();
			await page.waitForTimeout(100);
			const got = `${await page.locator("#log").textContent()} ${await field.evaluate((el) => document.activeElement === el)}`;
			const want = `around ${keeps}; ${keeps}`;
			if (got === want) console.log(`ok a ${by} on ${label}: ${got}`);
			else { failed++; console.log(`FAIL a ${by} on ${label}: expected ${want}, got ${got}`); }
		}
	}
} finally {
	await browser.close();
	server.kill();
}
console.log(`press keeps focus: ${failed} failed`);
process.exit(failed ? 1 : 0);
