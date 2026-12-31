import { NeonEvent } from "../render/event";
import { Style, layerStyles } from "../render/style";
import { Accessor } from "../core/signal";
import { NeonNode } from "../render/node";
import { Host, HostNode } from "../render/hostTypes";
import { BasedElement, NoKids, Wire } from "../render/hostTag";
import { bindStyleAll } from "../render/bind";
import { setAttr } from "../render/hostAttrs";
import { setStyle } from "../render/hostStyle";
import { place } from "../render/reconcile";
import { AccessibilityProps } from "./primitives";

when (c && !server && (ios || android || ((macos || windows) && !testBuild))) {
	import "../platform/native/activityIndicator";
}

export type IndicatorSize = "small" | "large";

export interface ActivityIndicatorHeldProps {
	size?: Accessor<IndicatorSize> | null;
	style?: Accessor<Style> | null;
}

export interface ActivityIndicatorProps extends AccessibilityProps, ActivityIndicatorHeldProps {
	animating?: Accessor<boolean> | null;
	color?: Accessor<string> | null;
	hidesWhenStopped?: Accessor<boolean> | null;
	onLayout?: ((e: NeonEvent) => void) | null;
}

const SMALL: Style = { width: 20, height: 20, alignItems: "center", justifyContent: "center" };
const LARGE: Style = { width: 36, height: 36, alignItems: "center", justifyContent: "center" };

function turning(host: Host, node: HostNode): void {
	setAttr(host, node, "animating", "true");
	setAttr(host, node, "accessibilityRole", "progressbar");
}

export function smallIndicator(host: Host, node: HostNode): void {
	turning(host, node);
	setStyle(host, node, SMALL);
}

export function sizedIndicator(tag: string, props: ActivityIndicatorHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const { size, style } = props;
		const node = host.createElement(tag);
		turning(host, node);
		wire(host, node);
		bindStyleAll(host, node, (): Style => {
			const base = size !== null && size() === "large" ? LARGE : SMALL;
			return style === null ? base : layerStyles([base, style()]);
		});
		place(host, parent, node, before);
	};
}

export function ActivityIndicator(props: ActivityIndicatorProps): BasedElement<"activityindicator", ActivityIndicatorHeldProps, NoKids> { return { tag: "activityindicator", held: sizedIndicator, base: smallIndicator }; }
