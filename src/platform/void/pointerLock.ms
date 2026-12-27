import { HostNode } from "../../render/hostTypes";
import { PointerLockHost, PointerLockOptions } from "../../render/pointerLock";

// What a window can do with the pointer. `request` answers at once where the window does; where it answers later, `held`
// or `refused` turns true later.
export interface WindowPointerLock {
	request: (options: PointerLockOptions) => Result<void, string>;
	release: () => void;
	held: () => boolean;
	refused: () => boolean;
}

interface LockRequest {
	node: HostNode;
	raw: boolean;
	resolve: () => void;
	reject: (reason: Error | string) => void;
}

// Which node of an area holds the window's pointer. The window ends the lock by itself with its focus, so its host calls `follow` then.
export class AreaPointerLock {
	node: HostNode | null = null;
	private raw: boolean = false;
	private asked: LockRequest | null = null;
	private window: WindowPointerLock;
	private changed: (lost: HostNode | null, gained: HostNode | null) => void;

	constructor(window: WindowPointerLock, changed: (lost: HostNode | null, gained: HostNode | null) => void) {
		this.window = window;
		this.changed = changed;
	}

	host(): PointerLockHost {
		return {
			request: (node: HostNode, options: PointerLockOptions): Promise<void> => this.request(node, options),
			exit: (node: HostNode): void => { this.exit(node); },
			holds: (node: HostNode): boolean => this.node === node,
		};
	}

	follow(): void {
		const asked = this.asked;
		const held = this.window.held();
		if (asked !== null && held) {
			this.asked = null;
			this.raw = asked.raw;
			this.give(asked.node);
			asked.resolve();
		} else if (asked !== null && this.window.refused()) {
			this.refuse("the browser kept the pointer: ask inside a press or a key, and not right after Escape ended a lock");
		} else if (this.node !== null && !held) {
			this.give(null);
		}
	}

	exit(node: HostNode): void {
		if (this.asked !== null && (this.asked as LockRequest).node === node) {
			this.window.release();
			this.refuse("exitPointerLock was called before the window gave the pointer");
		}
		if (this.node !== node) { return; }
		this.window.release();
		this.give(null);
	}

	leave(gone: (node: HostNode) => boolean): void {
		if (this.asked !== null && gone((this.asked as LockRequest).node)) { this.exit((this.asked as LockRequest).node); }
		if (this.node !== null && gone(this.node as HostNode)) { this.exit(this.node as HostNode); }
	}

	private request(node: HostNode, options: PointerLockOptions): Promise<void> {
		const raw = options.unadjustedMovement ?? false;
		return new Promise<void>((resolve, reject): void => {
			this.refuse("another element asked for the pointer");
			if (this.node !== null && this.raw !== raw) { this.window.release(); }
			else if (this.node !== null) {
				this.give(node);
				resolve();
				return;
			}
			const answer = this.window.request(options);
			if (!answer.ok) {
				reject(new Error(answer.error));
				this.follow();
				return;
			}
			this.asked = { node, raw, resolve, reject };
			this.follow();
		});
	}

	private refuse(reason: string): void {
		const asked = this.asked;
		this.asked = null;
		if (asked !== null) { asked.reject(new Error(`requestPointerLock: ${reason}`)); }
	}

	private give(node: HostNode | null): void {
		const was = this.node;
		if (was !== null && node !== null && was === node) { return; }
		this.node = node;
		this.changed(was, node);
	}
}
