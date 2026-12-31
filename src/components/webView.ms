import { NeonEvent } from "../render/event";
import { int32From } from "../render/int32From";
import { Style, layerStyles } from "../render/style";
import { Accessor } from "../core/signal";
import { onCleanup } from "../core/cleanup";
import { Host, HostNode } from "../render/hostTypes";
import { NeonNode } from "../render/node";
import { HeldElement, NoKids, Wire } from "../render/hostTag";
import { applyRef, bindAttr, bindStyleAll } from "../render/bind";
import { place } from "../render/reconcile";
import { AccessibilityProps } from "./primitives";
import { hasAppServices } from "../api/appServices";
import { Linking } from "../api/linking";
import { setAttr } from "../render/hostAttrs";
import { addEvent } from "../render/hostEvents";

when (js && !server) {
	import "../platform/browser/media";
} else when (c && !server && (ios || android || (macos && !testBuild))) {
	import "../platform/native/webView";
}

export interface WebViewSource {
	uri?: string | null;
	html?: string | null;
	baseUrl?: string | null;
}

export struct WebViewNavigation {
	url: string;
	title: string;
	loading: boolean;
	canGoBack: boolean;
	canGoForward: boolean;
}

export struct WebViewNavigationEvent {
	nativeEvent: WebViewNavigation;
}

export struct WebViewMessage {
	url: string;
	title: string;
	loading: boolean;
	canGoBack: boolean;
	canGoForward: boolean;
	data: string;
}

export struct WebViewMessageEvent {
	nativeEvent: WebViewMessage;
}

export struct WebViewError {
	url: string;
	title: string;
	loading: boolean;
	canGoBack: boolean;
	canGoForward: boolean;
	code: int32;
	description: string;
}

export struct WebViewErrorEvent {
	nativeEvent: WebViewError;
}

export struct ShouldStartLoadRequest {
	url: string;
	title: string;
	loading: boolean;
	canGoBack: boolean;
	canGoForward: boolean;
	navigationType: string;
	isTopFrame: boolean;
}

export interface WebViewHeldProps {
	source?: Accessor<WebViewSource> | null;
	javaScriptEnabled?: Accessor<boolean> | null;
	originWhitelist?: Accessor<string[]> | null;
	injectedJavaScript?: Accessor<string> | null;
	style?: Accessor<Style> | null;
	ref?: ((handle: WebViewHandle) => void) | null;
	onLoadStart?: ((event: WebViewNavigationEvent) => void) | null;
	onLoad?: ((event: WebViewNavigationEvent) => void) | null;
	onLoadEnd?: ((event: WebViewNavigationEvent) => void) | null;
	onError?: ((event: WebViewErrorEvent) => void) | null;
	onMessage?: ((event: WebViewMessageEvent) => void) | null;
	onNavigationStateChange?: ((navigation: WebViewNavigation) => void) | null;
	onShouldStartLoadWithRequest?: ((request: ShouldStartLoadRequest) => boolean) | null;
}

export interface WebViewProps extends AccessibilityProps, WebViewHeldProps {
	onLayout?: ((e: NeonEvent) => void) | null;
}

class WebViewSlot {
	host: Host;
	node: HostNode;
	mounted: boolean = false;
	state: WebViewNavigation = { url: "", title: "", loading: false, canGoBack: false, canGoForward: false };

	constructor(host: Host, node: HostNode) {
		this.host = host;
		this.node = node;
	}

	command(name: string, argument: string): void {
		if (!this.mounted) {
			throw new Error(`WebView.${name} was called while the WebView is not mounted`);
		}
		setAttr(this.host, this.node, "command", name + "\x1f" + argument);
	}

	answer(allow: boolean): void {
		setAttr(this.host, this.node, "loadDecision", allow ? "allow" : "block");
	}
}

export class WebViewHandle {
	private slot: WebViewSlot;

	constructor(slot: WebViewSlot) {
		this.slot = slot;
	}

