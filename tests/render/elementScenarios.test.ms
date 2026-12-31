// Programs of several elements against tests/render/contract/<name>.txt, on C and JS alike; RECORD=1 writes the files again.
import { handlers } from "./contract/handlers";
import { hydrated } from "./contract/hydrated";
import { pendingLines } from "./contract/pending";
import { plainState } from "./contract/plainState";
import { heldTo } from "./contract/record";
import { rows } from "./contract/rows";

test "handlers, context, cleanups and throwing fields" {
	const diff = heldTo("tests/render/contract/handlers.txt", handlers);
	assert diff === "", diff;
}

test "spreads, sheets, rows, refs and nested presses" {
	const diff = heldTo("tests/render/contract/rows.txt", rows);
	assert diff === "", diff;
}

test "plain state moved before a signal" {
	const diff = heldTo("tests/render/contract/plainState.txt", plainState);
	assert diff === "", diff;
}

test "a page, its hydration and breakpoint blocks" {
	const diff = heldTo("tests/render/contract/hydrated.txt", hydrated);
	assert diff === "", diff;
}

test "pending and rejected values in props and style fields" {
	const diff = heldTo("tests/render/contract/pending.txt", await pendingLines());
	assert diff === "", diff;
}
