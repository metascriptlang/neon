// What a history entry keeps, as text. A browser reads and writes it with its own JSON, as solid-router and Vue's router
// leave it to pushState, so a page carries no JSON reader of ours.
when (js) {
	extern function nativeText<T>(state: T): string from "JSON.stringify(#)";
	extern function nativeState<T>(text: string): T from "(t => { try { return JSON.parse(t); } catch { return null; } })(#)";
	extern function fits<T>(state: T, sample: T): boolean from
		"(function fits(v, s, of) { return Array.isArray(s) ? Array.isArray(v) && v.every(x => fits(x, s.length > 0 ? s[0] : of)) : typeof s === 'number' ? (v | 0) === v : typeof s !== 'object' ? typeof v === typeof s : v !== null && typeof v === 'object' && Object.keys(s).every(k => fits(v[k], s[k], s)); })(#, #)";
}

export function stateText<T>(state: T): string {
	when (js) { return nativeText<T>(state); }
	else { return JSON.stringify<T>(state); }
}

// Anything may stand in a page's history. `sample` is one state of the shape wanted, of int32, string, boolean, struct and list; an
// empty list in it holds more of the struct it is in.
export function stateOf<T>(text: string, sample: T): T | null {
	when (js) {
		const state = nativeState<T>(text);
		return fits<T>(state, sample) ? state : null;
	} else {
		const parsed = JSON.parse<T>(text);
		return parsed.ok ? parsed.value : null;
	}
}
