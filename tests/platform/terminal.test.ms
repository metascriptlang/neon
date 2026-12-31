import { TerminalNode, createTerminalNode, createTerminalTextNode } from "../../src/platform/terminal/types";
import { terminalHost } from "../../src/platform/terminal/host";
import { paintNode, paintTree } from "../../src/platform/terminal/paint";
import { HostNode } from "../../src/render/hostTypes";
import { Style } from "../../src/render/style";
import { HOST_MOVE_CONTRACT, RECONCILE_CONTRACT, HOST_ATTR_CONTRACT, hostMoveContract, reconcileContract, hostAttrContract, HOST_PARK_CONTRACT, hostParkContract } from "../render/hostContract";
import { removeAttr, setAttr } from "../../src/render/hostAttrs";
import { measureTextOf } from "../../src/render/hostMeasure";
import { setStyle } from "../../src/render/hostStyle";

function tn(hostNode: HostNode): TerminalNode {
	return hostNode as unknown as TerminalNode;
}

test "paintNode: text node produces one line" {
	const node = createTerminalTextNode("hello");
	const lines = paintNode(node, 80);
	assert lines.length === 1, "single text node = 1 line";
	assert lines[0] === "hello", "content is hello";
}

test "paintNode: text wraps to width" {
	const node = createTerminalTextNode("hello world foo bar");
	const lines = paintNode(node, 10);
	assert lines.length >= 2, "should wrap into 2+ lines";
}

test "paintNode: box stacks children vertically" {
	const root = createTerminalNode("box");
	const child1 = createTerminalTextNode("line one");
	const child2 = createTerminalTextNode("line two");
	root.children.push(child1);
	child1.parent = root;
	root.children.push(child2);
	child2.parent = root;
	const lines = paintNode(root, 80);
	assert lines.length === 2, "two children = 2 lines";
}

test "paintNode: box with border adds top and bottom" {
	const root = createTerminalNode("box");
	root.attrs.set("border", "true");
	root.attrs.set("padding", "0");
	const child = createTerminalTextNode("hi");
	root.children.push(child);
	child.parent = root;
	const lines = paintNode(root, 80);
	assert lines.length === 3, "border + 1 child + border = 3 lines";
}

test "paintNode: hr fills width" {
	const node = createTerminalNode("hr");
	const lines = paintNode(node, 20);
	assert lines.length === 1, "hr is one line";
	assert lines[0].length >= 20, "hr fills width";
}

test "paintNode: gap produces N blank lines" {
	const node = createTerminalNode("gap");
	node.attrs.set("height", "3");
	const lines = paintNode(node, 80);
	assert lines.length === 3, "gap height 3 = 3 blank lines";
}

test "paintNode: row lays children side by side" {
	const root = createTerminalNode("row");
	const left = createTerminalTextNode("AB");
	const right = createTerminalTextNode("CD");
	root.children.push(left);
	left.parent = root;
	root.children.push(right);
	right.parent = root;
	const lines = paintNode(root, 20);
	assert lines.length === 1, "two short text in row = 1 line";
}

test "terminalHost: createElement creates TerminalNode" {
	const host = terminalHost();
	const node = host.createElement("box");
	const n = tn(node);
	assert n.tag === "box", "tag is box";
	assert n.children.length === 0, "no children yet";
}

test "terminalHost: append adds child" {
	const host = terminalHost();
	const parent = host.createElement("box");
	const child = host.createText("hi");
	host.append(parent, child);
	assert tn(parent).children.length === 1, "one child after append";
}

test "terminalHost: setAttr applies style" {
	const host = terminalHost();
	const node = host.createElement("text");
	setAttr(host, node, "color", "red");
	setAttr(host, node, "bold", "true");
	const n = tn(node);
	assert n.style.color === "red", "color set";
	assert n.style.bold === true, "bold set";
}

test "terminalHost: full tree build via Host ops" {
	const host = terminalHost();
	const root = host.createElement("box");
	setAttr(host, root, "border", "true");
	const child = host.createText("Hello Terminal");
	host.append(root, child);
	const lines = paintTree(tn(root), 40);
	assert lines.length === 3, "border + content + border = 3 lines";
}

// ===== S2: the portable Style IR reaches the terminal (docs/STYLE.md §5) =====

test "terminalHost: setStyle projects colors onto the ansi palette" {
	const host = terminalHost();
	const node = host.createElement("text");
	const st: Style = { color: "#cc0000", backgroundColor: "#0000ee" };
	setStyle(host, node, st);
	const n = tn(node);
	assert n.style.color === "red", "hex fg snaps to the nearest ansi name";
	assert n.style.bg === "blue", "hex bg snaps to the nearest ansi name";
}

