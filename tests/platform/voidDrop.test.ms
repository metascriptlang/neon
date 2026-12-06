import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { NeonEvent, stopPropagation } from "../../src/render/event";
import { View } from "../../src/components/primitives";
import { createVoidHostWith, VoidHost } from "../../src/platform/void/host";
import { Scene2D } from "../../../void/src/void2d/node";
import { create } from "../../../void/src/void2d/scene";
import { rgba } from "../../../void/src/void2d/types";
import { DEFAULT_FONT } from "../../../void/src/void2d/font";

const FILES = ["/tmp/a b.txt", "/tmp/c.txt"];

function host(): VoidHost {
	return createVoidHostWith(Scene2D.create(rgba(0.0, 0.0, 0.0, 1.0)), DEFAULT_FONT);
}

function heard(log: string[], name: string): (e: NeonEvent) => void {
	return (e: NeonEvent): void => {
		log.push(`${name} ${e.type} [${e.files.join(",")}] at ${e.x},${e.y} local ${e.locationX},${e.locationY}`);
	};
}

test "files dropped on a nested View reach it and then its ancestor, with both paths and the drop point" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 200, height: 100, paddingLeft: 50, paddingTop: 20 }} onDrop={heard(log, "outer")}>
			<View style={{ width: 100, height: 50 }} onDrop={heard(log, "inner")} />
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	assert vh.drop(60.0, 30.0, FILES, ""), "a listener heard the drop";
	assert log.join("|") === "inner drop [/tmp/a b.txt,/tmp/c.txt] at 60,30 local 10,10|outer drop [/tmp/a b.txt,/tmp/c.txt] at 60,30 local 10,10",
		log.join("|");
}

test "a drop listener that stops propagation keeps the drop from its ancestors, and a drop nothing listens to is not heard" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 200, height: 100 }}>
			<View style={{ width: 200, height: 50 }} onDrop={heard(log, "outer")}>
				<View style={{ width: 100, height: 50 }} onDrop={(e: NeonEvent): void => { log.push("inner"); stopPropagation(e); }} />
			</View>
		</View>
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	vh.drop(10.0, 10.0, FILES, "");
	assert log.join("|") === "inner", log.join("|");
	assert !vh.drop(10.0, 80.0, FILES, ""), "below the listeners nothing hears it";
}

test "a drop that carries text and no file reaches onDrop with the text and no files" {
	const vh = host();
	const log: string[] = [];
	render(element(
		<View style={{ width: 200, height: 100 }} onDrop={(e: NeonEvent): void => { log.push(`${e.files.length} [${e.text}]`); }} />
	), vh.host, vh.root);
	vh.layout(200.0, 100.0);
	assert vh.drop(10.0, 10.0, [], "https://example.com/a b"), "the drop was heard";
	assert log.join("|") === "0 [https://example.com/a b]", log.join("|");
}
