// Presented colour of a paused WAAPI colour animation against Pulse's Oklab mix, per browser and per way of handing it over.
// Usage: PLAYWRIGHT_BROWSERS_PATH=<dir> node bench/motion/colors.mjs <playwright index.mjs> [chromium,firefox,webkit]
// "straight" expects Pulse's mix (Oklab, alpha mixed straight); "premult" expects CSS Color 4 (Oklab, premultiplied alpha).
import { pathToFileURL } from "node:url";
import { launchChrome } from "../../tests/browser/chrome.mjs";

const [, , playwrightPath, list = "chromium,firefox,webkit"] = process.argv;
const pw = await import(pathToFileURL(playwrightPath).href);

const expand = (x) => (x >= 0.04045 ? ((x + 0.055) / 1.055) ** 2.4 : x / 12.92);
const compress = (x) => (x >= 0.0031308 ? 1.055 * x ** (1 / 2.4) - 0.055 : 12.92 * x);
const clamp01 = (x) => Math.min(Math.max(x, 0), 1);
function toOklab([r, g, b, alpha]) {
	const R = expand(r), G = expand(g), B = expand(b);
	const l = Math.cbrt(0.4122214708 * R + 0.5363325363 * G + 0.0514459929 * B);
	const m = Math.cbrt(0.2119034982 * R + 0.6806995451 * G + 0.1073969566 * B);
	const s = Math.cbrt(0.0883024619 * R + 0.2817188376 * G + 0.6299787005 * B);
	return { l: 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, a: 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, b: 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s, alpha };
}
function fromOklab({ l, a, b, alpha }) {
	const L = (l + 0.3963377774 * a + 0.2158037573 * b) ** 3;
	const M = (l - 0.1055613458 * a - 0.0638541728 * b) ** 3;
	const S = (l - 0.0894841775 * a - 1.291485548 * b) ** 3;
	return [
		clamp01(compress(4.0767416621 * L - 3.3077115913 * M + 0.2309699292 * S)),
		clamp01(compress(-1.2684380046 * L + 2.6097574011 * M - 0.3413193965 * S)),
		clamp01(compress(-0.0041960863 * L - 0.7034186147 * M + 1.707614701 * S)),
		clamp01(alpha),
	];
}
const mix = (x, y, t) => (1 - t) * x + t * y;
function straight(from, to, t) {
	const a = toOklab(from), b = toOklab(to);
	return fromOklab({ l: mix(a.l, b.l, t), a: mix(a.a, b.a, t), b: mix(a.b, b.b, t), alpha: mix(a.alpha, b.alpha, t) });
}
function premult(from, to, t) {
	const a = toOklab(from), b = toOklab(to);
	const alpha = mix(a.alpha, b.alpha, t);
	const p = (k) => (alpha === 0 ? 0 : mix(a[k] * a.alpha, b[k] * b.alpha, t) / alpha);
	return fromOklab({ l: p("l"), a: p("a"), b: p("b"), alpha });
}
const css = ([r, g, b, a]) => `rgba(${(r * 255).toFixed(3)}, ${(g * 255).toFixed(3)}, ${(b * 255).toFixed(3)}, ${a.toFixed(5)})`;
const oklabCss = (c) => { const o = toOklab(c); return `oklab(${o.l.toFixed(6)} ${o.a.toFixed(6)} ${o.b.toFixed(6)} / ${o.alpha})`; };

const PAIRS = {
	opaque: [[200 / 255, 50 / 255, 50 / 255, 1], [50 / 255, 50 / 255, 200 / 255, 1]],
	translucent: [[200 / 255, 50 / 255, 50 / 255, 0.2], [50 / 255, 50 / 255, 200 / 255, 1]],
};
const SAMPLES = Number(process.env.COLOR_SAMPLES ?? 16);
const options = {
	srgb: (from, to) => [css(from), css(to)],
	oklab: (from, to) => [oklabCss(from), oklabCss(to)],
	sampled: (from, to) => Array.from({ length: SAMPLES + 1 }, (_, i) => css(straight(from, to, i / SAMPLES))),
};
const PROGRESS = [0.25, 0.5, 0.75];

const helper = await launchChrome(playwrightPath);
const decoder = await helper.newPage();
const pixels = async (png, points) => decoder.evaluate(async ({ b64, points }) => {
	const img = new Image();
	img.src = `data:image/png;base64,${b64}`;
	await img.decode();
	const c = document.createElement("canvas");
	c.width = img.width; c.height = img.height;
	const g = c.getContext("2d");
	g.drawImage(img, 0, 0);
	return points.map(([x, y]) => [...g.getImageData(x, y, 1, 1).data].slice(0, 3));
}, { b64: png.toString("base64"), points });

const rows = [];
for (const name of list.split(",")) {
	const browser = name === "chromium" ? await launchChrome(playwrightPath) : await pw[name].launch();
	const page = await browser.newPage({ viewport: { width: 400, height: 100 }, deviceScaleFactor: 1 });
	await page.setContent(`<body style="margin:0;background:#fff"><div id="a" style="position:absolute;left:10px;top:10px;width:30px;height:30px"></div><div id="s" style="position:absolute;left:60px;top:10px;width:30px;height:30px"></div><div id="p" style="position:absolute;left:110px;top:10px;width:30px;height:30px"></div></body>`);
	for (const [pair, [from, to]] of Object.entries(PAIRS)) {
		for (const [option, frames] of Object.entries(options)) {
			for (const t of PROGRESS) {
				await page.evaluate(({ frames, t, s, p }) => {
					const a = document.getElementById("a");
					for (const x of a.getAnimations()) x.cancel();
					const anim = a.animate({ backgroundColor: frames }, { duration: 1000, easing: "linear", fill: "both" });
					anim.pause();
					anim.currentTime = t * 1000;
					document.getElementById("s").style.background = s;
					document.getElementById("p").style.background = p;
				}, { frames: frames(from, to), t, s: css(straight(from, to, t)), p: css(premult(from, to, t)) });
				await page.evaluate(() => new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r))));
				const shot = await page.screenshot({ type: "png" });
				const [a, s, p] = await pixels(shot, [[25, 25], [75, 25], [125, 25]]);
				const diff = (u, v) => Math.max(...u.map((x, i) => Math.abs(x - v[i])));
				rows.push({ browser: name, pair, option, t, vsStraight: diff(a, s), vsPremult: diff(a, p), a: a.join(","), straight: s.join(","), premult: p.join(",") });
			}
		}
	}
	await browser.close();
}
await helper.close();
console.log("| browser | pair | option | worst vs Pulse straight (0-255) | worst vs CSS premult |");
console.log("|---|---|---|---|---|");
const groups = new Map();
for (const r of rows) {
	const k = `${r.browser}|${r.pair}|${r.option}`;
	const g = groups.get(k) ?? { s: 0, p: 0 };
	g.s = Math.max(g.s, r.vsStraight); g.p = Math.max(g.p, r.vsPremult);
	groups.set(k, g);
}
for (const [k, g] of groups) console.log(`| ${k.split("|").join(" | ")} | ${g.s} | ${g.p} |`);
if (process.env.COLOR_ROWS) for (const r of rows) console.log(JSON.stringify(r));
