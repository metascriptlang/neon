import { RoutingError, QueryParams } from "../../src/navigation/routing";
import {
	ParamsCodec,
	GuardDecision,
	RouteDef,
	RouteEntry,
	RouteNode,
	RouteMatch,
	RouteTree,
	route,
	path,
	proceed,
	redirect,
	notFound,
	createRouteTree,
	hrefOf,
	paramsOf,
} from "../../src/navigation/route";

struct UserParams {
	id: int32;
}

function digits(text: string): Result<int32, RoutingError> {
	if (text === "" || text.length > 9) { return Result.err(RoutingError.InvalidParams); }
	let value: int32 = 0;
	for (let i: int32 = 0; i < text.byteLength(); i += 1) {
		const byte = text.byteAt(i);
		if (byte < 48 || byte > 57) { return Result.err(RoutingError.InvalidParams); }
		value = value * 10 + (byte - 48);
	}
	return Result.ok(value);
}

const userCodec: ParamsCodec<UserParams> = {
	parse: (values: Map<string, string>): Result<UserParams, RoutingError> => {
		const raw = values.get("id");
		if (raw === null) { return Result.err(RoutingError.InvalidParams); }
		const id = try digits(raw as string);
		return Result.ok({ id });
	},
	stringify: (params: UserParams): Map<string, string> => {
		const values = new Map<string, string>();
		values.set("id", String(params.id));
		return values;
	},
};

function pairs(items: string[]): Map<string, string> {
	const values = new Map<string, string>();
	for (let i: int32 = 0; i + 1 < items.length; i += 2) { values.set(items[i], items[i + 1]); }
	return values;
}

function text(values: Map<string, string>): string {
	const shown: string[] = [];
	for (const [key, value] of values) { shown.push(key + "=" + value); }
	return shown.join(";");
}

function queryOf(items: string[]): QueryParams {
	const values = new QueryParams();
	for (let i: int32 = 0; i + 1 < items.length; i += 2) { values.append(items[i], items[i + 1]); }
	return values;
}

function shown(values: QueryParams): string {
	const parts: string[] = [];
	for (const [key, value] of values.entries()) { parts.push(key + "=" + value); }
	return parts.join(";");
}

function leaf(node: RouteDef<Map<string, string>>): RouteEntry {
	return { node: node.node };
}

function matched(tree: RouteTree, address: string): RouteMatch {
	const found = tree.match(address);
	if (!found.ok) { throw new Error("no match for " + address + ": " + found.error.toString()); }
	return found.value;
}

function chainOf(tree: RouteTree, address: string): string {
	const found = tree.match(address);
	if (!found.ok) { return found.error.toString(); }
	const shown: string[] = [];
	for (const level of found.value.chain) {
		shown.push(level.path + (level.params.size > 0 ? "{" + text(level.params) + "}" : ""));
	}
	return shown.join(" > ");
}

function failure(build: () => RouteTree): string {
	try { build(); } catch (error) { return error.message; }
	return "";
}

test "nested routes join their patterns and pathless groups add no segment" {
	const app = path("app");
	const group = path(null);
	const users = path("users");
	const index = path("");
	const user = path(":id");
	const settings = path("settings");
	const tree = createRouteTree([
		leaf(path("/")),
		{ node: app.node, children: [
			{ node: group.node, children: [
				{ node: users.node, children: [
					{ node: index.node },
					{ node: user.node, children: [{ node: settings.node }] },
				] },
			] },
		] },
	]);
	assert chainOf(tree, "/") === "/";
	assert chainOf(tree, "/app/users") === "/app > /app > /app/users > /app/users";
	assert chainOf(tree, "/app/users/42/settings") ===
		"/app > /app > /app/users > /app/users/42{id=42} > /app/users/42/settings{id=42}";
	assert chainOf(tree, "/app/users/42") === "NoMatch";
	const found = matched(tree, "/APP/Users/42/settings/");
	assert found.chain.length === 5;
	assert found.chain[1].node === group.node;
	assert found.chain[4].node === settings.node;
	assert found.chain[4].path === "/app/users/42/settings";
}

test "branches rank by Solid's score, highest first" {
	const tree = createRouteTree([
		{ node: path("root").node, children: [
			leaf(path("/*")),
			leaf(path(":id")),
			{ node: path("foo").node, children: [leaf(path("bar")), leaf(path("bar/*"))] },
			leaf(path("baz/qux")),
		] },
	]);
	assert chainOf(tree, "/root/foo/bar") === "/root > /root/foo > /root/foo/bar";
	assert chainOf(tree, "/root/baz/qux") === "/root > /root/baz/qux";
	assert chainOf(tree, "/root/foo/bar/x") === "/root > /root/foo > /root/foo/bar";
	assert chainOf(tree, "/root/abc") === "/root > /root/abc{id=abc}";
	assert chainOf(tree, "/root/a/b") === "/root > /root";
}