	goBack(): void { this.slot.command("goBack", ""); }
	goForward(): void { this.slot.command("goForward", ""); }
	reload(): void { this.slot.command("reload", ""); }
	stopLoading(): void { this.slot.command("stopLoading", ""); }
	injectJavaScript(script: string): void { this.slot.command("injectJavaScript", script); }
	postMessage(data: string): void { this.slot.command("postMessage", data); }
	requestFocus(): void { this.slot.command("requestFocus", ""); }
}

// The wire form of a source: "uri\x1f<url>" or "html\x1f<html>\x1f<baseUrl>".
export function webViewSourceAttr(source: WebViewSource): string {
	const html = source.html ?? "";
	const uri = source.uri ?? "";
	if (html !== "" && uri !== "") { throw new Error("WebView: a source takes either uri or html, not both"); }
	if (html !== "") { return "html\x1f" + html + "\x1f" + (source.baseUrl ?? ""); }
	return "uri\x1f" + uri;
}

// A navigation record on the wire: url, title, loading, canGoBack, canGoForward.
export function parseNavigation(value: string): WebViewNavigation {
	const fields = value.split("\x1f");
	const at = (i: int32): string => (i < fields.length ? fields[i] : "");
	return {
		url: at(0),
		title: at(1),
		loading: at(2) === "true",
		canGoBack: at(3) === "true",
		canGoForward: at(4) === "true",
	};
}

// RN WebViewShared.tsx extractOrigin: /^[A-Za-z][A-Za-z0-9+\-.]+:(\/\/)?[^/]*/.
export function originOf(url: string): string {
	if (url.length === 0 || !isLetter(url.charCodeAt(0))) { return ""; }
	let at: int32 = 1;
	while (at < url.length && schemeChar(url.charCodeAt(at))) { at += 1; }
	if (at < 2 || at >= url.length || url.charCodeAt(at) !== 58) { return ""; }
	at += 1;
	if (url.substring(at, at + 2) === "//") { at += 2; }
	while (at < url.length && url.charCodeAt(at) !== 47) { at += 1; }
	return url.substring(0, at);
}

