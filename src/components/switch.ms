import { NeonEvent } from "../render/event";
import { Style } from "../render/style";
import { Accessor } from "../core/signal";
import { NeonNode, addEvents } from "../render/node";
import { Host, HostNode } from "../render/hostTypes";
import { BasedElement, NoKids, Wire } from "../render/hostTag";
import { addEvent } from "../render/hostEvents";
import { place } from "../render/reconcile";
import { ResponderHandlers } from "../render/responder";
import { AccessibilityProps, ViewHandle, responderEntry, touchEvents } from "./primitives";

when (c && !server && (ios || android || ((macos || windows) && !testBuild))) {
	import "../platform/native/switch";
}

export interface SwitchHeldProps {
	onValueChange?: ((value: boolean) => void) | null;
}

export interface SwitchProps extends AccessibilityProps, SwitchHeldProps {
	value?: Accessor<boolean> | null;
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

export function keepTouch(host: Host, node: HostNode): void {
	const entry = responderEntry(host, KEEPS_TOUCH);
	entry.node = node;
	addEvents(host, node, touchEvents(entry));
}

export function changingSwitch(tag: string, props: SwitchHeldProps, wire: Wire, kids: NeonNode | null, take: Wire | null): NeonNode {
	return (host: Host, parent: HostNode, before: HostNode | null): void => {
		const node = host.createElement(tag);
		keepTouch(host, node);
		wire(host, node);
		const change = props.onValueChange;
		if (change !== null) { addEvent(host, node, "onValueChange", (e: NeonEvent): void => { change(e.value === "true"); }); }
		if (take !== null) { take(host, node); }
		place(host, parent, node, before);
	};
}

export function Switch(props: SwitchProps): BasedElement<"switch", SwitchHeldProps, NoKids> { return { tag: "switch", held: changingSwitch, base: keepTouch }; }
