import { Host, HostNode, mockHost } from "../../src/render/host";
import { NeonEvent } from "../../src/render/event";

const base = mockHost();
const host: Host = {
	...base,
	features: {
		setAttr: (node: HostNode, name: string, value: string): void => {},
		removeAttr: (node: HostNode, name: string): void => {},
		setStyleProp: null,
		setStyleClass: null,
		addEvent: (node: HostNode, name: string, handler: (e: NeonEvent) => void): void => {},
		voidArea: null,
		scrollTo: null,
		measureText: null,
	},
};
console.log(host.features.setStyleProp === null);
