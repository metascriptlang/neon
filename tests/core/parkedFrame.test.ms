// What a pass made lives until the commit that replaces it (solid-next core.ts parkChildren).
import { createSignal, untrack } from "../../src/core/signal";
import { createMemo, createAsyncMemo } from "../../src/core/memo";
import { createEffect, createRenderEffect } from "../../src/core/effect";
import { createRoot } from "../../src/core/owner";
import { onCleanup } from "../../src/core/cleanup";
import { flush } from "../../src/core/runtime";
import { Cleanup, Dispose } from "../../src/core/types";
import { Gate, gated, release } from "./asyncClock";

test "a memo mounted while what it reads is written and not flushed gives a value it has not released" {
	const [kind, setKind] = createSignal<int32>(0, { ownedWrite: true });
	let made: int32 = 0;
	const released: int32[] = [];
	flush();
	setKind(1);
	let shown: int32 = -1;
	const dispose = createRoot<Dispose>((dispose: Dispose): Dispose => {
		const material = createMemo<int32>((prev: int32 | null): int32 => {
			kind();
			made += 1;
			const id = made;
			onCleanup((): void => { released.push(id); });
			return id;
		});
		const arrived = createMemo<boolean>((prev: boolean | null): boolean => { material(); return true; });
		untrack<boolean>(arrived);
		shown = untrack<int32>(material);
		return dispose;
	});
	assert made === 2 && shown === 1 && !released.includes(shown), `made ${made}, shown ${shown}, released ${released.join(",")}`;
	flush();
	assert released.join(",") === "2,1", "the pass that ran again was never shown, and the first goes at the commit: " + released.join(",");
	dispose();
	assert released.join(",") === "2,1,3", released.join(",");
}

test "a memo waiting for its next value keeps what the shown one made until that value is in" {
	const [id, setId] = createSignal<int32>(1);
	const gates = [new Gate(), new Gate()];
	const log: string[] = [];
	const seen: int32[] = [];
	const dispose = createRoot<Dispose>((dispose: Dispose): Dispose => {
		const value = createAsyncMemo<int32>((prev: int32 | null): Promise<int32> => {
			const at = id();
			onCleanup((): void => { log.push("let go " + at.toString()); });
			return gated<int32>(gates[at - 1], at);
		});
		createEffect<int32>((prev: int32 | null): int32 => value(), (v: int32, prev: int32 | null): Cleanup | null => { seen.push(v); return null; });
		return dispose;
	});
	flush();
	await release(gates[0]);
	assert seen.join(",") === "1" && log.length === 0, "the first is in: " + seen.join(",") + " " + log.join(",");
	setId(2);
	flush();
	assert log.length === 0, "the second is on its way and the first still shown: " + log.join(",");
	await release(gates[1]);
	assert seen.join(",") === "1,2" && log.join(",") === "let go 1", seen.join(",") + " " + log.join(",");
	dispose();
	assert log.join(",") === "let go 1,let go 2", log.join(",");
}

test "what a replaced branch computed does not run again for the write that replaces it" {
	const [item, setItem] = createSignal<string>("a");
	const runs: string[] = [];
	const dispose = createRoot<Dispose>((dispose: Dispose): Dispose => {
		const branch = createMemo<int32>((prev: int32 | null): int32 => {
			const outer = item();
			createRenderEffect<string>(
				(prev: string | null): string => { runs.push(outer + item()); return outer; },
				(v: string, prev: string | null): Cleanup | null => null,
			);
			return runs.length as int32;
		});
		createRenderEffect<int32>((prev: int32 | null): int32 => branch(), (v: int32, prev: int32 | null): Cleanup | null => null);
		return dispose;
	});
	flush();
	setItem("b");
	flush();
	assert runs.join(",") === "aa,bb", runs.join(",");
	dispose();
}

test "a branch whose cleanup throws is still replaced, and the flush then throws" {
	const [show, setShow] = createSignal(true);
	const log: string[] = [];
	const seen: string[] = [];
	const dispose = createRoot<Dispose>((dispose: Dispose): Dispose => {
		const view = createMemo<string>((prev: string | null): string => {
			if (!show()) { return "off"; }
			createRenderEffect<int32>((prev: int32 | null): int32 => 1, (v: int32, prev: int32 | null): Cleanup | null => (): void => { log.push("effect"); });
			onCleanup((): void => { log.push("first"); throw new Error("boom"); });
			return "on";
		});
		createRenderEffect<string>((prev: string | null): string => view(), (v: string, prev: string | null): Cleanup | null => { seen.push(v); return null; });
		return dispose;
	});
	flush();
	setShow(false);
	let said = "";
	try { flush(); } catch (error) { said = error.message; }
	assert said === "boom" && log.join(",") === "effect,first" && seen.join(",") === "on,off", `${said} ${log.join(",")} ${seen.join(",")}`;
	flush();
	setShow(true);
	flush();
	assert seen.join(",") === "on,off,on", seen.join(",");
}
