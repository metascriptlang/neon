// Reads Chrome's `Animation` trace events: 'b' begins an animation, an 'n' event carries compositeFailed
// (a bitmask of Chromium's CompositorAnimations::FailureReason) and unsupportedProperties when it did not compose.
export function compositing(events) {
	const begun = new Set();
	const failures = new Map();
	for (const e of events) {
		if (e.name !== "Animation") continue;
		const id = e.id2?.local ?? e.id;
		if (e.ph === "b") begun.add(id);
		const d = e.args?.data;
		if (d?.compositeFailed) {
			const seen = failures.get(id) ?? { mask: 0, unsupported: new Set() };
			seen.mask |= d.compositeFailed;
			for (const u of d.unsupportedProperties ?? []) seen.unsupported.add(u);
			failures.set(id, seen);
		}
	}
	const unsupported = new Set([...failures.values()].flatMap((f) => [...f.unsupported]));
	return {
		traced: begun.size,
		failed: failures.size,
		unsupported: [...unsupported],
		failures: [...failures.entries()].map(([id, f]) => ({ id, mask: f.mask, unsupported: [...f.unsupported] })),
	};
}
