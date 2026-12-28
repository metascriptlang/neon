import { JsonValue, JsonKind, parseJson } from "std/serialize/json";
import { int32From } from "../render/int32From";
import { jsonObject, jsonString, jsonNumber, jsonInt, jsonBool, jsonNull, jsonArray } from "std/serialize/json/builder";
import { stringify } from "std/serialize/json/stringify";
import { getDynamicField } from "std/serialize/json/accessors";
import { DevNode, DevDriver, devDriver } from "./driver";
import { onDevEvent, DEV_EVENTS_VERSION } from "./events";
import { refreshMounted } from "../render/refresh";

when (hcr) {
	import { env } from "std/process";
	import { createSocket, bind, listen, setNonBlocking, acceptNonBlock, recvNonBlock, sendNonBlock, close } from "std/net";
}

export const PARSE_ERROR = -32700;
export const INVALID_REQUEST = -32600;
export const METHOD_NOT_FOUND = -32601;
export const INVALID_PARAMS = -32602;
export const APP_ERROR = -32000;

export class ControlSession {
	send: (line: string) => void;
	unsubscribe: (() => void) | null = null;

	constructor(send: (line: string) => void) {
		this.send = send;
	}
}

export function closeSession(session: ControlSession): void {
	const off = session.unsubscribe;
	session.unsubscribe = null;
	if (off !== null) { off(); }
}

class ControlError extends Error {
	code: int32;

	constructor(code: int32, message: string) {
		super(message);
		this.code = code;
	}
}

function reply(id: JsonValue, result: JsonValue): string {
	return stringify(jsonObject(["jsonrpc", "id", "result"], [jsonString("2.0"), id, result]), false);
}

function failure(id: JsonValue, code: int32, message: string): string {
	const error = jsonObject(["code", "message"], [jsonInt(code as int64), jsonString(message)]);
	return stringify(jsonObject(["jsonrpc", "id", "error"], [jsonString("2.0"), id, error]), false);
}

function anchor(n: DevNode): boolean {
	return n.tag === "" && n.text === "" && n.value === null && n.children.length === 0 && n.w === 0.0 && n.h === 0.0;
}

function shown(n: DevNode): DevNode[] {
	return n.children.filter((c: DevNode): boolean => !anchor(c));
}

function nodeJson(n: DevNode, id: string): JsonValue {
	const children: JsonValue[] = [];
	const kids = shown(n);
	for (let i = 0; i < kids.length; i += 1) { children.push(nodeJson(kids[i], id === "" ? `${i}` : `${id}.${i}`)); }
	const frame = jsonArray([jsonNumber(n.x as number), jsonNumber(n.y as number), jsonNumber(n.w as number), jsonNumber(n.h as number)]);
	return jsonObject(
		["id", "tag", "text", "value", "focused", "pressable", "frame", "children"],
		[jsonString(id), jsonString(n.tag), jsonString(n.text), n.value === null ? jsonNull() : jsonString(n.value as string), jsonBool(n.focused), jsonBool(n.pressable), frame, jsonArray(children)],
	);
}

function findById(n: DevNode, path: string): DevNode | null {
	if (path === "") { return n; }
	let cur = n;
	for (const part of path.split(".")) {
		const at = int32From(part);
		const kids = shown(cur);
		if (at === null || `${at}` !== part || at < 0 || at >= kids.length) { return null; }
		cur = kids[at];
	}
	return cur;
}

function findByText(n: DevNode, text: string): DevNode | null {
	if (n.text === text || n.value === text) { return n; }
	for (const c of n.children) {
		const hit = findByText(c, text);
		if (hit !== null) { return hit; }
	}
	return null;
}

function stringParam(params: JsonValue, name: string): string {
	const v = getDynamicField(params, name);
	if (v.kind !== JsonKind.String) { throw new ControlError(INVALID_PARAMS as int32, `params.${name} must be a string`); }
	return v.strVal;
}

function driverOrFail(): DevDriver {
	const d = devDriver();
	if (d === null) { throw new ControlError(APP_ERROR as int32, "no UI driver: this host has not opened a surface the control channel can drive"); }
	return d as DevDriver;
}