test "a tie in score goes to the route whose segments are more static, in any order" {
	const orders: string[] = [];
	for (let pass: int32 = 0; pass < 2; pass += 1) {
		const splat = path("a/*rest");
		const param = path(":x");
		const deep = path("a/b/*tail");
		const mixed = path("a/:y");
		const entries: RouteEntry[] = pass === 0
			? [leaf(param), leaf(mixed), leaf(splat), leaf(deep)]
			: [leaf(deep), leaf(splat), leaf(mixed), leaf(param)];
		const tree = createRouteTree(entries);
		assert matched(tree, "/a").chain[0].node === splat.node;
		assert matched(tree, "/z").chain[0].node === param.node;
		assert matched(tree, "/a/b").chain[0].node === deep.node;
		assert matched(tree, "/a/c").chain[0].node === mixed.node;
		orders.push(
			chainOf(tree, "/a") + "|" + chainOf(tree, "/a/b") + "|" + chainOf(tree, "/a/c"),
		);
	}
	assert orders[0] === orders[1];
	assert orders[0] === "/a{rest=}|/a/b{tail=}|/a/c{y=c}";
}

test "a route whose codec refuses the params falls through to the next one" {
	const byId = route<UserParams>(":id", { params: userCodec });
	const bySlug = path(":slug");
	const tree = createRouteTree([
		{ node: path("users").node, children: [{ node: byId.node }, leaf(bySlug)] },
	]);
	const numeric = matched(tree, "/users/42");
	assert numeric.chain[1].node === byId.node;
	const typed = paramsOf<UserParams, void>(byId, numeric);
	assert typed.ok;
	if (typed.ok) { assert typed.value.id === 42; }
	const named = matched(tree, "/users/ada");
	assert named.chain[1].node === bySlug.node;
	assert text(named.chain[1].params) === "slug=ada";
	const absent = paramsOf<UserParams, void>(byId, named);
	assert !absent.ok;
	if (!absent.ok) { assert absent.error === RoutingError.NoMatch; }
	const onlyTyped = route<UserParams>("users/:id", { params: userCodec });
	const only = createRouteTree([{ node: onlyTyped.node }]);
	assert chainOf(only, "/users/ada") === "NoMatch";
	const person = route<UserParams>("people/:id", { params: userCodec });
	const profile = path("");
	const byName = path("people/:name");
	const nested = createRouteTree([{ node: person.node, children: [leaf(profile)] }, leaf(byName)]);
	assert matched(nested, "/people/7").chain[1].node === profile.node;
	assert matched(nested, "/people/ada").chain[0].node === byName.node;
}

test "two routes of the same shape are refused, naming both" {
	const message = failure((): RouteTree => createRouteTree([
		{ node: path("a").node, children: [leaf(path(":x"))] },
		leaf(path("/A/:y")),
	]));
	assert message === "routing: \"/a/:x\" and \"/A/:y\" match the same addresses";
	const optional = failure((): RouteTree => createRouteTree([
		leaf(path("blog/:page?")),
		leaf(path("blog")),
	]));
	assert optional === "routing: \"/blog/:page?\" and \"/blog\" match the same addresses";
	const shadowed = failure((): RouteTree => createRouteTree([
		leaf(path("users/:slug")),
		{ node: route<UserParams>("users/:id", { params: userCodec }).node },
	]));
	assert shadowed === "routing: \"/users/:slug\" and \"/users/:id\" match the same addresses";
}

test "param names that differ only by non-word symbols are refused, naming both" {
	const message = failure((): RouteTree => createRouteTree([
		{ node: path("posts/:post-id").node, children: [leaf(path(":postid"))] },
	]));
	assert message === "routing: the param names \"post-id\" of \"/posts/:post-id\" and " +
		"\"postid\" of \"/posts/:post-id/:postid\" differ only by non-word symbols";
	const repeated = failure((): RouteTree => createRouteTree([
		{ node: path(":id").node, children: [leaf(path("x/:id"))] },
	]));
	assert repeated === "routing: \"/:id\" and \"/:id/x/:id\" both name the param \"id\"";
}

