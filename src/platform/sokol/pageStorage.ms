@compile("./pageStorage.c");
import { neonStorage } from "./pageStorage.h";
import { StorageServices } from "../../api/storageServices";

enum Op {
	Get,
	Set,
	Remove,
	Clear,
	Count,
	Key,
}

function ask(op: Op, key: string, value: string): string | null {
	const answer = neonStorage(op as int32, key, value) as string;
	const said = answer.slice(1, answer.length);
	if (answer.startsWith("e")) { throw new Error(`AsyncStorage: the browser refused: ${said}`); }
	return answer.startsWith("v") ? said : null;
}

function storageKeys(): string[] {
	const keys: string[] = [];
	const count = parseFloat(ask(Op.Count, "", "") ?? "0");
	for (let i = 0; i < count; i += 1) { keys.push(ask(Op.Key, `${i}`, "") ?? ""); }
	return keys;
}

export const pageStorageServices: StorageServices = {
	storageGet: (key: string): string | null => ask(Op.Get, key, ""),
	storageSet: (key: string, value: string): void => { ask(Op.Set, key, value); },
	storageRemove: (key: string): void => { ask(Op.Remove, key, ""); },
	storageClear: (): void => { ask(Op.Clear, "", ""); },
	storageKeys,
};
