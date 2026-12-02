import { KeyDecoder, TerminalInput } from "../../src/platform/terminal/keys";
import { bytesOf } from "./terminalHarness";

function quote(text: string): string {
	return "\"" + text.split("\n").join("\\n").split("\x1b").join("\\u001b").split("\x03").join("\\u0003") + "\"";
}

function show(input: TerminalInput): string {
	let s = input.kind + ":";
	if (input.ctrl) { s += "C-"; }
	if (input.alt) { s += "A-"; }
	if (input.shift) { s += "S-"; }
	if (input.kind === "mouse") { return s + input.button.toString() + (input.pressed ? "v" : "^") + "@" + input.x.toString() + "," + input.y.toString(); }
	if (input.kind === "paste") { return s + quote(input.text); }
	return s + quote(input.key);
}

function showAll(inputs: TerminalInput[]): string {
	return inputs.map(show).join(" ");
}

function decode(s: string): string {
	const decoder = new KeyDecoder();
	const out = decoder.feed(bytesOf(s));
	for (const k of decoder.flush()) { out.push(k); }
	return showAll(out);
}

test "printable text and UTF-8 decode, also one byte per read" {
	assert decode("ab") === 'key:"a" key:"b"', decode("ab");
	assert decode("é€😀") === 'key:"é" key:"€" key:"😀"', decode("é€😀");
	const decoder = new KeyDecoder();
	const out: TerminalInput[] = [];
	const bytes = bytesOf("é€😀");
	for (const b of bytes) {
		for (const k of decoder.feed([b])) { out.push(k); }
	}
	assert showAll(out) === 'key:"é" key:"€" key:"😀"', "one byte per read: " + showAll(out);
	assert !decoder.waiting(), "nothing waits after complete characters";
	assert out[2].text === "😀", "a key carries the text it types";
}

test "a bad or cut UTF-8 sequence becomes the replacement character" {
	assert showAll(new KeyDecoder().feed([0xff])) === 'key:"�"', "a lead byte that cannot start a character";
	const decoder = new KeyDecoder();
	assert decoder.feed([0xe2, 0x82]).length === 0 && decoder.waiting(), "a cut character waits for its tail";
	assert showAll(decoder.flush()) === 'key:"�"', "and settles as the replacement when no tail comes";
	assert showAll(new KeyDecoder().feed([0xe2, 0x41])) === 'key:"�" key:"A"', "a continuation byte missing";
}

test "control bytes name their keys" {
	assert decode("\r") === 'key:"Enter"', decode("\r");
	assert decode("\n") === 'key:"Enter"', "a line feed is Enter too";
	assert decode("\t") === 'key:"Tab"', decode("\t");
	assert decode("\x7f") === 'key:"Backspace"', decode("\x7f");
	assert decode("\x08") === 'key:"Backspace"', decode("\x08");
	assert decode("\x03") === 'key:C-"c"', "ctrl-c is the key c with ctrl: " + decode("\x03");
	assert decode("\x01") === 'key:C-"a"', decode("\x01");
	assert decode("\x00") === 'key:C-" "', decode("\x00");
	assert decode(" ") === 'key:" "', decode(" ");
}

test "escape sequences decode to arrows, home, end, delete, page keys and function keys" {
	assert decode("\x1b[A\x1b[B\x1b[C\x1b[D") === 'key:"ArrowUp" key:"ArrowDown" key:"ArrowRight" key:"ArrowLeft"', "CSI arrows";
	assert decode("\x1bOA\x1bOD") === 'key:"ArrowUp" key:"ArrowLeft"', "application-mode arrows";
	assert decode("\x1b[H\x1b[F\x1b[1~\x1b[4~") === 'key:"Home" key:"End" key:"Home" key:"End"', "home and end in each spelling";
	assert decode("\x1b[3~\x1b[2~\x1b[5~\x1b[6~") === 'key:"Delete" key:"Insert" key:"PageUp" key:"PageDown"', "tilde keys";
	assert decode("\x1bOP\x1bOQ\x1bOR\x1bOS") === 'key:"F1" key:"F2" key:"F3" key:"F4"', "F1 to F4 as SS3";
	assert decode("\x1b[15~\x1b[17~\x1b[21~\x1b[23~\x1b[24~") === 'key:"F5" key:"F6" key:"F10" key:"F11" key:"F12"', "F5 to F12";
	assert decode("\x1b[Z") === 'key:S-"Tab"', "back-tab is shift-Tab";
	assert decode("\x1b[1;5C") === 'key:C-"ArrowRight"', decode("\x1b[1;5C");
	assert decode("\x1b[3;2~") === 'key:S-"Delete"', decode("\x1b[3;2~");
	assert decode("\x1b[1;3A") === 'key:A-"ArrowUp"', decode("\x1b[1;3A");
	assert decode("\x1b[99X!") === 'key:"!"', "an unknown sequence is dropped and the next key survives: " + decode("\x1b[99X!");
}

