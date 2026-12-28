import { element } from "../../src/macros/ui/element";
import { GridText, TextClient } from "../../src/components/areaPrimitives";
import { Text, View } from "../../src/components/primitives";
import { NeonNode } from "../../src/render/node";
import { NeonEvent } from "../../src/render/event";
import { HostNode, MockNode, mockHost, mockNode, mockToString, render } from "../../src/render/host";

function shown(node: NeonNode): string {
	const root: MockNode = mockNode("root");
	render(node, mockHost(), root as unknown as HostNode);
	return mockToString(root);
}

test "GridText mounts what Text mounts with the same cell props" {
	const grid = shown(element(<GridText cellWidth={8.5}>ab</GridText>));
	assert grid === shown(element(<Text cellWidth={8.5}>ab</Text>)), "same tree: " + grid;
	assert grid.indexOf("cellWidth") >= 0 && grid.indexOf("8.5") >= 0, "the cell width reaches the host: " + grid;
}

test "GridText hands the places where glyphs must not join to the host" {
	const grid = shown(element(<GridText cellWidth={8.5} shapingBreaks={[1, 4]}>ab</GridText>));
	assert grid.indexOf("shapingBreaks") >= 0 && grid.indexOf("1,4") >= 0, "the breaks reach the host: " + grid;
}

test "TextClient mounts what View mounts with the same text input props" {
	const typed = (e: NeonEvent): void => {};
	const client = shown(element(<TextClient focusable imeRect={{ x: 1, y: 2, width: 3, height: 4 }} onTextInput={typed} />));
	assert client === shown(element(<View focusable imeRect={{ x: 1, y: 2, width: 3, height: 4 }} onTextInput={typed} />)), "same tree: " + client;
	assert client.indexOf("1,2,3,4") >= 0, "the IME rect reaches the host: " + client;
}
