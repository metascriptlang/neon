// Real Chrome, real keys: a TextInput Neon draws on a Void canvas, beside an input of the page, and a Text in a font the
// page fetches.
// Usage: node tests/browser/voidField.mjs <playwright index.mjs>, with emcc on PATH.
import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync, writeFileSync } from "node:fs";
import { startServer } from "./server.mjs";
import { launchChrome } from "./chrome.mjs";

const msc = process.env.MSC ?? "msc";
const out = "tests/browser/out/voidField";
const run = (command, ...args) => execFileSync(command, args, { stdio: ["ignore", "ignore", "inherit"] });
mkdirSync(out, { recursive: true });
run(msc, "build", "tests/browser/voidField.ms", "--os=emcc", "-d:webgl2", `--output=${out}/voidField.js`, `--depfile=${out}/inputs.d`);
run(msc, "build", "../void/src/loader/shipAssets.ms", "--release", `--output=${out}/shipAssets`);
run(`${out}/shipAssets`, `${out}/inputs.d`, `${out}/voidField.js`, `${out}/shipped`, `--msc=${msc}`);
copyFileSync("tests/browser/voidField.html", `${out}/shipped/voidField.html`);
writeFileSync(`${out}/shipped/framed.html`, `<!doctype html><body style="margin: 0">
<iframe sandbox="allow-scripts allow-same-origin" style="border: 0" width="420" height="300" src="voidField.html"></iframe>`);
const { server, port } = await startServer(process.cwd());
const browser = await launchChrome(process.argv[2], { args: ["--enable-unsafe-swiftshader"] });
const page = await browser.newPage({ viewport: { width: 420, height: 300 } });
const said = [];
page.on("pageerror", (e) => said.push(`uncaught ${e}`));
page.on("requestfailed", (r) => said.push(`not loaded ${r.url()} ${r.failure()?.errorText}`));
page.on("console", (m) => said.push(m.text()));

const mac = process.platform === "darwin";
const command = mac ? "Meta" : "Control";
const word = mac ? "Alt" : "Control";
const lineEnd = mac ? "Meta+ArrowRight" : "End";
let failed = 0;
const last = (kind) => said.findLast((line) => line.startsWith(`field ${kind} `))?.slice(`field ${kind} `.length) ?? "";
const text = () => last("text");
const selection = () => last("selection");
const note = () => page.locator("#note").inputValue();
async function step(name, act, state, want) {
	await act();
	let now;
	for (let i = 0; i < 60; i++) {
		now = await state();
		if (now === want) break;
		await page.waitForTimeout(50);
	}
	if (now !== want) failed++;
	console.log(`${now === want ? "ok  " : "FAIL"} ${name}: "${now}"${now === want ? "" : `, want "${want}"`}`);
	await page.waitForTimeout(600);
}
const press = (...keys) => async () => { for (const key of keys) await page.keyboard.press(key); };
const type = (what) => () => page.keyboard.type(what);

await page.goto(`http://127.0.0.1:${port}/${out}/shipped/voidField.html`);
await step("the canvas draws its field", async () => {}, () => said.includes("field ready"), true);
if (failed > 0) { console.log(said.join("\n")); process.exit(1); }
await step("a Text in a fetched font is laid out again once it is in", async () => {}, () => Number(last("fetched")) > 0 && last("fetched") !== last("plain"), true);
await step("asked for the pointer as the mouse goes by, with no press, the browser refuses at once and the app hears it",
	() => page.mouse.move(15, 185), () => last("lock").split(":", 2).join(":"), "requestPointerLock: the browser kept the pointer");
await step("typed, but for a letter the field's handler prevents", type("qhello qworld"), text, "hello world");
await step("a chord the field's handler stops is kept from the browser", press(`${command}+s`), () => last("browser"), "s kept");
await step("a chord nobody stops is not", press(`${command}+k`), () => last("browser"), "k heard");
await step("a word selected back", press(`Shift+${word}+ArrowLeft`), selection, "6-11");
await step("copied, and pasted after it", press(`${command}+c`, "ArrowRight", `${command}+v`), text, "hello worldworld");
await step("undone", press(`${command}+z`), text, "hello world");
await step("done again", press(`Shift+${command}+z`), text, "hello worldworld");
await step("keys of the page's own input stay in it", async () => { await page.click("#note"); await page.keyboard.type("page "); },
	async () => `${await note()}|${text()}`, "page |hello worldworld");
