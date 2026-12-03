import { mountGuest } from "../../../src/platform/raiser/guest";
import { createSignal } from "../../../src/core/signal";
import { createComponent } from "../../../src/render/component";
import { Host, HostNode, NeonNode } from "../../../src/render/hostTypes";

export { raiserDispatch, raiserDispose } from "../../../src/platform/raiser/guest";

function nothing(host: Host, parent: HostNode, before: HostNode | null): void {}

export function untracked(root: int32): void {
	const [count] = createSignal<int32>(1);
	mountGuest(root, (): NeonNode => createComponent((p: int32): NeonNode => {
		count();
		return nothing;
	}, 0));
}
