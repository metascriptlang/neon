// Real Chrome, real clicks: what a page plays that asked for its sounds before the first tap.
// Usage: node tests/browser/soundTap.mjs <playwright index.mjs> [wasm, with emcc on PATH]
import { execFileSync } from "node:child_process";
import { startServer } from "./server.mjs";
import { launchChrome } from "./chrome.mjs";

const wasm = process.argv[3] === "wasm";
const build = wasm ? ["--os=emcc", "tests/browser/soundWasm.ms", "--output=out/sound-tap/wasm.js"]
	: ["--target=js", "tests/browser/soundTap.ms", "--output=out/sound-tap/app.js"];
execFileSync(process.env.MSC ?? "msc", ["build", ...build], { stdio: ["ignore", "ignore", "inherit"] });
const { server, port } = await startServer(process.cwd());
const browser = await launchChrome(process.argv[2], {
	args: ["--mute-audio", "--autoplay-policy=document-user-activation-required"],
});
const STEP_MS = 30000;
let failed = 0;
const said = [];
let crossing;
try {
	const page = await browser.newPage();
	page.on("pageerror", (e) => { failed++; console.log(`uncaught ${e}`); });
	page.on("console", (m) => said.push(m.text()));
	const heard = () => page.evaluate(() => window.heard());
	// Playwright sends every evaluate and locator with `userGesture: true`, which lets a page sound: before the tap the page reports by itself.
	let waited = 0;
	const reported = async () => said.slice(waited).findLast((line) => line.startsWith("heard "))?.slice(6);
	const untouched = async (name, url) => {
		said.length = 0;
		await page.goto(`http://127.0.0.1:${port}/tests/browser/soundTap.html${url}`);
		await step("the page has asked for its sounds", async () => {}, true, async () => said.includes("sounds asked for"));
		await step(name, async () => { await page.waitForTimeout(300); waited = said.length; }, "suspended 0.00", reported);
	};
	const step = async (name, act, want, read = heard, tries = 400) => {
		let now;
		const run = async () => {
			await act();
			for (let i = 0; i < tries; i++) {
				now = await read();
				if (now === want) break;
				await page.waitForTimeout(25);
			}
		};
		let timer;
		const late = new Promise((_, refuse) => { timer = setTimeout(() => refuse(new Error(`no answer in ${STEP_MS / 1000} s`)), STEP_MS); });
		await Promise.race([run(), late]).catch((e) => { now = e.message; }).finally(() => clearTimeout(timer));
		if (now !== want) failed++;
		console.log(`${now === want ? "ok  " : "FAIL"} ${name}: ${now}${now === want ? "" : `, want ${want}`}`);
	};
	const show = (state) => page.evaluate((state) => {
		Object.defineProperty(document, "visibilityState", { value: state, configurable: true });
		document.dispatchEvent(new Event("visibilitychange"));
	}, state);
	const seamless = (name) => step(name, async () => {}, true, async () => {
		const gap = await page.evaluate(() => window.longestGap(3500));
		if (gap > 0) console.log(`     silent for ${gap.toFixed(1)} ms`);
		return gap === 0;
	}, 1);
	const press = (label) => () => page.click(`[aria-label="${label}"]`);
	const state = async () => (await heard()).split(" ")[0];
	await untouched("before a tap nothing is heard", wasm ? "?wasm" : "");
	if (wasm) {
		await step("the first tap starts the loop and the music, not the sound asked for before", () => page.mouse.click(50, 50), "running 0.25");
		await seamless("the music starts over without a gap");
	} else {
		await step("the first tap starts the loop and the sound it asks for, not the one asked for before",
			() => page.click('[aria-label="Hit"]'), "running 0.75");
		await step("the loop goes on alone", async () => {}, "running 0.25");
		await step("a bus's volume reaches what plays", () => page.click('[aria-label="Quiet"]'), "running 0.13");
		await step("a file that is not there is named", async () => {}, true, async () => said.some((line) => line.includes("missing.mp3") && line.includes("404")));
	}
	if (!wasm) {
		await untouched("before a tap no music is heard", "?stream");
		await step("the first tap starts the looping music, not the tune asked for once", () => page.mouse.click(400, 500), "running 0.13");
		await step("a paused tune is silent", press("Pause"), "running 0.00");
		await step("and goes on", press("Resume"), "running 0.13");
		await step("a tune asked for twice plays once", press("Once"), "running 0.63");
		await step("it ends, and the loop goes on past its seam", async () => {}, "running 0.13");
		await seamless("the looping music starts over without a gap");
		await step("a paused loop is silent on its decoded track too", press("Pause"), "running 0.00");
		await step("and goes on there", press("Resume"), "running 0.13");
		await step("a fade reaches it", press("Fade"), "running 0.00");
		await step("a tune that is not there is named", press("Missing"), true, async () => said.some((line) => line.includes("nowhere.mp3")));
	}
	if (!wasm) {
		await untouched("a page with nothing to play is silent", "?late");
		await step("music stopped while it is decoded stays silent", async () => {
			await press("Taken back")();
			await page.waitForTimeout(300);
		}, "running 0.00");
		await untouched("again nothing before a tap", "?late");
		await step("music a first tap asks for is heard once decoded, with no second tap", press("Late"), "running 0.13");
	}
	if (!wasm) {
		await untouched("once more nothing before a tap", "?hiss");
		await step("music goes over from the page's player to its decoded track without a jump", async () => {
			crossing = page.evaluate(() => window.jump());
			crossing.catch(() => {});
			await page.waitForTimeout(100);
			await press("Hiss")();
			for (let tap = 0; tap < 12; tap++) { await page.waitForTimeout(50); await page.mouse.click(400, 500); }
		}, true, async () => {
			const frames = await crossing;
			if (frames !== 0) console.log(`     ${frames} frames off`);
			return Math.abs(frames) <= 1;
		}, 1);
	}
	await step("a hidden page is silent", () => show("hidden"), "suspended", state);
	await step("a page shown again goes on", () => show("visible"), "running", state);
} finally {
	await browser.close();
	server.kill();
}
console.log(`sound and the first tap: ${failed} failed`);
process.exit(failed ? 1 : 0);
