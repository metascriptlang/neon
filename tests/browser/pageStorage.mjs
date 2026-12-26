// Real Chrome: what a page built with emscripten keeps between two visits. It needs emcc on PATH.
// Usage: node tests/browser/pageStorage.mjs <playwright index.mjs>
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { startServer } from "./server.mjs";

execFileSync(process.env.MSC ?? "msc", ["build", "--os=emcc", "tests/browser/pageStorage.ms", "--output=out/page-storage/app.js"], { stdio: ["ignore", "ignore", "inherit"] });
const { server, port } = await startServer(process.cwd());
const { chromium } = await import(pathToFileURL(process.argv[2]).href);
const browser = await chromium.launch({ channel: process.env.NEON_CHROME_CHANNEL ?? "chrome" });
let failed = 0;
try {
	const page = await browser.newPage();
	page.on("pageerror", (e) => { failed++; console.log(`uncaught ${e}`); });
	const wants = [
		/^visit 1: nothing kept; keys visits,volume; $/,
		/^visit 2: tiếng 40%; keys visits,volume; AsyncStorage: the browser refused: .*quota.*$/,
		/^visit 3: tiếng 40%; keys visits; $/,
		/^visit 4: nothing kept; keys visits; $/,
	];
	for (const want of wants) {
		const said = page.waitForEvent("console", { predicate: (m) => m.text().startsWith("visit"), timeout: 20000 });
		await page.goto(`http://127.0.0.1:${port}/tests/browser/pageStorage.html`);
		const got = (await said).text();
		if (want.test(got)) console.log(`ok ${got}`);
		else { failed++; console.log(`FAIL want ${want}, got ${got}`); }
	}
} finally {
	await browser.close();
	server.kill();
}
console.log(`page storage: ${failed} failed`);
process.exit(failed ? 1 : 0);
