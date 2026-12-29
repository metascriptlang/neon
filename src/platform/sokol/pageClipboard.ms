@compile("./pageClipboard.c");
import { neonReadPageClipboard, neonWritePageClipboard } from "./pageClipboard.h";
import { ClipboardServices } from "../../api/clipboardServices";

let lastCopied = "";
let asked: int32 = 0;
const waiting = new Map<int32, (text: string) => void>();

@exportName("neonPageClipboardSaid")
export function pageClipboardSaid(ask: int32, text: cstring, refused: int32): void {
	const answer = waiting.get(ask) as (text: string) => void;
	waiting.delete(ask);
	answer(refused === 0 ? text as string : lastCopied);
}

export const pageClipboardServices: ClipboardServices = {
	getClipboard: (): Promise<string> => new Promise<string>((resolve: (text: string) => void): void => {
		asked += 1;
		waiting.set(asked, resolve);
		neonReadPageClipboard(asked);
	}),
	setClipboard: (text: string): void => {
		lastCopied = text;
		neonWritePageClipboard(text);
	},
};
