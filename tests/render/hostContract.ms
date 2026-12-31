import { Host, HostNode } from "../../src/render/hostTypes";
import { reconcileArrays, Row, rowOf } from "../../src/render/reconcile";
import { Style } from "../../src/render/style";
import { removeAttr, setAttr } from "../../src/render/hostAttrs";
import { setStyle } from "../../src/render/hostStyle";

export const HOST_MOVE_CONTRACT = "abc abc cab abc bac insert-throws remove-throws bac";
export const RECONCILE_CONTRACT = "abc_ cba_ acd_ deac_ b_ _";
export const HOST_PARK_CONTRACT = "z|at holder-owns text-set atz| orphan released-empty released-parked release-held-throws atz removed-release-throws tz released-root";
export const HOST_ATTR_CONTRACT = "_ title=a,id=x id=x id=x,title=b id=x,title=b";

function nameOf(nodes: HostNode[], names: string[], n: HostNode): string {
	for (let i = 0; i < nodes.length; i += 1) {
		if (nodes[i] === n) { return names[i]; }
	}
	return "?";
}

export function childOrder(h: Host, parent: HostNode, nodes: HostNode[], names: string[]): string {
	let out = "";
	let c = h.firstChild(parent);
	while (c !== null) {
		const n = c as HostNode;
		out = out + nameOf(nodes, names, n);
		c = h.nextSibling(n);
	}
	return out;
}

export function hostMoveContract(h: Host, styleOfB: Style | null = null): string {
	const root = h.createElement("holder");
	const a = h.createElement("holder");
	const b = h.createElement("holder");
	const c = h.createElement("holder");
	if (styleOfB !== null) { setStyle(h, b, styleOfB as Style); }
	const nodes: HostNode[] = [a, b, c];
	const names: string[] = ["a", "b", "c"];
	h.append(root, a);
	h.append(root, b);
	h.append(root, c);
	let log = childOrder(h, root, nodes, names);
	h.insertBefore(root, b, b);
	log = log + " " + childOrder(h, root, nodes, names);
	h.insertBefore(root, c, a);
	log = log + " " + childOrder(h, root, nodes, names);
	h.insertBefore(root, c, null);
	log = log + " " + childOrder(h, root, nodes, names);
	h.insertBefore(root, a, c);
	log = log + " " + childOrder(h, root, nodes, names);
	const stranger = h.createElement("holder");
	let insertThrew = false;
	try {
		h.insertBefore(root, h.createElement("holder"), stranger);
	} catch (e) {
		insertThrew = true;
	}
	log = log + (insertThrew ? " insert-throws" : " insert-silent");
	let removeThrew = false;
	try {
		h.removeChild(root, stranger);
	} catch (e) {
		removeThrew = true;
	}
	log = log + (removeThrew ? " remove-throws" : " remove-silent");
	log = log + " " + childOrder(h, root, nodes, names);
	return log;
}

export function reconcileContract(h: Host): string {
	const root = h.createElement("holder");
	const anchor = h.createText("");
	h.append(root, anchor);
	const a = h.createElement("holder");
	const b = h.createElement("holder");
	const c = h.createElement("holder");
	const d = h.createElement("holder");
	const e = h.createElement("holder");
	const nodes: HostNode[] = [a, b, c, d, e, anchor];
	const names: string[] = ["a", "b", "c", "d", "e", "_"];
	const ra = rowOf(a);
	const rb = rowOf(b);
	const rc = rowOf(c);
	const rd = rowOf(d);
	const re = rowOf(e);
	const s1: Row[] = [ra, rb, rc];
	reconcileArrays(h, root, [], s1, anchor);
	let log = childOrder(h, root, nodes, names);
	const s2: Row[] = [rc, rb, ra];
	reconcileArrays(h, root, s1, s2, anchor);
	log = log + " " + childOrder(h, root, nodes, names);
	const s3: Row[] = [ra, rc, rd];
	reconcileArrays(h, root, s2, s3, anchor);
	log = log + " " + childOrder(h, root, nodes, names);
	const s4: Row[] = [rd, re, ra, rc];
	reconcileArrays(h, root, s3, s4, anchor);
	log = log + " " + childOrder(h, root, nodes, names);
	const b2 = h.createElement("holder");
	nodes.push(b2);
	names.push("b");
	const s5: Row[] = [rowOf(b2)];
	reconcileArrays(h, root, s4, s5, anchor);
	log = log + " " + childOrder(h, root, nodes, names);
	reconcileArrays(h, root, s5, [], anchor);
	log = log + " " + childOrder(h, root, nodes, names);
	return log;
}

export function hostAttrContract(h: Host, read: (n: HostNode) => string): string {
	const n = h.createElement("view");
	removeAttr(h, n, "title");
	let log = read(n);
	setAttr(h, n, "title", "a");
	setAttr(h, n, "id", "x");
	log = log + " " + read(n);
	removeAttr(h, n, "title");
	log = log + " " + read(n);
	setAttr(h, n, "title", "b");
	log = log + " " + read(n);
	removeAttr(h, n, "missing");
	log = log + " " + read(n);
	return log;
}

export function hostParkContract(h: Host): string {
	const root = h.createElement("view");
	const holder = h.createElement("holder");
	const a = h.createElement("view");
	const t = h.createText("x");
	const z = h.createElement("view");
	const nodes: HostNode[] = [a, t, z];
	const names: string[] = ["a", "t", "z"];
	h.append(root, a);
	h.append(root, t);
	h.append(root, z);
	h.insertBefore(holder, a, null);
	h.insertBefore(holder, t, null);
	let log = childOrder(h, root, nodes, names) + "|" + childOrder(h, holder, nodes, names);
	log = log + (h.parentOf(a) === holder && h.parentOf(t) === holder ? " holder-owns" : " holder-lost");
	h.setText(t, "y");
	log = log + " text-set";
	h.insertBefore(root, a, z);
	h.insertBefore(root, t, z);
	log = log + " " + childOrder(h, root, nodes, names) + "|" + childOrder(h, holder, nodes, names);
	log = log + (h.parentOf(root) === null && h.parentOf(a) === root ? " orphan" : " parented");
	h.release(holder);
	log = log + " released-empty";
	const parked = h.createElement("view");
	h.insertBefore(parked, h.createElement("view"), null);
	h.release(parked);
	log = log + " released-parked";
	let heldThrew = false;
	try {
		h.release(a);
	} catch (e) {
		heldThrew = true;
	}
	log = log + (heldThrew ? " release-held-throws" : " release-held-silent");
	log = log + " " + childOrder(h, root, nodes, names);
	h.removeChild(root, a);
	let removedThrew = false;
	try {
		h.release(a);
	} catch (e) {
		removedThrew = true;
	}
	log = log + (removedThrew ? " removed-release-throws" : " removed-release-frees-again");
	log = log + " " + childOrder(h, root, nodes, names);
	h.release(root);
	return log + " released-root";
}
