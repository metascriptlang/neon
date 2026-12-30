import { NeonEvent } from "../render/event";
import { Style } from "../render/style";
import { Accessor } from "../core/signal";
import { NeonNode, RefFn, VAttr, VEvent, hostElement, evt } from "../render/node";
import { Host, HostNode } from "../render/hostTypes";
import { ResponderEntry, ResponderHandlers, parentResponder, responderUnmounted } from "../render/responder";
import { onCleanup } from "../core/cleanup";
import { AccessibilityProps, ViewHandle, accessibilityAttrs, flagAttr, stringAttr, touchEvents, viewGrab, viewMount, viewRef } from "./primitives";
import { switchTag } from "../render/hostControls";

when (c && !server && ((ios && !neonSwiftUI) || android || ((macos || windows) && !testBuild))) {
	import "../platform/native/switch";
}

interface SwitchProps extends AccessibilityProps {
	value?: Accessor<boolean> | null;
	onValueChange?: ((value: boolean) => void) | null;
	disabled?: Accessor<boolean> | null;
	thumbColor?: Accessor<string> | null;
	trackColorOn?: Accessor<string> | null;
	trackColorOff?: Accessor<string> | null;
	style?: Accessor<Style> | null;
	ref?: ((handle: ViewHandle) => void) | null;
	onLayout?: ((e: NeonEvent) => void) | null;
}

// A Switch takes the touch on it and gives it to nobody, disabled too, so a Pressable around it hears no press (RN Switch.js:289).
const KEEPS_TOUCH: ResponderHandlers = {
	onStartShouldSetResponder: (e: NeonEvent): boolean => true, onStartShouldSetResponderCapture: null,
	onMoveShouldSetResponder: null, onMoveShouldSetResponderCapture: null,
	onResponderGrant: null, onResponderReject: null, onResponderStart: null, onResponderMove: null, onResponderEnd: null,
	onResponderRelease: null, onResponderTerminate: null, onResponderTerminationRequest: (e: NeonEvent): boolean => false,
};

export function Switch(props: SwitchProps): NeonNode {
	const attrs: VAttr[] = [];
	flagAttr(attrs, "value", props.value);
	flagAttr(attrs, "disabled", props.disabled);
	stringAttr(attrs, "thumbColor", props.thumbColor);
	stringAttr(attrs, "trackColorOn", props.trackColorOn);
	stringAttr(attrs, "trackColorOff", props.trackColorOff);
	accessibilityAttrs(props, attrs);
	const entry = new ResponderEntry(KEEPS_TOUCH, parentResponder());
	const evts: VEvent[] = touchEvents(entry);
	const change = props.onValueChange;
	if (change !== null) {
		evts.push(evt("onValueChange", (e: NeonEvent): void => { (change as (v: boolean) => void)(e.value === "true"); }));
	}
	if (props.onLayout !== null) { evts.push(evt("onLayout", props.onLayout as (e: NeonEvent) => void)); }
	let style: (() => Style) | null = null;
	if (props.style !== null) { style = props.style as () => Style; }
	const handle = viewRef(props.ref);
	const grab = viewGrab(handle);
	const node = viewMount(handle, hostElement(switchTag(), attrs, evts, null, style, (n: HostNode): void => {
		entry.node = n;
		if (grab !== null) { (grab as RefFn)(n); }
	}));
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		entry.host = host;
		onCleanup((): void => { responderUnmounted(entry); });
		node(host, parent, before);
	};
}
