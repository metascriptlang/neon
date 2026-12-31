import { Host, HostNode } from "../../src/render/hostTypes";
import { terminalHost } from "../../src/platform/terminal/host";
import { hitTest, paintTree } from "../../src/platform/terminal/paint";
import { ScreenDiff } from "../../src/platform/terminal/screen";
import { TerminalNode, createTerminalNode } from "../../src/platform/terminal/types";
import { VirtualScreen } from "./terminalHarness";
import { setAttr } from "../../src/render/hostAttrs";

class Lcg {
	seed: float64;

	constructor(seed: float64) {
		this.seed = seed;
	}

	below(limit: int32): int32 {
		this.seed = (this.seed * 48271) % 2147483647;
		return Math.floor((this.seed / 2147483647) * limit) as int32;
	}
}

const WORDS = ["alpha", "beta gamma", "x", "wide 中文 text", "a longer line that has to wrap somewhere", "", "tail "];

function everyNode(root: TerminalNode): TerminalNode[] {
	const all: TerminalNode[] = [];
	const walk = (n: TerminalNode): void => {
		all.push(n);
		for (const c of n.children) { walk(c); }
	};
	walk(root);
	return all;
}

function forget(root: TerminalNode): void {
	for (const n of everyNode(root)) {
		n.dirty = true;
		n.cache = null;
	}
}

function cellsOf(root: TerminalNode, width: int32, height: int32): string {
	let out = "";
	for (let y: int32 = 0; y < height; y += 1) {
		for (let x: int32 = 0; x < width; x += 1) {
			const n = hitTest(root, width, x, y);
			out += n === null ? "." : (n as TerminalNode).kind.charAt(0);
		}
	}
	return out;
}

function randomEdits(): string {
	const random = new Lcg(11);
	const host: Host = terminalHost();
	const root = createTerminalNode("box");
	const rootNode = root as unknown as HostNode;
	const containers: HostNode[] = [];
	const texts: HostNode[] = [];
	for (let i = 0; i < 4; i += 1) {
		const box = host.createElement(i % 2 === 0 ? "view" : "row");
		setAttr(host, box, "border", i === 1 ? "true" : "false");
		host.append(rootNode, box);
		containers.push(box);
	}
	let width: int32 = 30;
	const rows: int32 = 40;
	let screen = new VirtualScreen(width, rows);
	let diff = new ScreenDiff();
	for (let step = 0; step < 250; step += 1) {
		const op = random.below(9);
		const container = containers[random.below(containers.length)];
		if (op <= 2 || texts.length === 0) {
			const kind = random.below(3) === 0 ? "pressable" : "text";
			const box = host.createElement(kind);
			const text = host.createText(WORDS[random.below(WORDS.length)]);
			host.append(box, text);
			host.append(container, box);
			texts.push(text);
		} else if (op === 3) {
			host.setText(texts[random.below(texts.length)], WORDS[random.below(WORDS.length)]);
		} else if (op === 4) {
			const box = host.parentOf(texts[random.below(texts.length)]);
			if (box !== null) {
				if (random.below(2) === 0) { setAttr(host, box, "bold", random.below(2) === 0 ? "true" : "false"); }
				else { setAttr(host, box, "color", random.below(2) === 0 ? "red" : "cyan"); }
			}
		} else if (op === 5) {
			const box = host.parentOf(texts[random.below(texts.length)]);
			if (box !== null) { setAttr(host, box, "italic", random.below(2) === 0 ? "true" : "false"); }
		} else if (op === 6) {
			const n = containers[random.below(containers.length)] as unknown as TerminalNode;
			if (n.children.length > 0) {
				const victim = n.children[random.below(n.children.length)] as unknown as HostNode;
				host.removeChild(n as unknown as HostNode, victim);
			}
		} else if (op === 7) {
			const n = containers[random.below(containers.length)] as unknown as TerminalNode;
			if (n.children.length > 1) {
				const moved = n.children[random.below(n.children.length)] as unknown as HostNode;
				host.insertBefore(n as unknown as HostNode, moved, n.children[0] as unknown as HostNode);
			}
		} else {
			width = 10 + random.below(31);
			screen = new VirtualScreen(width, rows);
			diff = new ScreenDiff();
		}
		const retained = paintTree(root, width).slice(0, rows);
		const retainedCells = cellsOf(root, width, rows);
		screen.apply(diff.draw(retained, width, rows));
		forget(root);
		const fresh = paintTree(root, width).slice(0, rows);
		if (!(retained.join("\n") === fresh.join("\n"))) { return `step ${step}: the retained paint differs from a full repaint`; }
		if (!(retainedCells === cellsOf(root, width, rows))) { return `step ${step}: the retained hit cells differ from a full repaint`; }
		const reference = new VirtualScreen(width, rows);
		reference.apply(new ScreenDiff().draw(fresh, width, rows));
		if (!(screen.snapshot() === reference.snapshot())) { return `step ${step}: the driven screen differs from a fresh screen`; }
	}
	return "";
}

test "a retained paint equals a full repaint after random edits, and the screen it drives equals one too" {
	let verdict = "";
	try { verdict = randomEdits(); } catch (e) { verdict = "threw: " + String(e); }
	assert verdict === "", verdict;
}

test "a clean tree paints the same line objects and an edit repaints only its own path" {
	const host: Host = terminalHost();
	const root = createTerminalNode("box");
	const rootNode = root as unknown as HostNode;
	const boxes: HostNode[] = [];
	const texts: HostNode[] = [];
	for (let i = 0; i < 5; i += 1) {
		const box = host.createElement("text");
		const text = host.createText("line " + i.toString());
		host.append(box, text);
		host.append(rootNode, box);
		boxes.push(box);
		texts.push(text);
	}
	const first = paintTree(root, 20);
	const again = paintTree(root, 20);
	assert first === again, "a clean tree returns the lines it made";
	const untouched = (boxes[3] as unknown as TerminalNode).cache;
	host.setText(texts[1], "changed");
	const next = paintTree(root, 20);
	assert next !== first && next[1] === "changed" && next[3] === "line 3", "only the edited line changed";
	assert (boxes[3] as unknown as TerminalNode).cache === untouched, "a sibling keeps its cache";
	const wider = paintTree(root, 30);
	assert wider !== next && (boxes[3] as unknown as TerminalNode).cache !== untouched, "a new width repaints";
}
