import { clip, paintTree } from "../../src/platform/terminal/paint";
import { ScreenDiff, printable } from "../../src/platform/terminal/screen";
import { createTerminalNode, createTerminalTextNode } from "../../src/platform/terminal/types";
import { VirtualScreen } from "./terminalHarness";

const SYNC_BEGIN = "\x1b[?2026h";
const SYNC_END = "\x1b[?2026l";

const PALETTE: string[] = [
	"",
	"plain text",
	"meter 42",
	"meter 43",
	"\x1b[31mred\x1b[0m",
	"\x1b[1m\x1b[34mbold blue\x1b[0m tail",
	"┌────────┐\x1b[0m",
	"│héllo─  │\x1b[0m",
	"日本語のテキスト",
	"mixed 日本 and ascii",
	"emoji 😀 face",
	"wide 😀😀😀😀😀😀😀😀😀😀 overflow past twenty columns",
	"\x1b[41mbackground\x1b[0m",
	"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx",
	"yyyyyyyyyy",
	"attack \x1b[2J\x07\x1b]52;c;Zm9v\x07 done",
];

const SIZES: int32[][] = [[20, 6], [12, 4], [40, 10]];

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

function plain(line: string, columns: int32): string {
	const text = clip(printable(line), columns);
	let out = "";
	let runStart = 0;
	let i = 0;
	while (i < text.length) {
		if (text.charCodeAt(i) !== 0x1b) {
			i += 1;
			continue;
		}
		out += text.slice(runStart, i);
		while (i < text.length && text.charCodeAt(i) !== "m".code) { i += 1; }
		i += 1;
		runStart = i;
	}
	out += text.slice(runStart);
	let end = out.length;
	while (end > 0 && out.charCodeAt(end - 1) === " ".code) { end -= 1; }
	return out.slice(0, end);
}

function fresh(lines: string[], columns: int32, rows: int32): VirtualScreen {
	const screen = new VirtualScreen(columns, rows);
	const chunk = new ScreenDiff().draw(lines, columns, rows);
	if (chunk !== "") { screen.apply(chunk); }
	return screen;
}

test "printable keeps text and SGR and drops every other control" {
	assert printable("plain") === "plain";
	assert printable("\x1b[31mred\x1b[0m") === "\x1b[31mred\x1b[0m", "SGR passes";
	assert printable("a\x1b[2Jb") === "a[2Jb", "a cursor or erase sequence loses its ESC";
	assert printable("a\x1b]52;c;Zm9v\x07b") === "a]52;c;Zm9vb", "an OSC loses its ESC and BEL";
	assert printable("a\tb\rc\nd\x01e\x7ff") === "a bcdef", "tab becomes a space, the other C0 and DEL go";
	assert printable("a\u0085b\u009bc") === "abc", "C1 controls go";
	assert printable("日本😀") === "日本😀", "wide text and surrogate pairs stay whole";
	assert printable("\x1b[31m😀\x1b[0m\x07日") === "\x1b[31m😀\x1b[0m日", "a pair survives next to a dropped control";
}

test "a full-width line keeps its last character and a short one is cleared to the end" {
	const columns: int32 = 10;
	const screen = fresh(["abcdefghij", "short"], columns, 4);
	assert screen.text(0) === "abcdefghij", "no erase follows a line that fills the width";
	assert screen.text(1) === "short";
	const diff = new ScreenDiff();
	screen.apply(diff.draw(["abcdefghij", "a much longer line"], columns, 4));
	screen.apply(diff.draw(["abcdefghij", "short"], columns, 4));
	assert screen.text(1) === "short", "a shorter line erases what was left of the longer one";
}