test "a splat that is not the last segment is refused, naming both routes" {
	const message = failure((): RouteTree => createRouteTree([
		{ node: path("files/*rest").node, children: [leaf(path("x"))] },
	]));
	assert message === "routing: the splat of \"/files/*rest\" is not the last segment of " +
		"\"/files/*rest/x\"";
	const inside = failure((): RouteTree => createRouteTree([leaf(path("a/*rest/b"))]));
	assert inside === "routing: the splat of \"/a/*rest/b\" is not its last segment";
}

test "two splats at one level are refused, naming both" {
	const message = failure((): RouteTree => createRouteTree([
		{ node: path("docs").node, children: [leaf(path("*")), leaf(path("*rest"))] },
	]));
	assert message === "routing: \"/docs/*\" and \"/docs/*rest\" match the same addresses";
}

test "the same route node used twice is refused, naming both places" {
	const shared = path("x");
	const message = failure((): RouteTree => createRouteTree([
		{ node: path("a").node, children: [leaf(shared)] },
		{ node: path(null).node, children: [{ node: path("b").node, children: [leaf(shared)] }] },
	]));
	assert message === "routing: one route is declared at \"/a/x\" and at \"/b/x\"";
}

test "guards run root to leaf and the first decision that is not continue wins" {
	let seen: int32 = 0;
	const account = path("account", {
		guard: (params: Map<string, string>, found: RouteMatch): GuardDecision => {
			return found.search.get("session") === null ? redirect("/login") : proceed();
		},
	});
	const user = route<UserParams>("users/:id", {
		params: userCodec,
		guard: (params: UserParams, found: RouteMatch): GuardDecision => {
			seen = params.id;
			if (params.id === 0) { return notFound(); }
			return params.id === 1 ? redirect("/account/users/2", 308) : proceed();
		},
	});
	const fallback = path("*", { status: 404 });
	const tree = createRouteTree([
		{ node: account.node, children: [{ node: user.node }] },
		leaf(fallback),
	]);
	const passed = tree.resolve("/account/users/7?session=s");
	assert passed.ok;
	if (passed.ok) {
		assert passed.value.status === 200;
		assert passed.value.redirect === null;
		assert passed.value.match.chain[1].node === user.node;
	}
	assert seen === 7;
	const login = tree.resolve("/account/users/7");
	assert login.ok;
	if (login.ok) {
		assert login.value.status === 307;
		assert login.value.redirect === "/login";
	}
	const moved = tree.resolve("/account/users/1?session=s");
	assert moved.ok;
	if (moved.ok) {
		assert moved.value.status === 308;
		assert moved.value.redirect === "/account/users/2";
	}
	const missing = tree.resolve("/account/users/0?session=s");
	assert missing.ok;
	if (missing.ok) {
		assert missing.value.status === 404;
		assert missing.value.redirect === null;
		assert missing.value.match.chain[0].node === fallback.node;
	}
	const alone = createRouteTree([{ node: account.node, children: [{ node: user.node }] }]);
	const refused = alone.resolve("/account/users/0?session=s");
	assert !refused.ok;
	if (!refused.ok) { assert refused.error === RoutingError.NoMatch; }
	const unknown = tree.resolve("/nothing/here");
	assert unknown.ok;
	if (unknown.ok) {
		assert unknown.value.status === 404;
		assert unknown.value.redirect === null;
		assert text(unknown.value.match.chain[0].params) === "";
	}
}