function components(): JsonValue {
	const out: JsonValue[] = [];
	for (const c of refreshMounted()) {
		const keys: string[] = [];
		const values: JsonValue[] = [];
		for (const kept of c.state) {
			keys.push(kept.key);
			values.push(jsonString(kept.value));
		}
		out.push(jsonObject(["component", "module", "broken", "state"], [jsonString(c.name), jsonString(c.module), jsonBool(c.broken), jsonObject(keys, values)]));
	}
	return jsonArray(out);
}

function pingMethod(session: ControlSession, params: JsonValue): JsonValue {
	const d = devDriver();
	return jsonObject(["protocol", "host"], [jsonInt(DEV_EVENTS_VERSION as int64), d === null ? jsonNull() : jsonString(d.host)]);
}

function pressMethod(session: ControlSession, params: JsonValue): JsonValue {
	const d = driverOrFail();
	const root = d.tree();
	const target = stringParam(params, "target");
	const found = target.startsWith("text:") ? findByText(root, target.substring(5)) : findById(root, target);
	if (found === null) { throw new ControlError(INVALID_PARAMS as int32, `press: no node matches "${target}"; read "tree" for ids, or use "text:<exact text>"`); }
	const n = found as DevNode;
	const x = n.x + n.w / 2.0;
	const y = n.y + n.h / 2.0;
	d.pressAt(x, y);
	return jsonObject(["x", "y"], [jsonNumber(x as number), jsonNumber(y as number)]);
}

function typeMethod(session: ControlSession, params: JsonValue): JsonValue {
	driverOrFail().type(stringParam(params, "text"));
	return jsonBool(true);
}

function subscribeMethod(session: ControlSession, params: JsonValue): JsonValue {
	if (session.unsubscribe === null) {
		session.unsubscribe = onDevEvent((line: string): void => {
			session.send(`{"jsonrpc":"2.0","method":"event","params":${line}}`);
		});
	}
	return jsonBool(true);
}

function evalMethod(session: ControlSession, params: JsonValue): JsonValue {
	throw new ControlError(METHOD_NOT_FOUND as int32, "eval needs the compiler half (msc compiles the snippet against the running build); see docs/DEVTOOLS.md §Build events and eval");
}

interface ControlMethod {
	name: string;
	run: (session: ControlSession, params: JsonValue) => JsonValue;
}

const METHODS: ControlMethod[] = [
	{ name: "ping", run: pingMethod },
	{ name: "tree", run: (session: ControlSession, params: JsonValue): JsonValue => nodeJson(driverOrFail().tree(), "") },
	{ name: "components", run: (session: ControlSession, params: JsonValue): JsonValue => components() },
	{ name: "press", run: pressMethod },
	{ name: "type", run: typeMethod },
	{ name: "subscribe", run: subscribeMethod },
	{ name: "eval", run: evalMethod },
];

export const CONTROL_METHODS = METHODS.map((m: ControlMethod): string => m.name);

function call(session: ControlSession, method: string, params: JsonValue): JsonValue {
	for (const m of METHODS) {
		if (m.name === method) { return m.run(session, params); }
	}
	throw new ControlError(METHOD_NOT_FOUND as int32, `unknown method "${method}"; known: ${CONTROL_METHODS.join(", ")}`);
}

export function handleRequest(session: ControlSession, line: string): void {
	const parsed = parseJson(line);
	if (!parsed.ok) {
		session.send(failure(jsonNull(), PARSE_ERROR as int32, `parse error: ${parsed.error}`));
		return;
	}
	const request = parsed.value;
	const idField = getDynamicField(request, "id");
	const notification = idField.kind === JsonKind.Null;
	const methodField = getDynamicField(request, "method");
	if (request.kind !== JsonKind.Object || methodField.kind !== JsonKind.String) {
		session.send(failure(idField, INVALID_REQUEST as int32, "a request is an object with a string \"method\""));
		return;
	}
	try {
		const result = call(session, methodField.strVal, getDynamicField(request, "params"));
		if (!notification) { session.send(reply(idField, result)); }
	} catch (e) {
		if (notification) { return; }
		if (e instanceof ControlError) {
			session.send(failure(idField, e.code, e.message));
		} else {
			session.send(failure(idField, APP_ERROR as int32, `${methodField.strVal} threw: ${e.message}`));
		}
	}
}

