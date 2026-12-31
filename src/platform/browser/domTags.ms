import { HostNode } from "../../render/hostTypes";
import { NeonEvent } from "../../render/event";

// A tag that is more than one plain element. Its component, or the function that names it (hostImage.ms and the others),
// registers it, so a page holds the code of the tags it writes.
export interface TagElement {
	create: (tag: string) => HostNode;
	adopt: (node: HostNode, tag: string) => void;
	writeAttr: (node: HostNode, name: string, value: string) => boolean;
	addEvent: (node: HostNode, type: string, handler: (e: NeonEvent) => void) => boolean;
	release: (node: HostNode) => void;
}

const tags = new Map<string, TagElement>();
const elements: TagElement[] = [];

export function registerTag(tag: string, element: TagElement): void {
	if (tags.has(tag)) { throw new Error(`registerTag: <${tag}> is registered twice`); }
	tags.set(tag, element);
	if (elements.indexOf(element) < 0) { elements.push(element); }
}

export function isRegisteredTag(tag: string): boolean {
	return tags.has(tag);
}

export function createTag(tag: string): HostNode {
	return (tags.get(tag) as TagElement).create(tag);
}

export function adoptTag(node: HostNode, tag: string): HostNode {
	(tags.get(tag) as TagElement).adopt(node, tag);
	return node;
}

export function writeTagAttr(node: HostNode, name: string, value: string): boolean {
	for (const element of elements) {
		if (element.writeAttr(node, name, value)) { return true; }
	}
	return false;
}

export function addTagEvent(node: HostNode, type: string, handler: (e: NeonEvent) => void): boolean {
	for (const element of elements) {
		if (element.addEvent(node, type, handler)) { return true; }
	}
	return false;
}

export function releaseTag(node: HostNode): void {
	for (const element of elements) { element.release(node); }
}
