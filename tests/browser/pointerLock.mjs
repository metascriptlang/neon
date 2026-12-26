import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { startServer } from "./server.mjs";

const [, , playwrightPath] = process.argv;
execFileSync(process.env.MSC ?? "msc", ["build", "--target=js", "tests/browser/pointerLock.ms", "--output=out/pointer-lock/app.js"], { stdio: "inherit" });
const { server, port } = await startServer(process.cwd());
const { chromium } = await import(pathToFileURL(playwrightPath).href);
const browser = await chromium.launch({ channel: process.env.NEON_CHROME_CHANNEL ?? "chrome" });
console.log(`Chrome ${browser.version()}`);
let failed = 0;
try {
	const page = await browser.newPage();
	page.on("pageerror", (e) => { failed++; console.log(`uncaught ${e}`); });
	const field = page.locator('[aria-label="Field"]');
	const log = page.locator("#log");
	const check = async (why, act, expected, hash = "") => {
		await page.goto("about:blank");
		await page.goto(`http://127.0.0.1:${port}/tests/browser/pointerLock.html${hash}`);
		await field.waitFor();
		await act(await field.boundingBox());
		const good = (got) => (expected instanceof RegExp ? expected.test(got) : got === expected);
		let got = "";
		for (let i = 0; i < 40 && !good(got); i++) {
			await page.waitForTimeout(50);
			got = await log.textContent();
		}
		if (good(got)) console.log(`ok ${why}: ${got}`);
		else { failed++; console.log(`FAIL ${why}: expected ${expected}, got ${got}`); }
	};
	const locked = () => page.waitForFunction(() => document.pointerLockElement !== null);

	await check("a drag goes on past the edge of the View, and the pointer stays where the press was", async (b) => {
		await page.mouse.move(b.x + 20, b.y + 20);
		await page.mouse.down();
		await locked();
		for (let i = 1; i <= 5; i++) await page.mouse.move(b.x + 20 + i * 100, b.y + 200);
		await page.mouse.up();
	}, /^locked;given;up at (\d+) turned 500;free;$/);

	await check("a lock asked outside a press or a key is refused with the browser's reason", async () => {}, /^refused requestPointerLock: .+;$/, "#unasked");

	await check("a View that lets go before the browser answers does not keep the pointer", async (b) => {
		await page.mouse.move(b.x + 20, b.y + 100);
		await page.mouse.down();
		await page.mouse.up();
		await page.evaluate(() => globalThis.lockThenLeave());
		await page.waitForTimeout(300);
		if (await page.evaluate(() => document.pointerLockElement !== null)) { failed++; console.log("FAIL the page still holds the pointer"); }
	}, "refused requestPointerLock: exitPointerLock was called before the browser gave the pointer;");

	await check("a View that leaves the page gives the pointer back", async (b) => {
		await page.mouse.move(b.x + 20, b.y + 20);
		await page.mouse.down();
		await page.waitForFunction(() => document.querySelector("#log").textContent === "locked;given;");
		await field.evaluate((el) => el.remove());
		await page.waitForFunction(() => document.pointerLockElement === null);
	}, "locked;given;free;");
} finally {
	await browser.close();
	server.kill();
}
console.log(`pointer lock: ${failed} failed`);
process.exit(failed ? 1 : 0);