export const MAX_REQUEST_LINE = 1048576;

export interface ControlClient {
	fd: int32;
	pending: uint8[];
	input: string;
	output: string;
	session: ControlSession;
}

let listening = false;
let listener: int32 = -1;
const clients: ControlClient[] = [];

function openListener(): void {
	when (hcr) {
		const port = env.get("NEON_CONTROL");
		if (port === "") { return; }
		const n = int32From(port);
		if (n === null || `${n}` !== port || n <= 0 || n > 65535) { throw new Error(`NEON_CONTROL must be a TCP port, got "${port}"`); }
		const fd = createSocket();
		if (fd < 0 || bind(fd, "127.0.0.1", n) !== 0 || listen(fd, 4 as int32) !== 0) {
			throw new Error(`neon devtools: cannot listen on 127.0.0.1:${n} (NEON_CONTROL); is another app holding it?`);
		}
		setNonBlocking(fd);
		listener = fd;
		console.log(`neon devtools: control channel on 127.0.0.1:${n}`);
	}
}

export function feedClient(c: ControlClient, chunk: string): boolean {
	const scanFrom = c.input.length;
	c.input += chunk;
	let start = 0;
	for (let nl = c.input.indexOf("\n", scanFrom); nl >= 0; nl = c.input.indexOf("\n", start)) {
		const line = c.input.substring(start, nl).trim();
		start = nl + 1;
		if (line !== "") { handleRequest(c.session, line); }
	}
	if (start > 0) { c.input = c.input.substring(start); }
	if (c.input.length <= MAX_REQUEST_LINE) { return true; }
	c.session.send(failure(jsonNull(), INVALID_REQUEST as int32, `request line exceeds ${MAX_REQUEST_LINE} bytes; closing the connection`));
	return false;
}

export function feedBytes(c: ControlClient, chunk: Readonly<Span<uint8>>): boolean {
	for (let i = 0; i < chunk.length; i += 1) { c.pending.push(chunk[i]); }
	let end = c.pending.length;
	while (end > 0 && c.pending[end - 1] !== 10) { end -= 1; }
	if (end === 0) {
		if (c.pending.length <= MAX_REQUEST_LINE) { return true; }
		end = c.pending.length;
	}
	const lines = c.pending.slice(0, end);
	c.pending = c.pending.slice(end);
	return feedClient(c, lines.asString());
}

function flush(c: ControlClient): boolean {
	when (hcr) {
		while (c.output.length > 0) {
			const sent = sendNonBlock(c.fd, c.output, 0 as int32);
			if (sent < 0) { return false; }
			if (sent === 0) { return true; }
			c.output = c.output.substring(sent);
		}
	}
	return true;
}

function drop(at: int32): void {
	const c = clients[at];
	closeSession(c.session);
	when (hcr) { close(c.fd); }
	clients.splice(at, 1);
}

export function pollControl(): void {
	if (!listening) {
		listening = true;
		openListener();
	}
	if (listener < 0) { return; }
	when (hcr) {
		for (let fd = acceptNonBlock(listener); fd >= 0; fd = acceptNonBlock(listener)) {
			setNonBlocking(fd);
			const c: ControlClient = { fd, pending: [], input: "", output: "", session: new ControlSession((line: string): void => {}) };
			c.session.send = (line: string): void => { c.output += line + "\n"; };
			clients.push(c);
		}
		for (let i = clients.length - 1; i >= 0; i -= 1) {
			const c = clients[i];
			let keep = true;
			for (let chunk = recvNonBlock(c.fd, 8192 as int32); keep && chunk.length > 0; chunk = recvNonBlock(c.fd, 8192 as int32)) {
				keep = feedBytes(c, chunk);
			}
			if (!keep) {
				flush(c);
				drop(i as int32);
			}
		}
		for (let i = clients.length - 1; i >= 0; i -= 1) {
			if (!flush(clients[i])) { drop(i as int32); }
		}
	}
}