test "typed and untyped hrefs round-trip through the tree" {
	const user = route<UserParams>(":id", { params: userCodec });
	const slug = path(":slug");
	const blog = path("blog/:page?");
	const files = path("files/*path");
	const tree = createRouteTree([
		{ node: path("users").node, children: [{ node: user.node }, leaf(slug)] },
		leaf(blog),
		leaf(files),
	]);
	const typed = hrefOf<UserParams, void>(tree, user, { id: 42 }, queryOf(["tab", "a b"]));
	assert typed.ok;
	if (typed.ok) {
		assert typed.value === "/users/42?tab=a%20b";
		const back = paramsOf<UserParams, void>(user, matched(tree, typed.value));
		assert back.ok;
		if (back.ok) { assert back.value.id === 42; }
		assert matched(tree, typed.value).search.get("tab") === "a b";
	}
	const untyped = hrefOf<Map<string, string>, void>(
		tree,
		slug,
		pairs(["slug", "ada lovelace/1"]),
		queryOf([]),
	);
	assert untyped.ok;
	if (untyped.ok) {
		assert untyped.value === "/users/ada%20lovelace%2F1";
		assert text(matched(tree, untyped.value).chain[1].params) === "slug=ada lovelace/1";
	}
	const first = hrefOf<Map<string, string>, void>(tree, blog, pairs([]), queryOf([]));
	assert first.ok;
	if (first.ok) { assert first.value === "/blog"; }
	const second = hrefOf<Map<string, string>, void>(tree, blog, pairs(["page", "2"]), queryOf([]));
	assert second.ok;
	if (second.ok) { assert chainOf(tree, second.value) === "/blog/2{page=2}"; }
	const nested = hrefOf<Map<string, string>, void>(tree, files, pairs(["path", "a b/c"]), queryOf([]));
	assert nested.ok;
	if (nested.ok) {
		assert nested.value === "/files/a%20b/c";
		assert chainOf(tree, nested.value) === "/files{path=a b/c}";
	}
	const missing = hrefOf<Map<string, string>, void>(tree, slug, pairs([]), queryOf([]));
	assert !missing.ok;
	if (!missing.ok) { assert missing.error === RoutingError.InvalidParams; }
	const outside = hrefOf<Map<string, string>, void>(tree, path("x"), pairs([]), queryOf([]));
	assert !outside.ok;
	if (!outside.ok) { assert outside.error === RoutingError.NoMatch; }
}

test "a repeated query key keeps every value in order, and get reads the first as URLSearchParams does" {
	const tree = createRouteTree([leaf(path("search"))]);
	const found = matched(tree, "/search?tag=a&q=x&tag=b&tag=").search;
	assert found.get("tag") === "a";
	assert found.getAll("tag").join(",") === "a,b,";
	assert found.getAll("q").length === 1;
	assert found.getAll("missing").length === 0;
	assert found.get("missing") === null;
	assert found.has("tag") && !found.has("missing");
}

test "a bare query key is present with the empty value" {
	const tree = createRouteTree([leaf(path("search"))]);
	const found = matched(tree, "/search?flag&other=1").search;
	assert found.has("flag");
	assert found.get("flag") === "";
	assert found.getAll("flag").length === 1;
}

test "hrefOf writes a repeated query key once per value and the address parses back to the same values" {
	const target = path("search");
	const again = createRouteTree([leaf(target)]);
	const href = hrefOf<Map<string, string>, void>(again, target, pairs([]), queryOf(["tag", "a", "q", "x y", "tag", "b"]));
	assert href.ok;
	if (href.ok) {
		assert href.value === "/search?tag=a&q=x%20y&tag=b", href.value;
		assert shown(matched(again, href.value).search) === "tag=a;q=x y;tag=b";
	}
}

test "search parses the way URLSearchParams does and the hash is kept" {
	const tree = createRouteTree([leaf(path("foo/bar")), leaf(path("search"))]);
	const plain = matched(tree, "/foo/bar?hello=world&fizz=buzz");
	assert shown(plain.search) === "hello=world;fizz=buzz";
	assert plain.hash === "";
	const spaced = matched(tree, "/foo/bar?hello+world=bar+baz");
	assert shown(spaced.search) === "hello world=bar baz";
	const mixed = matched(tree, "/search?q=a+b&x=%2B1&q=second&flag&=empty&&#top?x=1");
	assert shown(mixed.search) === "q=a b;x=+1;q=second;flag=;=empty";
	assert mixed.hash === "top?x=1";
	assert chainOf(tree, "/search#a") === "/search";
	assert shown(matched(tree, "/search?x=%ZZ").search) === "x=%ZZ";
	assert chainOf(tree, "/search/%E0") === "InvalidAddress";
}

test "static paths list every leaf without params and expand the enumerated ones" {
	const posts = path("posts/:slug", {
		paths: (): Map<string, string>[] => [pairs(["slug", "a"]), pairs(["slug", "b c"])],
	});
	const users = route<UserParams>("users/:id", {
		params: userCodec,
		paths: (): UserParams[] => [{ id: 1 }, { id: 2 }],
	});
	const tree = createRouteTree([
		leaf(path("/")),
		{ node: path(null).node, children: [leaf(path("about")), leaf(path("blog/:page?"))] },
		leaf(posts),
		{ node: users.node },
		leaf(path("drafts/:id")),
		leaf(path("*", { status: 404 })),
	]);
	const listed = tree.staticPaths();
	assert listed.ok;
	if (listed.ok) {
		assert listed.value.join(" ") === "/ /about /blog /posts/a /posts/b%20c /users/1 /users/2";
	}
}

