import { Signal } from "../core/signal";

// Signals a host feeds are made at their first read or write, holding the value the platform has then. Made at zero and
// written on that read they would break: a read inside a computation may not write, and hydrate would show the zero first.
export function numberSignals(values: number[]): Signal<number>[] {
	return values.map((value: number): Signal<number> => new Signal<number>(value));
}

export function setNumbers(signals: Signal<number>[], values: number[]): void {
	for (let i = 0; i < values.length; i += 1) { signals[i].set(values[i]); }
}
