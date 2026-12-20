import { createRoot } from "../../src/core/owner";
import { flush } from "../../src/core/runtime";
import { HostNode, MockNode, mockNode, mockHost, render, fireEvent } from "../../src/render/host";
import { FlutterLists } from "../../examples/components/flutterLists";

function texts(n: MockNode, out: string[]): string[] {
	if (n.tag === "" && n.text !== "") { out.push(n.text); }
	for (const k of n.children) { texts(k, out); }
	return out;
}

function pressable(n: MockNode, label: string): MockNode | null {
	if (n.tag === "pressable" && texts(n, []).join("") === label) { return n; }
	for (const k of n.children) {
		const hit = pressable(k, label);
		if (hit !== null) { return hit; }
	}
	return null;
}

function press(root: MockNode, label: string): void {
	fireEvent(pressable(root, label) as MockNode, "onPress");
	flush();
}

test "the Flutter lists example mounts every screen on the mock host" {
	const root = mockNode("root");
	createRoot((): void => { render(FlutterLists(), mockHost(), root as unknown as HostNode); });
	flush();
	assert texts(root, []).indexOf("Mail 1") >= 0, "the mail screen: " + texts(root, []).slice(0, 12).join(",");
	press(root, "playlist");
	assert texts(root, []).indexOf("status order 1 2 3 4") >= 0, "the playlist screen: " + texts(root, []).slice(0, 12).join(",");
	press(root, "photos");
	press(root, "show masonry");
	press(root, "header");
	assert texts(root, []).indexOf("Collapsing") >= 0, "the header screen";
	press(root, "slivers");
	assert texts(root, []).indexOf("Albums") >= 0, "the sliver screen: " + texts(root, []).slice(0, 12).join(",");
	press(root, "wheel");
	assert texts(root, []).indexOf("hour 1") >= 0, "the wheel screen";
}
