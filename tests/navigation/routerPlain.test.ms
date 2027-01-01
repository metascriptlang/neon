import { flush } from "../../src/core/runtime";
import { NeonNode } from "../../src/render/hostTypes";
import { element } from "../../src/macros/ui/element";
import { HostNode, MockNode, mockNode, mockHost, render, mockToString } from "../../src/render/host";
import { RoutingHistory, createMemoryRoutingHistory } from "../../src/navigation/routingHistory";
import { GuardDecision, redirect } from "../../src/navigation/route";
import { LayoutProps, Router, RouterProvider, Routes, Stack, createRouter, createRoutes, useLocation, useParams } from "../../src/navigation/router";

function Shell(props: LayoutProps): NeonNode { return <main>{props.children}</main>; }
function Home(): NeonNode { return <h1>home</h1>; }
function Doc(): NeonNode { return <h1>{"doc " + (useParams().get("slug") ?? "") + useLocation()().search.toString()}</h1>; }

function plain(): Routes {
	return createRoutes([{ layout: Shell, children: [{ path: "/", component: Home }, { path: "/docs/:slug", component: Doc }] }]);
}

function stacked(): Routes {
	return createRoutes([{ path: "/", component: Home }, { path: "/docs", navigator: Stack, children: [{ path: ":slug", component: Doc }, { path: "out/away", component: Home, guard: (): GuardDecision => redirect("https://example.com/x") }] }]);
}

class Open {
	router: Router;
	history: RoutingHistory;
	root: MockNode;

	constructor(routes: Routes, url: string, state: string = "") {
		const history = createMemoryRoutingHistory({ url, state });
		const made = createRouter(routes, history);
		if (!made.ok) { throw new Error("router: " + made.error.toString()); }
		const router = made.value;
		const root: MockNode = mockNode("root");
		render(element(<RouterProvider router={router} />), mockHost(), root as unknown as HostNode);
		this.router = router;
		this.history = history;
		this.root = root;
	}

	to(url: string): void { if (!this.router.navigate(url)) { throw new Error("no route takes " + url); } flush(); }
	go(delta: int32): string { this.router.go(delta); flush(); return this.shown(); }
	shown(): string { return this.history.read().url + " " + mockToString(this.root); }
}

test "an entry of an app of plain routes stays as small after many visits as after one" {
	const app = new Open(plain(), "/");
	app.to("/docs/a");
	const first = app.history.read().state.length;
	for (let i = 0; i < 40; i += 1) { app.to(i % 2 === 0 ? "/docs/b" : "/docs/a"); }
	const after = app.history.read().state.length;
	assert after === first, first.toString() + " to " + after.toString();
	assert app.history.index() === 41, app.history.index().toString();
}

test "back and forward walk every visit to a plain route, a page visited twice and a search included" {
	const app = new Open(plain(), "/");
	for (const url of ["/docs/a", "/", "/docs/a", "/docs/a?q=1", "/docs/b"]) { app.to(url); }
	const walked: string[] = [];
	for (const delta of [-1, -1, -1, -1, -1, 3, 2]) { walked.push(app.go(delta)); }
	const page = (url: string, title: string): string => url + " <root><main><h1>" + title + "</h1></main></root>";
	assert walked.join("\n") === [
		page("/docs/a?q=1", "doc aq=1"), page("/docs/a", "doc a"), page("/", "home"), page("/docs/a", "doc a"), page("/", "home"),
		page("/docs/a", "doc a"), page("/docs/b", "doc b"),
	].join("\n"), walked.join("\n");
}

test "an entry written when plain routes kept every visit opens from its address" {
	const old = "{\"regions\":[{\"scope\":\"main\",\"state\":\"{\\\"web\\\":\\\"{\\\\\\\"nodes\\\\\\\":[]}\\\",\\\"address\\\":\\\"/docs/a\\\",\\\"document\\\":\\\"1\\\"}\"}]}";
	const app = new Open(plain(), "/docs/a", old);
	assert app.shown() === "/docs/a <root><main><h1>doc a</h1></main></root>", app.shown();
}

test "a plain route beside a Stack still brings the Stack's screens back" {
	const app = new Open(stacked(), "/");
	for (const url of ["/docs/a", "/docs/b", "/"]) { app.to(url); }
	const back = app.go(-1);
	assert back.startsWith("/docs/b ") && back.includes("doc a") && back.includes("doc b"), back;
	const before = app.go(-1);
	assert before.startsWith("/docs/a ") && !before.includes("doc b"), before;
}

test "beside a Stack too, a route opened on a redirect outside the app keeps its own address" {
	const history = createMemoryRoutingHistory({ url: "/docs/out/away", state: "" });
	const made = createRouter(stacked(), history);
	assert made.ok && history.read().url === "/docs/out/away", history.read().url;
}