test "an arrow split across two reads decodes, and nothing is emitted before it completes" {
	const decoder = new KeyDecoder();
	assert decoder.feed([0x1b]).length === 0, "ESC alone waits";
	assert decoder.waiting(), "and asks for a timeout";
	assert decoder.feed([0x5b]).length === 0, "ESC [ still waits";
	assert showAll(decoder.feed([0x41])) === 'key:"ArrowUp"', "the final byte completes it";
	assert !decoder.waiting(), "nothing waits afterwards";
	const split = new KeyDecoder();
	assert split.feed(bytesOf("\x1b[1;")).length === 0, "a modifier sequence cut inside its parameters waits";
	assert showAll(split.feed(bytesOf("5D"))) === 'key:C-"ArrowLeft"', "and completes";
}

test "a lone escape settles as Escape on flush, a cut sequence as Escape then its characters" {
	const lone = new KeyDecoder();
	assert lone.feed([0x1b]).length === 0, "no key before the timeout";
	assert showAll(lone.flush()) === 'key:"Escape"', "Escape after it";
	const cut = new KeyDecoder();
	cut.feed(bytesOf("\x1b[1"));
	assert showAll(cut.flush()) === 'key:"Escape" key:"[" key:"1"', showAll(cut.flush());
	assert decode("\x1b\x1b") === 'key:A-"Escape"', decode("\x1b\x1b");
}

test "escape then a character is that character with alt" {
	assert decode("\x1bx") === 'key:A-"x"', decode("\x1bx");
	assert decode("\x1b\x7f") === 'key:A-"Backspace"', decode("\x1b\x7f");
	assert decode("\x1bé") === 'key:A-"é"', decode("\x1bé");
	assert decode("\x1b\r") === 'key:A-"Enter"', decode("\x1b\r");
}

test "bracketed paste arrives as one verbatim text, whatever the reads cut" {
	assert decode("\x1b[200~hello\nworld\x1b[201~x") === 'paste:"hello\\nworld" key:"x"', decode("\x1b[200~hello\nworld\x1b[201~x");
	assert decode("\x1b[200~a\x1b[Ab\x03\x1b[201~") === 'paste:"a\\u001b[Ab\\u0003"', "keys inside a paste stay text: " + decode("\x1b[200~a\x1b[Ab\x03\x1b[201~");
	const decoder = new KeyDecoder();
	const bytes = bytesOf("\x1b[200~café 😀 end\x1b[201~");
	const out: TerminalInput[] = [];
	for (const b of bytes) {
		for (const k of decoder.feed([b])) { out.push(k); }
	}
	assert showAll(out) === 'paste:"café 😀 end"', "one byte per read: " + showAll(out);
	assert decode("\x1b[200~\x1b[201~") === 'paste:""', "an empty paste is an empty text";
	const open = new KeyDecoder();
	assert open.feed(bytesOf("\x1b[200~still going")).length === 0 && !open.waiting(), "an open paste emits nothing and does not time out";
}

test "SGR mouse reports decode to a button, a position and press or release; wheel and motion are dropped" {
	assert decode("\x1b[<0;10;5M") === "mouse:1v@9,4", decode("\x1b[<0;10;5M");
	assert decode("\x1b[<0;10;5m") === "mouse:1^@9,4", decode("\x1b[<0;10;5m");
	assert decode("\x1b[<2;1;1M") === "mouse:3v@0,0", decode("\x1b[<2;1;1M");
	assert decode("\x1b[<64;3;3M\x1b[<32;3;3Mz") === 'key:"z"', "wheel and motion do not become keys";
	const decoder = new KeyDecoder();
	assert decoder.feed(bytesOf("\x1b[<0;1")).length === 0, "a report cut in the middle waits";
	assert showAll(decoder.feed(bytesOf("2;7M"))) === "mouse:1v@11,6", "and completes";
}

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

test "the keys do not depend on where the reads are cut" {
	const pieces = ["\x1b", "[", "O", "A", "1", ";", "5", "~", "3", "<", "M", "m", "2", "0", "\x1b[200~", "\x1b[201~", "x", "é", "€", "😀", "\r", "\x7f", "\x03", " "];
	const random = new Lcg(7);
	for (let round = 0; round < 60; round += 1) {
		let text = "";
		const count = 1 + random.below(24);
		for (let k = 0; k < count; k += 1) { text += pieces[random.below(pieces.length)]; }
		const bytes = bytesOf(text);
		const whole = new KeyDecoder();
		const expected = whole.feed(bytes);
		for (const k of whole.flush()) { expected.push(k); }
		const cut = new KeyDecoder();
		const got: TerminalInput[] = [];
		let at = 0;
		while (at < bytes.length) {
			const take = 1 + random.below(5);
			for (const k of cut.feed(bytes.slice(at, at + take))) { got.push(k); }
			at += take;
		}
		for (const k of cut.flush()) { got.push(k); }
		assert showAll(got) === showAll(expected), "cut reads differ for " + quote(text) + ": " + showAll(got) + " vs " + showAll(expected);
	}
}
