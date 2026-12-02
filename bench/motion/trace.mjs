// Reads Chrome's `Animation` trace events: 'b' begins an animation, an 'n' event carries compositeFailed
// (a bitmask of Chromium's CompositorAnimations::FailureReason) and unsupportedProperties when it did not compose.
export function compositing(events) {
	const begun = new Set();
	const failed = new Set();
	const unsupported = new Set();
	for (const e of events) {
		if (e.name !== "Animation") continue;
		const id = e.id2?.local ?? e.id;
		if (e.ph === "b") begun.add(id);
		const d = e.args?.data;
		if (d?.compositeFailed) failed.add(id);
		for (const u of d?.unsupportedProperties ?? []) unsupported.add(u);
	}
	return { traced: begun.size, failed: failed.size, unsupported: [...unsupported] };
}
