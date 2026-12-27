// What a canvas app says when a component throws as it mounts: in real Chrome, and natively with no window.
// Usage: node tests/browser/voidThrow.mjs <playwright index.mjs>, with emcc on PATH.
import { execFileSync, spawnSync } from "node:child_process";
import { startServer } from "./server.mjs";
import { launchChrome } from "./chrome.mjs";

const want = "the character bundle is refused";
const build = (...args) => execFileSync(process.env.MSC ?? "msc", ["build", "tests/browser/voidThrow.ms", ...args], { stdio: ["ignore", "ignore", "inherit"] });
let failed = 0;
const check = (name, good, got) => { if (!good) failed++; console.log(`${good ? "ok  " : "FAIL"} ${name}: ${got}`); };

build("-d:voidDummy", "--output=out/void-throw/native");
const native = spawnSync("out/void-throw/native", { env: { ...process.env, VOID_DUMMY_FRAMES: "3" }, encoding: "utf8", timeout: 20000 });
check("a native app ends with the message", native.status === 1 && native.stderr.includes(want), `exit ${native.status}, ${native.stderr.trim()}`);

build("--os=emcc", "-d:webgl2", "--output=out/void-throw/app.js");
const { server, port } = await startServer(process.cwd());
const browser = await launchChrome(process.argv[2], { args: ["--enable-unsafe-swiftshader"] });
try {
	const page = await browser.newPage();
	const errors = [];
	page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
	page.on("pageerror", (e) => errors.push(String(e)));
	await page.goto(`http://127.0.0.1:${port}/tests/browser/voidThrow.html`);
	for (let i = 0; i < 100 && !errors.some((line) => line.includes(want)); i++) await page.waitForTimeout(50);
	check("a page prints it as an error", errors.some((line) => line.startsWith("Uncaught") && line.includes(want)), errors.join(" | "));
} finally {
	await browser.close();
	server.kill();
}
console.log(`an app that throws as it mounts: ${failed} failed`);
process.exit(failed ? 1 : 0);
