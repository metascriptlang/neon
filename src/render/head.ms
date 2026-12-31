import { onCleanup } from "../core/cleanup";
import { Host, HostNode, NeonNode } from "./hostTypes";
import { makeRow, mountApart, removeRow } from "./reconcile";
import { unclaimed } from "./claim";
when (js && !server) {
	import { domHeadRoot } from "../platform/browser/domHead";
}

export function headRootOf(host: Host): ((node: HostNode) => HostNode) | null {
	const own = host.features.headRoot;
	when (js && !server) { if (own === null && host.features.page !== null) { return domHeadRoot; } }
	return own;
}

interface HeadProps {
	children?: NeonNode | null;
}

export function Head(props: HeadProps): NeonNode {
	const children = props.children;
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const rootOf = headRootOf(host);
		if (rootOf === null || children === null) { return; }
		const head = (rootOf as (n: HostNode) => HostNode)(parent);
		const row = makeRow(children as NeonNode);
		unclaimed(host, (): void => { mountApart(host, head, host.firstChild(head), row); });
		onCleanup((): void => { removeRow(host, head, row); });
	};
}
