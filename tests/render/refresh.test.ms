import { createSignal } from "../../src/core/signal";
import { createEffect } from "../../src/core/effect";
import { Cleanup } from "../../src/core/types";
import { Host, HostNode, NeonNode } from "../../src/render/hostTypes";
import { MockNode, mockNode, mockHost, render, fireEvent, mockToString } from "../../src/render/host";
import { place } from "../../src/render/reconcile";
import { flush } from "../../src/core/runtime";
import { onCleanup } from "../../src/core/cleanup";
import { onSettled } from "../../src/core/effect";
import {
	refreshTemplate0,
	refreshRegion,
	refreshComponent0,
	refreshBoundary0,
	refreshModule,
	refreshReads,
	refreshDeclared,
	refreshAfterReload,
	refreshDependency,
	refreshReset,
} from "../../src/render/refresh";
import { addEvent } from "../../src/render/hostEvents";

interface CounterRegionProps {
	count: () => number;
	onInc: () => void;
}

function appendText(host: Host, parent: HostNode, before: HostNode | null, s: string): void {
	place(host, parent, host.createText(s), before);
}

function appendDyn(host: Host, parent: HostNode, before: HostNode | null, get: () => string): void {
	const t = host.createText("");
	place(host, parent, t, before);
	createEffect<string>(
		(p: string | null): string => get(),
		(value: string, p: string | null): Cleanup | null => { host.setText(t, value); return null; },
	);
}

function counterTemplate(label: string): (props: CounterRegionProps) => NeonNode {
	return (props: CounterRegionProps): NeonNode => {
		return (host: Host, parent: HostNode, before: HostNode | null): void => {
			appendText(host, parent, before, label);
			appendDyn(host, parent, before, (): string => props.count().toString());
			const button = host.createElement("button");
			place(host, parent, button, before);
			addEvent(host, button, "onPress", (): void => { props.onInc(); });
		};
	};
}

function counterSetup(): CounterRegionProps {
	return { count: (): number => 0, onInc: (): void => {} };
}

function counterRegion(id: string, sig: string, label: string): void {
	refreshTemplate0("app.ms", id, counterTemplate(label), (): string => sig, counterSetup);
}

function mountCounter(id: string, props: CounterRegionProps): NeonNode {
	return refreshRegion("app.ms", id, counterTemplate("unregistered:"), (): string => "", props);
}

function unit(): boolean {
	return false;
}

test "refresh: template rebuild keeps the owning signal at its live value" {
	refreshReset();
	const [count, setCount] = createSignal(0);
	const props: CounterRegionProps = {
		count: (): number => count(),
		onInc: (): void => { setCount(count() + 1); },
	};
	counterRegion("r0", "v1", "old:");
	const root: MockNode = mockNode("root");
	const dispose = render(mountCounter("r0", props), mockHost(), root as unknown as HostNode);

	assert mockToString(root.children[0]) === "old:", "v1 label";
	assert mockToString(root.children[1]) === "0", "count 0";
	for (let i = 0; i < 8; i += 1) { fireEvent(root.children[2], "onPress"); flush(); }
	assert mockToString(root.children[1]) === "8", "count 8 after clicks";

	counterRegion("r0", "v2", "new:");
	const summary = refreshModule("app.ms");
	assert summary.rebuilt === 1 && summary.remounted === 0, "one region rebuilt";
	assert mockToString(root.children[0]) === "new:", "v2 label after rebuild";
	assert mockToString(root.children[1]) === "8", "count survives the rebuild";

	fireEvent(root.children[2], "onPress");
	flush();
	assert mockToString(root.children[1]) === "9", "no duplicated subscription: one click is +1";
	dispose();
}

test "refresh: same signature re-registration keeps the mounted view" {
	refreshReset();
	const [count] = createSignal(3);
	counterRegion("r0", "v1", "old:");
	const root: MockNode = mockNode("root");
	const dispose = render(mountCounter("r0", { count: (): number => count(), onInc: (): void => {} } as CounterRegionProps), mockHost(), root as unknown as HostNode);
	counterRegion("r0", "v1", "new:");
	const summary = refreshModule("app.ms");
	assert summary.rebuilt === 0, "same sig means no rebuild";
	assert mockToString(root.children[0]) === "old:", "mounted view keeps its generation";
	dispose();
}