function adversarial(): RouteEntry[] {
	const entries: RouteEntry[] = [
		leaf(path("*")),
		leaf(path("a/*rest")),
		{ node: route<UserParams>(":id", { params: userCodec }).node },
		leaf(path(":slug")),
		leaf(path("a/:y")),
		leaf(path("a/b/*tail")),
		leaf(path("A/b")),
		leaf(path("/")),
		leaf(path(":lang?/about")),
		leaf(path("x/:p?/:q?")),
		leaf(path("café")),
		leaf(path("日本/:town")),
		leaf(path("sp ace")),
		leaf(path("100%")),
		leaf(path("%zz")),
		leaf(path("a%20b")),
		leaf(path("trail/")),
		leaf(path("//lead")),
		leaf(path("q[1]\"")),
		leaf(path("-_.!~$&'()*+,:;=@")),
	];
	const group: RouteEntry[] = [leaf(path("")), leaf(path(":tab")), leaf(path("new"))];
	entries.push({ node: path("g").node, children: [{ node: path(null).node, children: group }] });
	return entries;
}

function holds(entry: RouteEntry, node: RouteNode): boolean {
	return entry.node === node || (entry.children ?? []).some((child: RouteEntry): boolean => holds(child, node));
}

function rankedAt(tree: RouteTree, entries: RouteEntry[], address: string): string {
	const absent: RouteNode[] = [];
	const shown: string[] = [];
	while (true) {
		const found = tree.resolve(address, absent);
		if (!found.ok) {
			if (absent.length === 0 || found.error !== RoutingError.NoMatch) { shown.push(found.error.toString()); }
			return shown.join(" > ");
		}
		const last = found.value.match.chain[found.value.match.chain.length - 1];
		const top = entries.find((entry: RouteEntry): boolean => holds(entry, last.node));
		const outer = top!.node === last.node ? "" : top!.node.pattern! + "/";
		shown.push(outer + last.node.pattern! + (last.params.size > 0 ? "{" + text(last.params) + "}" : ""));
		absent.push(last.node);
	}
}

const RANKED: [string, string][] = [
	["", "/ > *"],
	["/", "/ > *"],
	["//", "NoMatch"],
	["/a", "a/*rest{rest=} > :slug{slug=a} > *"],
	["/a/", "a/*rest{rest=} > :slug{slug=a} > *"],
	["/a//b", "NoMatch"],
	["/A/B", "A/b > a/b/*tail{tail=} > a/:y{y=B} > a/*rest{rest=B} > *"],
	["/a/b/c/d/", "a/b/*tail{tail=c/d} > a/*rest{rest=b/c/d} > *"],
	["/a/b?x=1#h", "A/b > a/b/*tail{tail=} > a/:y{y=b} > a/*rest{rest=b} > *"],
	["/7", ":id{id=7} > :slug{slug=7} > *"],
	["/seven", ":slug{slug=seven} > *"],
	["/7/8", "*"],
	["/about", ":lang?/about > :slug{slug=about} > *"],
	["/vi/about", ":lang?/about{lang=vi} > *"],
	["/x", "x/:p?/:q? > :slug{slug=x} > *"],
	["/x/1", "x/:p?/:q?{p=1} > *"],
	["/x/1/2", "x/:p?/:q?{p=1;q=2} > *"],
	["/x/1/2/3", "*"],
	["/x//2", "NoMatch"],
	["/café", ":slug{slug=café} > *"],
	["/caf%C3%A9", "café > :slug{slug=café} > *"],
	["/caf%c3%a9", "café > :slug{slug=café} > *"],
	["/CAFÉ", ":slug{slug=CAFÉ} > *"],
	["/日本/x", "*"],
	["/%E6%97%A5%E6%9C%AC/%E4%BA%AC", "日本/:town{town=京} > *"],
	["/sp ace", ":slug{slug=sp ace} > *"],
	["/sp%20ace", "sp ace > :slug{slug=sp ace} > *"],
	["/100%25", "100% > :slug{slug=100%} > *"],
	["/100%", "InvalidAddress"],
	["/%zz", "InvalidAddress"],
	["/%25zz", "%zz > :slug{slug=%zz} > *"],
	["/%25ZZ", "%zz > :slug{slug=%ZZ} > *"],
	["/a%20b", ":slug{slug=a b} > *"],
	["/a%2520b", "a%20b > :slug{slug=a%20b} > *"],
	["/a%2Fb", ":slug{slug=a/b} > *"],
	["/trail", "trail/ > :slug{slug=trail} > *"],
	["/trail/", "trail/ > :slug{slug=trail} > *"],
	["/lead", "//lead > :slug{slug=lead} > *"],
	["//lead", "NoMatch"],
	["/q%5B1%5D%22", "q[1]\" > :slug{slug=q[1]\"} > *"],
	["/-_.!~$&'()*+,:;=@", "-_.!~$&'()*+,:;=@ > :slug{slug=-_.!~$&'()*+,:;=@} > *"],
	["/%F0%9F", "InvalidAddress"],
	["/%", "InvalidAddress"],
	["/g", "g/ > :slug{slug=g} > *"],
	["/g/new", "g/new > g/:tab{tab=new} > *"],
	["/g/other", "g/:tab{tab=other} > *"],
];