test "terminalHost: setStyle carries text weight, not layout" {
	const host = terminalHost();
	const node = host.createElement("text");
	const st: Style = { fontWeight: "bold", width: 40, flexDirection: "row" };
	setStyle(host, node, st);
	const n = tn(node);
	assert n.style.bold === true, "fontWeight bold → ansi bold";
	assert n.style.color === "", "unset paint fields stay empty";
}

test "terminalHost: a numeric weight is bold from 600 up" {
	const host = terminalHost();
	const node = host.createElement("text");
	setStyle(host, node, { fontWeight: "600" } as Style);
	assert tn(node).style.bold === true, "600 → ansi bold";
	setStyle(host, node, { fontWeight: "500" } as Style);
	assert tn(node).style.bold === false, "500 stays regular";
}

test "terminalHost: a named color passes through untouched" {
	const host = terminalHost();
	const node = host.createElement("text");
	const st: Style = { color: "cyan" };
	setStyle(host, node, st);
	assert tn(node).style.color === "cyan", "already an ansi name";
}

test "paint: a styled node emits its ansi prefix" {
	const host = terminalHost();
	const node = host.createElement("text");
	setStyle(host, node, { color: "#cc0000", fontWeight: "bold" } as Style);
	const n = tn(node);
	n.text = "hi";
	n.isText = true;
	const lines = paintNode(n, 10);
	assert lines[0].indexOf("\x1b[1m", 0) >= 0, "bold prefix present";
	assert lines[0].indexOf("\x1b[31m", 0) >= 0, "red fg present";
}

test "setStyle: fontStyle italic and textDecorationLine underline reach the ansi style" {
	const host = terminalHost();
	const node = host.createElement("text");
	setStyle(host, node, { fontStyle: "italic", textDecorationLine: "underline" } as Style);
	const n = tn(node);
	assert n.style.italic === true, "fontStyle italic → ansi italic";
	assert n.style.underline === true, "textDecorationLine underline → ansi underline";
}

test "the terminal host keeps the DOM move contract" {
	const got = hostMoveContract(terminalHost());
	assert got === HOST_MOVE_CONTRACT, got;
}

test "the terminal host keeps the park contract" {
	const got = hostParkContract(terminalHost());
	assert got === HOST_PARK_CONTRACT, got;
}

test "reconcileArrays keeps its contract on the terminal host" {
	const got = reconcileContract(terminalHost());
	assert got === RECONCILE_CONTRACT, got;
}

function terminalAttrs(n: HostNode): string {
	const m = tn(n).attrs;
	let out = "";
	for (const [k, v] of m) { out = out + (out === "" ? "" : ",") + k + "=" + v; }
	return out === "" ? "_" : out;
}

test "the terminal host keeps the DOM attribute contract" {
	const got = hostAttrContract(terminalHost(), terminalAttrs);
	assert got === HOST_ATTR_CONTRACT, got;
}

test "terminalHost: removeAttr restores the style field it drove" {
	let repaints = 0;
	const host = terminalHost((): void => { repaints += 1; });
	const node = host.createElement("text");
	setAttr(host, node, "color", "red");
	setAttr(host, node, "bg", "blue");
	setAttr(host, node, "bold", "true");
	setAttr(host, node, "dim", "true");
	setAttr(host, node, "italic", "true");
	setAttr(host, node, "underline", "true");
	const before = repaints;
	for (const name of ["color", "bg", "bold", "dim", "italic", "underline"]) { removeAttr(host, node, name); }
	const n = tn(node);
	assert n.style.color === "" && n.style.bg === "", "colours back to unset";
	assert !n.style.bold && !n.style.dim && !n.style.italic && !n.style.underline, "flags back to off";
	assert repaints > before, "a removal repaints";
}

test "paint: a box around accented and box-drawing text is sized in display cells" {
	const root = createTerminalNode("box");
	root.attrs.set("border", "true");
	root.children.push(createTerminalTextNode("héllo─"));
	const lines = paintNode(root, 10);
	assert lines[0] === "┌────────┐\x1b[0m", "top rule spans the width";
	assert lines[1] === "│héllo─  │\x1b[0m", "content pads by cells, not by a unit count of the accents";
}

test "paint: a wide character takes two cells" {
	const root = createTerminalNode("box");
	root.attrs.set("border", "true");
	root.children.push(createTerminalTextNode("日本"));
	assert paintNode(root, 8)[1] === "│日本  │\x1b[0m", "two wide characters fill four cells";
	const narrow = createTerminalNode("box");
	narrow.attrs.set("border", "true");
	narrow.children.push(createTerminalTextNode("日本語"));
	assert paintNode(narrow, 6)[1] === "│日本│\x1b[0m", "a wide character that does not fit is dropped whole";
}