test "refresh: component remount resets only that boundary's local state" {
	refreshReset();
	let version = 1;
	const makeComp = (): () => NeonNode => {
		return (): NeonNode => {
			const [c, setC] = createSignal(0);
			return (host: Host, parent: HostNode, before: HostNode | null): void => {
				appendText(host, parent, before, "v" + version.toString() + ":");
				appendDyn(host, parent, before, (): string => c().toString());
				const button = host.createElement("button");
				place(host, parent, button, before);
				addEvent(host, button, "onPress", (): void => { setC(c() + 1); });
			};
		};
	};
	refreshComponent0("app.ms", "Counter", makeComp(), (): string => "s" + version.toString());
	const [sibling] = createSignal(5);
	const sib = (unused: boolean): NeonNode => {
		return (host: Host, parent: HostNode, before: HostNode | null): void => {
			appendText(host, parent, before, "sib:");
			appendDyn(host, parent, before, (): string => sibling().toString());
		};
	};
	refreshTemplate0("app.ms", "sib", sib, (): string => "s1", unit);

	const root: MockNode = mockNode("root");
	const signature = (): string => "s" + version.toString();
	const boundary = refreshBoundary0("app.ms", "Counter", makeComp(), signature);
	const dispose = render((host: Host, parent: HostNode, before: HostNode | null): void => {
		boundary(host, parent, null);
		refreshRegion("app.ms", "sib", sib, (): string => "s1", false)(host, parent, null);
	}, mockHost(), root as unknown as HostNode);

	assert mockToString(root.children[0]) === "v1:", "v1 component label";
	for (let i = 0; i < 4; i += 1) { fireEvent(root.children[2], "onPress"); flush(); }
	assert mockToString(root.children[1]) === "4", "local count 4";

	version = 2;
	refreshComponent0("app.ms", "Counter", makeComp(), (): string => "s" + version.toString());
	const summary = refreshModule("app.ms");
	assert summary.remounted === 1 && summary.rebuilt === 0, "one boundary remounted";
	assert mockToString(root.children[0]) === "v2:", "new component code runs";
	assert mockToString(root.children[1]) === "0", "local state reset at the boundary";
	assert mockToString(root.children[4]) === "sib:" && mockToString(root.children[5]) === "5", "sibling state survives the remount";
	dispose();
}

test "refresh: another module's instances are untouched" {
	refreshReset();
	counterRegion("r0", "v1", "old:");
	const root: MockNode = mockNode("root");
	const dispose = render(mountCounter("r0", { count: (): number => 1, onInc: (): void => {} } as CounterRegionProps), mockHost(), root as unknown as HostNode);
	const summary = refreshModule("other.ms");
	assert summary.rebuilt === 0 && summary.kept === 0, "only the named module patches";
	dispose();
}

test "refresh: disposal drops instance records" {
	refreshReset();
	counterRegion("r0", "v1", "old:");
	const root: MockNode = mockNode("root");
	const dispose = render(mountCounter("r0", { count: (): number => 1, onInc: (): void => {} } as CounterRegionProps), mockHost(), root as unknown as HostNode);
	dispose();
	counterRegion("r0", "v2", "new:");
	const summary = refreshModule("app.ms");
	assert summary.rebuilt === 0 && summary.remounted === 0, "disposed regions are not patched";
}

test "refresh: remounting a fragment boundary removes its nested regions" {
	refreshReset();
	const [value, setValue] = createSignal(1);
	let effectRuns = 0;
	const child = (unused: boolean): NeonNode => {
		return (host: Host, parent: HostNode, before: HostNode | null): void => {
			const node = host.createText("");
			place(host, parent, node, before);
			createEffect<number>(
				(p: number | null): number => value(),
				(seen: number, p: number | null): Cleanup | null => {
					effectRuns += 1;
					host.setText(node, "value:" + seen.toString());
					return null;
				},
			);
		};
	};
	const childSig = (): string => "child";
	refreshTemplate0("nested.ms", "child", child, childSig, unit);
	const component = (): NeonNode => refreshRegion("nested.ms", "child", child, childSig, false);
	refreshComponent0("nested.ms", "parent", component, (): string => "1");
	const root = mockNode("root");
	const dispose = render((host: Host, parent: HostNode, before: HostNode | null): void => {
		refreshBoundary0("nested.ms", "parent", component, (): string => "1")(host, parent, before);
		place(host, parent, host.createText("|sibling"), before);
	}, mockHost(), root as HostNode);
	for (let generation = 2; generation <= 4; generation += 1) {
		const signature = generation.toString();
		refreshComponent0("nested.ms", "parent", component, (): string => signature);
		refreshModule("nested.ms");
		assert mockToString(root) === "<root>value:1|sibling</root>", "nested fragment is replaced, not left beside its replacement";
		const before = effectRuns;
		setValue(generation);
		flush();
		assert effectRuns === before + 1, "only the surviving nested effect runs";
		setValue(1);
		flush();
	}
	dispose();
	const before = effectRuns;
	setValue(9);
	flush();
	assert effectRuns === before, "final disposal also cleans the refreshed nested effect";
}