test "an unchanged screen writes nothing and a changed row writes only that row" {
	const diff = new ScreenDiff();
	const first = diff.draw(["title", "meter 42", "footer"], 20, 6);
	assert first.startsWith(SYNC_BEGIN) && first.endsWith(SYNC_END), "a frame is one synchronized write";
	assert diff.draw(["title", "meter 42", "footer"], 20, 6) === "", "nothing changed, nothing written";
	const next = diff.draw(["title", "meter 43", "footer"], 20, 6);
	assert next === SYNC_BEGIN + "\x1b[2;1Hmeter 43\x1b[K" + SYNC_END, "one move, the row and an erase to the end: " + next.replace("\x1b", "ESC");
	const shorter = diff.draw(["title", "meter 43"], 20, 6);
	assert shorter === SYNC_BEGIN + "\x1b[3;1H\x1b[J" + SYNC_END, "rows that are gone are erased from the first of them: " + shorter.replace("\x1b", "ESC");
}

test "a screen that does not fit is cut to the terminal's rows and columns" {
	const screen = fresh(["a", "b", "c", "d", "e", "f", "g", "h"], 5, 3);
	assert screen.text(0) === "a" && screen.text(2) === "c", "rows past the terminal are not written";
	const wide = fresh(["0123456789"], 4, 2);
	assert wide.text(0) === "0123", "columns past the terminal are not written";
	const cjk = fresh(["日本語"], 5, 2);
	assert cjk.text(0) === "日本", "a wide character that does not fit is dropped whole";
}

test "a styled line paints its style and leaves none open" {
	const screen = fresh(["\x1b[31mred\x1b[0m plain", "\x1b[1m\x1b[34mbold blue\x1b[0m"], 20, 3);
	assert screen.snapshot().startsWith("<31>red<> plain"), "the colour covers its text only: " + screen.snapshot();
	assert screen.text(1) === "bold blue";
}

test "a tree painted by the host reaches the screen with its borders, styles and wide text" {
	const root = createTerminalNode("box");
	root.attrs.set("border", "true");
	root.attrs.set("padding", "0");
	const label = createTerminalNode("span");
	label.attrs.set("color", "red");
	label.style.color = "red";
	label.text = "日本語 red";
	root.children.push(label);
	label.parent = root;
	root.children.push(createTerminalTextNode("plain row"));
	const lines = paintTree(root, 20);
	const screen = fresh(lines, 20, 8);
	for (let i = 0; i < lines.length; i += 1) {
		assert screen.text(i) === plain(lines[i], 20), "row " + i.toString() + " matches the painted text: " + screen.text(i);
	}
}

test "incremental updates leave the screen exactly as a full repaint would, over random scenes" {
	const random = new Lcg(20261202);
	for (let round = 0; round < 12; round += 1) {
		let size = SIZES[random.below(SIZES.length)];
		let columns = size[0];
		let rows = size[1];
		const diff = new ScreenDiff();
		let screen = new VirtualScreen(columns, rows);
		for (let step = 0; step < 60; step += 1) {
			if (random.below(10) === 0) {
				size = SIZES[random.below(SIZES.length)];
				if (size[0] !== columns || size[1] !== rows) {
					columns = size[0];
					rows = size[1];
					screen = new VirtualScreen(columns, rows);
				}
			}
			const lines: string[] = [];
			const count = random.below(rows + 4);
			for (let i = 0; i < count; i += 1) { lines.push(PALETTE[random.below(PALETTE.length)]); }
			const chunk = diff.draw(lines, columns, rows);
			if (chunk !== "") {
				assert chunk.startsWith(SYNC_BEGIN) && chunk.endsWith(SYNC_END), "a frame is one synchronized write";
				screen.apply(chunk);
			}
			const want = fresh(lines, columns, rows);
			assert screen.snapshot() === want.snapshot(),
				"round " + round.toString() + " step " + step.toString() + " at " + columns.toString() + "x" + rows.toString() +
					" differs from a full repaint:\n" + screen.snapshot() + "\n--- full repaint:\n" + want.snapshot();
			for (let i = 0; i < rows; i += 1) {
				const expected = i < lines.length ? plain(lines[i], columns) : "";
				assert screen.text(i) === expected, "row " + i.toString() + " is " + screen.text(i) + ", wanted " + expected;
			}
		}
	}
}
