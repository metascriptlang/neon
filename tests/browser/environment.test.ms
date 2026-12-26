import { domHost, documentBody } from "../../src/platform/browser/dom";
import { HostNode } from "../../src/render/hostTypes";
import { render } from "../../src/render/host";
import { hydrate } from "../../src/render/hydrate";
import { element } from "../../src/macros/ui/element";
import { createStyles } from "../../src/macros/ui/style";
import { View } from "../../src/components/primitives";
import { publishWindow, useSafeAreaInsets, useWindowDimensions } from "../../src/render/environment";
import { useWindowScrollRange } from "../../src/api/pageScroll";
import { Dimensions } from "../../src/api/dimensions";
import { PixelRatio } from "../../src/api/pixelRatio";
import { StyleSheet } from "../../src/api/styleSheet";

extern function js(code: cstring): string from "String((0, eval)(#))";
extern function listeningTo(run: () => void): string from
	"(run => { const names = []; const window_ = window.addEventListener; const document_ = document.addEventListener; window.addEventListener = function (n, ...a) { names.push(n); return window_.call(window, n, ...a); }; document.addEventListener = function (n, ...a) { names.push(n); return document_.call(document, n, ...a); }; try { run(); } finally { window.addEventListener = window_; document.addEventListener = document_; } return names.join(','); })(#)";
extern class ServedRoot {}
extern function servedRoot(html: cstring): ServedRoot from
	"(h => { const r = document.createElement('div'); r.innerHTML = h; document.body.appendChild(r); return r; })(#)";

const PROBES = "document.querySelectorAll('[style*=safe-area-inset]').length";

const beforeHostWidth = Dimensions.get("window").width;
const beforeHostRatio = PixelRatio.get();
const styles = createStyles({ line: { width: 40, height: StyleSheet.hairlineWidth } });
const hostListensTo = listeningTo((): void => { domHost(); });
const hostProbes = js(PROBES);

test "a host whose page reads no environment listens to none of it" {
	for (const name of ["resize", "scroll", "visibilitychange"]) {
		assert !hostListensTo.includes(name), `domHost() listens to ${hostListensTo}`;
	}
	assert hostProbes === "0", `${hostProbes} safe-area probes`;
}

test "a style declared at the top of a file has the page's own window, ratio and hairline" {
	assert beforeHostWidth.toString() === js("innerWidth"), "width " + beforeHostWidth.toString();
	assert beforeHostRatio.toString() === js("devicePixelRatio"), "ratio " + beforeHostRatio.toString();
	const ratio = beforeHostRatio;
	const thinnest = Math.round(0.4 * ratio) / ratio;
	assert StyleSheet.hairlineWidth === (thinnest === 0 ? 1 / ratio : thinnest), StyleSheet.hairlineWidth.toString();
	const dispose = render(element(<View nativeID="hairline" style={styles.line} />), domHost(), documentBody());
	const drawn = js("document.getElementById('hairline').getBoundingClientRect().height");
	dispose();
	assert Math.abs(parseFloat(drawn) - StyleSheet.hairlineWidth) < 0.01, "drawn " + drawn;
}

test "the first read of the page's range inside hydrate sees the page, never a zero first" {
	js("(() => { const tall = document.createElement('div'); tall.id = 'tall'; tall.style.height = '4000px'; document.body.appendChild(tall); })()");
	const root = servedRoot("<p></p>");
	const real = js("document.documentElement.scrollHeight - document.documentElement.clientHeight");
	const range = useWindowScrollRange();
	const seen: string[] = [];
	function read(): string {
		seen.push(range().y.toString());
		return "range";
	}
	const dispose = hydrate(<p title={read()}></p>, domHost(), root as unknown as HostNode);
	const first = seen.length > 0 ? seen[0] : "none";
	dispose();
	js("document.getElementById('tall').remove()");
	assert first === real && real !== "0", `hydrate read ${seen.join(",")} on a page of ${real}`;
}

test "a window published before hydrate holds until the page resizes" {
	const window = useWindowDimensions();
	publishWindow(390, 0);
	assert window().width === 390 && window().height === 0, "published";
	js("dispatchEvent(new Event('resize'))");
	assert window().width.toString() === js("innerWidth"), "after a resize " + window().width.toString();
}

test "the pixel ratio follows a zoom" {
	const before = js("devicePixelRatio");
	js("Object.defineProperty(window, 'devicePixelRatio', { configurable: true, value: 3 }); dispatchEvent(new Event('resize'))");
	const zoomed = PixelRatio.get();
	js(`Object.defineProperty(window, 'devicePixelRatio', { configurable: true, value: ${before} }); dispatchEvent(new Event('resize'))`);
	assert zoomed === 3, "zoomed " + zoomed.toString();
	assert PixelRatio.get().toString() === before, "back " + PixelRatio.get().toString();
}

test "the safe-area probes stand outside the body, where no container is hydrated" {
	const insets = useSafeAreaInsets()();
	assert insets.top === 0 && insets.bottom === 0, "a desktop page has no insets";
	assert js(PROBES) === "4", js(PROBES) + " probes";
	assert js("document.body.querySelectorAll('[style*=safe-area-inset]').length") === "0", "inside the body";
}
