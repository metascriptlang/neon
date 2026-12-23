import { render, mockHost, mockNode, mockToString, fireEventWith, fireTouch, MockNode, HostNode } from "../../src/render/host";
import { Host } from "../../src/render/hostTypes";
import { element } from "../../src/macros/ui/element";
import { flush } from "../../src/core/runtime";
import { neonEvent, eventType } from "../../src/render/event";
import { GuestProgram, GuestSlot, openGuest, loadGuest } from "../../src/platform/raiser/native";

const errors: string[] = [];
let blurs = 0;

function program(): GuestProgram {
	const opened = openGuest({ projectRoot: "." });
	if (!opened.ok) { throw new Error(opened.error); }
	const p = opened.value;
	p.onError = (message: string): void => { errors.push(message); };
	const loaded = loadGuest(p, "tests/platform/raiser/leaver.ms");
	if (!loaded.ok) { throw new Error(loaded.error.map((d) => `${d.file}:${d.line}: ${d.message}`).join("\n")); }
	return p;
}

// A host that blurs the field it removes, as the Void host does with the focused one.
function blurringHost(): Host {
	const host = mockHost();
	return { ...host, removeChild: (parent: HostNode, node: HostNode): void => {
		const n = node as unknown as MockNode;
		if (n.tag === "textinput") {
			blurs += 1;
			fireEventWith(n, "onBlur", neonEvent(eventType("onBlur")));
		}
		host.removeChild(parent, node);
	} };
}

function collect(n: MockNode, tag: string, found: MockNode[]): MockNode[] {
	if (n.tag === tag) { found.push(n); }
	for (const child of n.children) { collect(child, tag, found); }
	return found;
}

function press(node: MockNode): void {
	const click = neonEvent(eventType("onPress"));
	click.pointerOrigin = true;
	fireTouch(node, "onTouchStart", 10, 10, performance.now());
	flush();
	fireTouch(node, "onTouchEnd", 10, 10, performance.now());
	flush();
	fireEventWith(node, "onPress", click);
	flush();
}

const guest = program();

function after(button: int32): string {
	errors.length = 0;
	blurs = 0;
	const root = mockNode("root");
	const unmount = render(element(<GuestSlot program={guest} view="leaver" />), blurringHost(), root as unknown as HostNode);
	press(collect(root, "pressable", [])[button]);
	const fields = collect(root, "textinput", []).length;
	const heard = mockToString(collect(root, "text", [])[2]);
	const said = `${blurs} blur, ${fields} fields, ${heard}, errors: ${errors.join(" | ")}`;
	unmount();
	return said;
}

test "the blur of a field the guest removes is dropped with the field, without an error" {
	const said = after(0);
	assert said === "1 blur, 0 fields, <text>heard</text>, errors: ", said;
}

test "the blur of a removed field does not reach the listener that took its place" {
	const said = after(1);
	assert said === "1 blur, 1 fields, <text>heard</text>, errors: ", said;
}
