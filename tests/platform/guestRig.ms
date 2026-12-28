import { mockToString, fireEventWith, fireTouch, MockNode } from "../../src/render/host";
import { flush } from "../../src/core/runtime";
import { neonEvent, eventType } from "../../src/render/event";
import { writeFile } from "std/fs";
import { GuestProgram, openGuest, loadGuest, Diagnostic } from "../../src/platform/raiser/native";

export const errors: string[] = [];
let clock = 1000.0;

function nth(n: MockNode, tag: string, index: int32, found: MockNode[]): MockNode | null {
	if (n.tag === tag) { found.push(n); }
	if (found.length > index) { return found[index]; }
	for (const child of n.children) {
		const hit = nth(child, tag, index, found);
		if (hit !== null) { return hit; }
	}
	return null;
}

export function find(n: MockNode, tag: string, index: int32): MockNode {
	const hit = nth(n, tag, index, []);
	if (hit === null) { throw new Error(`no <${tag}> number ${index} in ${mockToString(n)}`); }
	return hit as MockNode;
}

export function tap(node: MockNode): void {
	clock = Math.max(clock + 10, performance.now());
	fireTouch(node, "onTouchStart", 10, 10, clock);
	flush();
	clock = Math.max(clock + 10, performance.now());
	fireTouch(node, "onTouchEnd", 10, 10, clock);
	flush();
	const click = neonEvent(eventType("onPress"));
	click.pointerOrigin = true;
	fireEventWith(node, "onPress", click);
	flush();
}

export function opened(): GuestProgram {
	const made = openGuest({ projectRoot: "." });
	if (!made.ok) { throw new Error(made.error); }
	const p = made.value;
	p.onError = (message: string): void => { errors.push(message); };
	return p;
}

export function loaded(p: GuestProgram, path: string): GuestProgram {
	const got = loadGuest(p, `tests/platform/raiser/${path}`);
	if (!got.ok) { throw new Error(got.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return p;
}

export function written(path: string, text: string): void {
	const done = writeFile(path, text);
	if (!done.ok) { throw new Error(`${path}: ${done.error.message}`); }
}

export function messages(r: Result<int32, Diagnostic[]>): string {
	return r.ok ? "" : r.error.map((d) => d.message).join("\n");
}