test "every address meets the routes of a mixed table in one order: static, param, splat, then as declared" {
	const entries = adversarial();
	const tree = createRouteTree(entries);
	for (const [address, expected] of RANKED) {
		const shown = rankedAt(tree, entries, address);
		assert shown === expected, address + " meets " + shown;
	}
	const listed = tree.staticPaths();
	assert listed.ok;
	if (listed.ok) {
		assert listed.value.join(" ") === "/A/b / /about /x /caf%C3%A9 /sp%20ace /100%25 /%25zz /a%2520b /trail /lead /q%5B1%5D%22 /-_.!~$&'()*+,:;=@ /g /g/new", listed.value.join(" ");
	}
}

test "routes of one shape are tried in the order they are declared, whatever stands between them" {
	const entries: RouteEntry[] = [];
	const expected: string[] = [];
	for (let i: int32 = 0; i < 40; i += 1) {
		entries.push({ node: route<UserParams>(":id", { params: userCodec, status: 200 + i }).node });
		entries.push(leaf(path("s" + i)));
		expected.push(String(200 + i));
	}
	const last = path(":slug", { status: 299 });
	entries.push(leaf(last));
	const tree = createRouteTree(entries);
	const absent: RouteNode[] = [];
	const statuses: string[] = [];
	for (let i: int32 = 0; i < 40; i += 1) {
		const found = tree.resolve("/7", absent);
		assert found.ok;
		if (found.ok) {
			statuses.push(String(found.value.status));
			absent.push(found.value.match.chain[0].node);
		}
	}
	assert statuses.join(" ") === expected.join(" "), statuses.join(" ");
	assert matched(tree, "/S39").chain[0].node === entries[79].node;
	assert matched(tree, "/ada").chain[0].node === last.node;
}

test "an empty table matches nothing, and one route only itself" {
	const none = createRouteTree([]);
	assert chainOf(none, "/") === "NoMatch";
	assert chainOf(none, "/a") === "NoMatch";
	const nothing = none.staticPaths();
	assert nothing.ok && nothing.value.length === 0;
	const one = createRouteTree([leaf(path("a"))], "/base/");
	assert chainOf(one, "/base/A/") === "/base/a";
	assert chainOf(one, "/a") === "NoMatch";
	assert chainOf(one, "/base") === "NoMatch";
}

test "with several conflicts the first one declared is named" {
	const typed = (pattern: string): RouteEntry => ({ node: route<UserParams>(pattern, { params: userCodec }).node });
	const shapes = failure((): RouteTree => createRouteTree([
		typed("u/:a"), leaf(path("z")), leaf(path("u/:b")), leaf(path("w")), typed("U/:c"), leaf(path("u/:d")), leaf(path("Z")),
	]));
	assert shapes === "routing: \"/u/:b\" and \"/U/:c\" match the same addresses", shapes;
	const expanded = failure((): RouteTree => createRouteTree([
		leaf(path("é")), leaf(path(":a?/:b?")), leaf(path("c%")), leaf(path(":x/:y")), leaf(path("")),
	]));
	assert expanded === "routing: \"/:a?/:b?\" and \"/:x/:y\" match the same addresses", expanded;
	const twice = path("t/:id");
	const reused = failure((): RouteTree => createRouteTree([
		leaf(path("same")), leaf(path("same")), leaf(twice), { node: path("n/:id").node, children: [leaf(twice)] },
	]));
	assert reused === "routing: one route is declared at \"/t/:id\" and at \"/n/:id/t/:id\"", reused;
	const itself = path("own");
	const inner = failure((): RouteTree => createRouteTree([{ node: itself.node, children: [leaf(itself)] }]));
	assert inner === "routing: one route is declared at \"/own\" and at \"/own/own\"", inner;
}