test "refresh: a rebuild that throws is retried by the next refresh" {
	refreshReset();
	let failing = false;
	let signature = "1";
	const sigFn = (): string => signature;
	const tmpl = (unused: boolean): NeonNode => {
		return (host: Host, parent: HostNode, before: HostNode | null): void => {
			if (failing) { throw "boom"; }
			appendText(host, parent, before, "ok" + signature);
		};
	};
	refreshTemplate0("retry.ms", "t", tmpl, sigFn, unit);
	const root = mockNode("root");
	const dispose = render(refreshRegion("retry.ms", "t", tmpl, sigFn, false), mockHost(), root as HostNode);
	failing = true;
	signature = "2";
	refreshModule("retry.ms");
	assert mockToString(root).indexOf("retry.ms#t did not mount: boom") >= 0, "the failing rebuild shows why: " + mockToString(root);
	failing = false;
	const summary = refreshModule("retry.ms");
	assert summary.rebuilt === 1, "the failed rebuild is retried, not kept";
	assert mockToString(root) === "<root>ok2</root>", "got " + mockToString(root);
	dispose();
}

test "refresh: a reloaded dependency rebuilds the templates registered as reading it" {
	refreshReset();
	let word = "apples";
	const tmpl = (unused: boolean): NeonNode => {
		return (host: Host, parent: HostNode, before: HostNode | null): void => {
			appendText(host, parent, before, word);
		};
	};
	const sigFn = (): string => "1";
	refreshTemplate0("dep.ms", "t", tmpl, sigFn, unit);
	const root = mockNode("root");
	const dispose = render(refreshRegion("dep.ms", "t", tmpl, sigFn, false), mockHost(), root as HostNode);
	refreshReads("dep.ms", "t", ["app/words", "word"]);
	word = "pears";
	assert refreshDependency("app/other").rebuilt === 0, "an unrelated module rebuilds nothing";
	assert mockToString(root) === "<root>apples</root>", "untouched: " + mockToString(root);
	const summary = refreshDependency("app/words");
	assert summary.rebuilt === 1 && summary.remounted === 0, "the reading template is rebuilt";
	assert mockToString(root) === "<root>pears</root>", "got " + mockToString(root);
	dispose();
}

test "refresh: a reloaded module rebuilds only what reads a declaration that changed there" {
	refreshReset();
	const sigFn = (): string => "1";
	const ran: string[] = [];
	const region = (id: string, reads: string[]): NeonNode => {
		const tmpl = (unused: boolean): NeonNode => (host: Host, parent: HostNode, before: HostNode | null): void => { ran.push(id); };
		refreshTemplate0("app.ms", id, tmpl, sigFn, unit);
		refreshReads("app.ms", id, reads);
		return refreshRegion("app.ms", id, tmpl, sigFn, false);
	};
	refreshDeclared("duel", (): string[][] => [["", "class A"], ["SILENCE", "1"], ["duelPace", "calls pace", "pace", "pace"]]);
	refreshDeclared("pace", (): string[][] => [["", ""], ["pace", "calls place", "pace", "place"], ["place", "v1", "std/a", "x"], ["row", "r"]]);
	const silence = region("silence", ["duel", "SILENCE"]);
	const paced = region("paced", ["duel", "duelPace"]);
	const dispose = render((host: Host, parent: HostNode, before: HostNode | null): void => {
		silence(host, parent, before);
		paced(host, parent, before);
	}, mockHost(), mockNode("root") as HostNode);
	let revision = 0;
	const reload = (module: string, declared: string[][]): string => {
		ran.length = 0;
		revision += 1;
		refreshAfterReload(module + ".ms", revision.toString(), module, false, declared);
		return ran.slice(0).sort().join(" ");
	};
	const pace = (place: string, from: string, row: string): string[][] =>
		[["", ""], ["pace", "calls place", "pace", "place"], ["place", place, from, "x"], ["row", row]];
	assert reload("pace", pace("v1", "std/a", "r2")) === "", "nothing shown reads row: " + ran.join(" ");
	assert reload("pace", pace("v2", "std/a", "r2")) === "paced", "place behind pace: " + ran.join(" ");
	assert reload("pace", pace("v2", "std/b", "r2")) === "paced", "the package place takes x from: " + ran.join(" ");
	const duel = (rest: string, silence: string): string[][] => [["", rest], ["SILENCE", silence], ["duelPace", "calls pace", "pace", "pace"]];
	assert reload("duel", duel("class A", "2")) === "silence", "the constant: " + ran.join(" ");
	assert reload("duel", duel("class B", "2")) === "paced silence", "a class runs without being named: " + ran.join(" ");
	dispose();
}