function isLetter(code: int32): boolean {
	return (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
}

function schemeChar(code: int32): boolean {
	return isLetter(code) || (code >= 48 && code <= 57) || code === 43 || code === 45 || code === 46;
}

// RN's whitelist entry is a regex `^entry` with `*` as `.*`: a prefix match of the origin.
function globPrefix(pattern: string, p: int32, text: string, t: int32): boolean {
	if (p === pattern.length) { return true; }
	if (pattern.charCodeAt(p) === 42) {
		for (let k = t; k <= text.length; k += 1) {
			if (globPrefix(pattern, p + 1, text, k)) { return true; }
		}
		return false;
	}
	if (t >= text.length || pattern.charCodeAt(p) !== text.charCodeAt(t)) { return false; }
	return globPrefix(pattern, p + 1, text, t + 1);
}

// RN passesWhitelist: `about:blank` always passes, then every entry against the url's origin.
export function passesWhitelist(whitelist: string[], url: string): boolean {
	const origin = originOf(url);
	if (origin === "") { return false; }
	if (globPrefix("about:blank", 0, origin, 0)) { return true; }
	for (const entry of whitelist) {
		if (globPrefix(entry, 0, origin, 0)) { return true; }
	}
	return false;
}

// RN's default originWhitelist.
const DEFAULT_WHITELIST: string[] = ["http://*", "https://*"];

// A url the whitelist refuses goes to the system, as RN does.
async function openOutside(url: string): Promise<void> {
	if (await Linking.canOpenURL(url)) {
		try {
			await Linking.openURL(url);
		} catch (e) {
			console.log(`WebView: the system did not open ${url}`);
		}
	}
}

function navigationEvent(state: WebViewNavigation): WebViewNavigationEvent {
	return { nativeEvent: state };
}

// RN WebView's default style: it fills its parent, white under the page.
const WEBVIEW_BASE: Style = { flexGrow: 1, flexShrink: 1, flexBasis: 0, backgroundColor: "#ffffff", overflow: "hidden" };

function setBrowsing(slot: WebViewSlot, props: WebViewHeldProps): void {
	const { host, node } = slot;
	setAttr(host, node, "interceptLoads", "true");
	const scripts = props.javaScriptEnabled;
	if (scripts !== null) {
		const read = scripts as Accessor<boolean>;
		bindAttr(host, node, "javaScriptEnabled", (): string | null => read() ? "true" : "false");
	}
	const source = props.source;
	if (source !== null) {
		const read = source as Accessor<WebViewSource>;
		bindAttr(host, node, "source", (): string | null => webViewSourceAttr(read()));
	}
	const whitelist = props.originWhitelist;
	const decide = props.onShouldStartLoadWithRequest;
	const injected = props.injectedJavaScript;
	const loadStart = props.onLoadStart;
	const load = props.onLoad;
	const loadEnd = props.onLoadEnd;
	const fail = props.onError;
	const message = props.onMessage;
	const navigation = props.onNavigationStateChange;
	const changed = (state: WebViewNavigation): void => {
		slot.state = state;
		if (navigation !== null) { navigation(state); }
	};
	addEvent(host, node, "onLoadStart", (e: NeonEvent): void => {
		const state = parseNavigation(e.value);
		if (loadStart !== null) { loadStart(navigationEvent(state)); }
		changed(state);
	});
	addEvent(host, node, "onLoad", (e: NeonEvent): void => {
		const state = parseNavigation(e.value);
		if (injected !== null) {
			const script = injected();
			if (script !== "") { slot.command("injectJavaScript", script); }
		}
		if (load !== null) { load(navigationEvent(state)); }
		if (loadEnd !== null) { loadEnd(navigationEvent(state)); }
		changed(state);
	});
	addEvent(host, node, "onError", (e: NeonEvent): void => {
		const fields = e.value.split("\x1f");
		const state = slot.state;
		const error: WebViewError = {
			url: fields.length > 2 ? fields[2] : state.url,
			title: state.title,
			loading: false,
			canGoBack: state.canGoBack,
			canGoForward: state.canGoForward,
			code: int32From(fields[0]) ?? 0,
			description: fields.length > 1 ? fields[1] : "",
		};
		if (loadEnd !== null) {
			loadEnd(navigationEvent({ ...state, url: error.url, loading: false }));
		}
		if (fail !== null) { fail({ nativeEvent: error }); }
	});
	if (message !== null) {
		addEvent(host, node, "onMessage", (e: NeonEvent): void => {
			const state = slot.state;
			message({
				nativeEvent: {
					url: state.url,
					title: state.title,
					loading: state.loading,
					canGoBack: state.canGoBack,
					canGoForward: state.canGoForward,
					data: e.value,
				},
			});
		});
	}
	addEvent(host, node, "onShouldStartLoad", (e: NeonEvent): void => {
		const fields = e.value.split("\x1f");
		const url = fields[0];
		const allowed = whitelist === null ? DEFAULT_WHITELIST : whitelist();
		if (!passesWhitelist(allowed, url)) {
			slot.answer(false);
			if (hasAppServices()) { openOutside(url); }
			return;
		}
		if (decide === null) {
			slot.answer(true);
			return;
		}
		const state = slot.state;
		const request: ShouldStartLoadRequest = {
			url,
			title: state.title,
			loading: true,
			canGoBack: state.canGoBack,
			canGoForward: state.canGoForward,
			navigationType: fields.length > 1 ? fields[1] : "other",
			isTopFrame: fields.length > 2 ? fields[2] !== "false" : true,
		};
		slot.answer(decide(request));
	});
}

export function browsingView(tag: string, props: WebViewHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const node = host.createElement(tag);
		const slot = new WebViewSlot(host, node);
		setBrowsing(slot, props);
		wire(host, node);
		const user = props.style;
		bindStyleAll(host, node, (): Style => user === null ? WEBVIEW_BASE : layerStyles([WEBVIEW_BASE, user()]));
		const grab = props.ref;
		applyRef(node, (n: HostNode): void => {
			slot.mounted = true;
			onCleanup((): void => { slot.mounted = false; });
			if (grab !== null) { grab(new WebViewHandle(slot)); }
		});
		place(host, parent, node, before);
	};
}

export function WebView(props: WebViewProps): HeldElement<"webview", WebViewHeldProps, NoKids> { return { tag: "webview", held: browsingView }; }
