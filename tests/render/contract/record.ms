import { env } from "std/process";
import { readFile, writeFile } from "std/fs";
import { flush } from "../../../src/core/runtime";
import { createComponent } from "../../../src/render/component";
import { styleToCss } from "../../../src/render/css";
import { MockNode, mockHost, mockNode, render } from "../../../src/render/host";
import { HostNode, NeonNode } from "../../../src/render/hostTypes";
import { Style } from "../../../src/render/style";

export interface Step {
	name: string;
	run: (root: MockNode) => void;
}

let said: string[] = [];

export function say(what: string): void { said.push(what); }

function facts(at: string, node: MockNode, out: string[]): void {
	if (node.tag === "") { out.push(at + "'" + node.text + "'"); return; }
	out.push(at + "<" + node.tag + ">");
	for (const a of node.attrs) { out.push(at + a.name + "=" + (a.value ?? "")); }
	for (const e of node.events) { out.push(at + e.name); }
	if (node.className !== "") { out.push(at + "class " + node.className); }
	if (node.style !== null) {
		for (const field of styleToCss(node.style as Style).split(";")) { if (field !== "") { out.push(at + field); } }
	}
	let i = 0;
	for (const kid of node.children) { facts(at + i.toString() + "/", kid, out); i += 1; }
}

export function factsOf(root: MockNode): string[] {
	const out: string[] = [];
	let i = 0;
	for (const kid of root.children) { facts(i === 0 ? "" : "+" + i.toString() + "/", kid, out); i += 1; }
	out.sort();
	return out;
}

export function changed(from: string[], to: string[]): string[] {
	const out: string[] = [];
	for (const f of from) { if (!to.includes(f)) { out.push("-" + f); } }
	for (const f of to) { if (!from.includes(f)) { out.push("+" + f); } }
	return out;
}

export function taken(): string[] {
	const out = said;
	said = [];
	return out;
}

function attempt(run: () => void): void {
	try { run(); flush(); } catch (e) { say("error " + e.message); }
}

interface Nothing {}

// What a program shows and says: the facts of its tree against `bare`, then what each step changes.
export function traced(make: () => NeonNode, steps: Step[], bare: string[]): string {
	const root = mockNode("root");
	let dispose: (() => void) | null = null;
	taken();
	attempt((): void => {
		dispose = render(createComponent((p: Nothing): NeonNode => { const node = make(); say("made"); return node; }, {}), mockHost(), root as unknown as HostNode);
	});
	let shown = factsOf(root);
	const parts: string[] = [taken().concat(changed(bare, shown)).join(" ")];
	for (const step of steps) {
		attempt((): void => { step.run(root); });
		const now = factsOf(root);
		const news = taken().concat(changed(shown, now));
		if (news.length > 0) { parts.push(step.name + ": " + news.join(" ")); }
		shown = now;
	}
	attempt((): void => { if (dispose !== null) { (dispose as () => void)(); } });
	const left = taken().concat(factsOf(root));
	if (left.length > 0) { parts.push("end: " + left.join(" ")); }
	return parts.join(" | ");
}

// Compares with the recorded file, or writes it when RECORD=1.
export function heldTo(file: string, lines: string[]): string {
	const text = lines.join("\n") + "\n";
	if (env.get("RECORD") === "1") {
		const wrote = writeFile(file, text);
		return wrote.ok ? "" : "cannot write " + file;
	}
	const kept = readFile(file);
	if (!kept.ok) { return "cannot read " + file; }
	const want = kept.value.split("\n");
	const got = text.split("\n");
	const out: string[] = [];
	for (let i = 0; i < Math.max(want.length, got.length) && out.length < 12; i += 1) {
		const w = i < want.length ? want[i] : "(no line)";
		const g = i < got.length ? got[i] : "(no line)";
		if (w !== g) { out.push("recorded " + w + "\n     now " + g); }
	}
	return out.join("\n");
}