await step("so does its paste", press(`${command}+v`), async () => `${await note()}|${text()}`, "page world|hello worldworld");
await step("a press on the field takes the focus from it", () => page.mouse.click(30, 30), () => page.evaluate(() => document.activeElement.id === "note"), false);
await step("and the keys come back", async () => { await page.keyboard.press(lineEnd); await page.keyboard.type("!"); },
	async () => `${await note()}|${text()}`, "page world|hello worldworld!");
await step("two presses select a word", () => page.mouse.dblclick(24, 30), selection, "0-5");
await step("a letter takes its place", type("X"), text, "X worldworld!");
await step("all cut", press(`${command}+a`, `${command}+x`), text, "");
await step("and pasted", press(`${command}+v`), text, "X worldworld!");
await step("a letter Option or AltGr chooses is typed", () => page.evaluate((ctrlKey) => {
	const key = { code: "KeyQ", key: "\u0153", altKey: true, ctrlKey, bubbles: true, cancelable: true };
	const at = document.activeElement;
	at.dispatchEvent(new KeyboardEvent("keydown", key));
	at.dispatchEvent(new KeyboardEvent("keypress", { ...key, charCode: 339 }));
	at.dispatchEvent(new KeyboardEvent("keyup", key));
}, !mac), text, "X worldworld!\u0153");
await step("Enter submits and leaves the field", press("Enter"), () => `${said.includes("field submitted")} ${said.includes("field blurred")}`, "true true");
await step("in a field of many lines Enter is one line break", async () => { await page.mouse.click(30, 85); await press("a", "Enter", "b")(); }, () => last("lines"), JSON.stringify("a\nb"));
await step("with no field focused the window's listener hears a chord, and one it stops is kept from the browser",
	async () => { await page.mouse.click(30, 30); await press("Enter", `${command}+o`)(); }, () => `${last("window")} ${last("browser")}`, "o o kept");
await step("a view dragged out of the canvas hears the moves and the release there", async () => {
	await page.mouse.move(385, 125);
	await page.mouse.down();
	await page.mouse.move(410, 150);
	await page.mouse.move(412, 270);
	await page.mouse.up();
}, () => `${last("dragged")} ${last("released")}`, "404,262 404,262");
await step("a press asks for the pointer and gets it", () => page.mouse.click(385, 185), () => last("lock"), "given");
await step("with the clipboard kept from it, the app reads what it wrote itself", press(`${command}+e`), () => last("clipboard"), "|tiếng app");
await page.context().grantPermissions(["clipboard-read", "clipboard-write"]);
await page.evaluate(() => navigator.clipboard.writeText("from the page"));
await step("given it, the app reads the page's and writes its own", press(`${command}+e`), () => last("clipboard"), "from the page|tiếng app");
await step("which the page then reads", async () => {}, () => page.evaluate(() => navigator.clipboard.readText()), "tiếng app");
for (const line of said.filter((l) => l.startsWith("uncaught"))) { failed++; console.log(line); }
said.length = 0;
await page.goto(`http://127.0.0.1:${port}/${out}/shipped/framed.html`);
await step("in a frame that may not lock the pointer the app starts", async () => {}, () => said.includes("field ready"), true);
await step("and its press hears that the browser refused", () => page.mouse.click(385, 185),
	() => last("lock").startsWith("requestPointerLock: the browser kept the pointer"), true);

for (const line of said.filter((l) => l.startsWith("uncaught"))) { failed++; console.log(line); }
if (failed > 0) console.log(said.slice(-30).join("\n"));
await browser.close();
server.kill();
console.log(failed === 0 ? "voidField browser lane: all passed" : `voidField browser lane: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