test "paint: a styled line clipped inside a border keeps its escape sequences whole" {
	const host = terminalHost();
	const span = host.createElement("span");
	setAttr(host, span, "color", "red");
	tn(span).text = "héllo─wide";
	const root = createTerminalNode("box");
	root.attrs.set("border", "true");
	root.children.push(tn(span));
	assert paintNode(root, 7)[1] === "│\x1b[31mhéllo\x1b[0m│\x1b[0m", "the cut falls between cells and the reset survives";
}

test "paint: a styled line clipped to a narrower width ends on its reset" {
	const host = terminalHost();
	const node = host.createElement("span");
	setAttr(host, node, "color", "red");
	tn(node).text = "héllo─wide";
	assert paintNode(tn(node), 5)[0] === "\x1b[31mhéllo\x1b[0m", "clip happens before styling";
}

test "paint: an unknown colour name fails loud, an empty one means no colour" {
	const host = terminalHost();
	const node = host.createElement("span");
	tn(node).text = "x";
	setAttr(host, node, "bg", "teal");
	let message = "";
	try { paintNode(tn(node), 5); } catch (e) { message = String(e); }
	assert message.indexOf("teal") >= 0, "the unknown name is reported";
	setAttr(host, node, "bg", "");
	assert paintNode(tn(node), 5)[0] === "x", "empty means unstyled";
}

test "paint: a bright background uses the +10 code" {
	const host = terminalHost();
	const node = host.createElement("span");
	setAttr(host, node, "bg", "bright-red");
	tn(node).text = "x";
	assert paintNode(tn(node), 5)[0] === "\x1b[101mx\x1b[0m", "bright-red background is 101";
}

test "paint: a malformed numeric attribute fails loud" {
	const node = createTerminalNode("gap");
	node.attrs.set("height", "abc");
	let message = "";
	try { paintNode(node, 5); } catch (e) { message = String(e); }
	assert message.indexOf("height") >= 0, "the attribute is named";
}

test "measureText counts display cells" {
	const host = terminalHost();
	assert measureTextOf(host)!("日本é", {} as Style).width === 5, "two wide plus one narrow accent";
}

function paintedWith(css: string): string {
	const host = terminalHost();
	const node = host.createElement("span");
	setStyle(host, node, { color: css } as Style);
	tn(node).text = "x";
	return paintNode(tn(node), 5)[0];
}

test "setStyle: a CSS colour name or rgb() paints the nearest ansi colour" {
	assert paintedWith("orange") === "\x1b[33mx\x1b[0m", "orange snaps to yellow";
	assert paintedWith("rgb(255,0,0)") === "\x1b[31mx\x1b[0m", "rgb red snaps to red";
}

test "setStyle: transparent paints no colour and a non-colour fails loud" {
	assert paintedWith("transparent") === "x", "alpha 0 is no colour";
	assert paintedWith("rgba(0,0,0,0)") === "x", "rgba alpha 0 is no colour";
	let message = "";
	try { paintedWith("notacolour"); } catch (e) { message = String(e); }
	assert message.indexOf("notacolour") >= 0, "the CSS value is named";
}

test "setStyle: an hsl() colour paints the nearest ansi colour" {
	assert paintedWith("hsl(240,100%,50%)") === "\x1b[34mx\x1b[0m", "hsl blue snaps to blue";
}

test "terminalHost: every mutation reports a change and a read or a create does not" {
	let changes = 0;
	const host = terminalHost((): void => { changes += 1; });
	const parent = host.createElement("box");
	const text = host.createText("a");
	const other = host.createElement("box");
	assert changes === 0, "creating a node changes nothing on screen";
	host.append(parent, text);
	assert changes === 1, "append";
	host.insertBefore(parent, other, text);
	assert changes === 2, "insertBefore";
	host.setText(text, "b");
	assert changes === 3, "setText";
	setAttr(host, other, "color", "red");
	assert changes === 4, "setAttr";
	const st: Style = { color: "#cc0000" };
	setStyle(host, other, st);
	assert changes === 5, "setStyle";
	removeAttr(host, other, "color");
	assert changes === 6, "removeAttr";
	host.removeChild(parent, other);
	assert changes === 7, "removeChild";
	host.parentOf(text);
	host.nextSibling(text);
	host.firstChild(parent);
	removeAttr(host, text, "color");
	assert changes === 7, "reads and a removal of what was never set report nothing";
}