test "refresh: a mended save shows after an uncaught error halted the updates, and what waited beside it goes on" {
	refreshReset();
	const [count, setCount] = createSignal(0);
	const shows = (label: string, breaks: boolean): (() => NeonNode) => (): NeonNode => (host: Host, parent: HostNode, before: HostNode | null): void => {
		const t = host.createText("");
		place(host, parent, t, before);
		createEffect<number>(
			(p: number | null): number => count(),
			(value: number, p: number | null): Cleanup | null => {
				if (breaks && value === 1) { throw new Error("broken on purpose"); }
				host.setText(t, label + value.toString());
				return null;
			},
		);
	};
	refreshComponent0("app.ms", "App", shows("v1:", true), (): string => "v1");
	const root: MockNode = mockNode("root");
	const dispose = render((host: Host, parent: HostNode, before: HostNode | null): void => {
		refreshBoundary0("app.ms", "App", shows("v1:", true), (): string => "")(host, parent, before);
		appendDyn(host, parent, before, (): string => " beside:" + count().toString());
	}, mockHost(), root as unknown as HostNode);
	let thrown = "";
	try { setCount(1); flush(); } catch (e) { thrown = e.message; }
	assert thrown === "broken on purpose", `nothing took the error: ${thrown}`;
	refreshComponent0("app.ms", "App", shows("v2:", false), (): string => "v2");
	const summary = refreshModule("app.ms");
	assert summary.remounted === 1 && mockToString(root) === "<root>v2:1 beside:1</root>", mockToString(root);
	setCount(2);
	flush();
	assert mockToString(root) === "<root>v2:2 beside:2</root>", mockToString(root);
	dispose();
}

// One holder at a time, as a file lock: a second taker is refused until the first lets go.
class Lease {
	holder: string = "";
	log: string[] = [];

	take(who: string): void {
		if (this.holder !== "") {
			this.log.push(who + " refused");
			return;
		}
		this.holder = who;
		this.log.push(who + " holds");
	}

	drop(who: string): void {
		if (this.holder !== who) { return; }
		this.holder = "";
		this.log.push(who + " let go");
	}
}

function leaseAcrossRefresh(hold: (lease: Lease, who: string) => void): string {
	refreshReset();
	const lease = new Lease();
	const make = (who: string): () => NeonNode => (): NeonNode => {
		hold(lease, who);
		return (host: Host, parent: HostNode, before: HostNode | null): void => { appendText(host, parent, before, who); };
	};
	refreshComponent0("app.ms", "Client", make("old"), (): string => "s1");
	const root: MockNode = mockNode("root");
	const dispose = render(refreshBoundary0("app.ms", "Client", make("old"), (): string => "s1"), mockHost(), root as unknown as HostNode);
	flush();
	refreshComponent0("app.ms", "Client", make("new"), (): string => "s2");
	refreshModule("app.ms");
	flush();
	const after = lease.log.join(", ");
	dispose();
	flush();
	return lease.holder === "" ? after : after + ", still held by " + lease.holder;
}

test "refresh: what one holder at a time may have is taken once the old run let go, when onSettled takes it" {
	const settled = leaseAcrossRefresh((lease: Lease, who: string): void => {
		onSettled((): Cleanup | null => {
			lease.take(who);
			return (): void => { lease.drop(who); };
		});
	});
	assert settled === "old holds, old let go, new holds", settled;
}

test "refresh: a component's body runs before the old run lets go, as a memo's does" {
	const body = leaseAcrossRefresh((lease: Lease, who: string): void => {
		lease.take(who);
		onCleanup((): void => { lease.drop(who); });
	});
	assert body === "old holds, new refused, old let go", body;
}
