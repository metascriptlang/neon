import { pace } from "./pace";

export const SILENCE: string = "silence";
export function duelPace(): string { return pace(); }

test "a test runs nothing in the app, so what it reads reaches no reader of this module" {
	assert pace() === "place", pace();
}
