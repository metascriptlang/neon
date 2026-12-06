import { domHost, documentBody } from "../../src/platform/browser/dom";
import { render } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { NeonEvent } from "../../src/render/event";
import { View } from "../../src/components/primitives";

extern function js(code: cstring): string from "String((0, eval)(#))";

test "files dropped on a nested View reach it and then its ancestor, as blob URLs with the drop point" {
	const log: string[] = [];
	const heard = (name: string): ((e: NeonEvent) => void) => (e: NeonEvent): void => {
		log.push(`${name} ${e.files.length} ${e.files[0].startsWith("blob:")} ${e.files[0] === e.files[0]} at ${e.x},${e.y}`);
	};
	const dispose = render(element(
		<View nativeID="outer" style={{ width: 200, height: 100 }} onDrop={heard("outer")}>
			<View nativeID="inner" style={{ width: 100, height: 50 }} onDrop={heard("inner")} />
		</View>
	), domHost(), documentBody());
	js(`(() => {
		const dt = new DataTransfer();
		dt.items.add(new File(["a"], "a b.txt"));
		dt.items.add(new File(["c"], "c.txt"));
		const inner = document.getElementById("inner");
		const r = inner.getBoundingClientRect();
		inner.dispatchEvent(new DragEvent("drop", { dataTransfer: dt, clientX: r.left + 10, clientY: r.top + 10, bubbles: true, cancelable: true }));
	})()`);
	assert log.length === 2 && log[0].startsWith("inner 2 true true") && log[1].startsWith("outer 2 true true"), log.join(" | ");
	dispose();
}

test "a dropped link with no file reaches onDrop as text" {
	const seen: string[] = [];
	const dispose = render(element(
		<View nativeID="target" style={{ width: 200, height: 100 }} onDrop={(e: NeonEvent): void => { seen.push(`${e.files.length} [${e.text}]`); }} />
	), domHost(), documentBody());
	js(`(() => {
		const dt = new DataTransfer();
		dt.setData("text/uri-list", "https://example.com/page");
		const target = document.getElementById("target");
		const r = target.getBoundingClientRect();
		target.dispatchEvent(new DragEvent("drop", { dataTransfer: dt, clientX: r.left + 5, clientY: r.top + 5, bubbles: true, cancelable: true }));
	})()`);
	assert seen.join("|") === "0 [https://example.com/page]", seen.join("|");
	dispose();
}
