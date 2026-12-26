export interface PointerLockOptions {
	// Movement as the mouse counts it, without the system's pointer speed and acceleration.
	unadjustedMovement?: boolean;
}

// W3C pointer lock: the cursor hides and stays where it is, and one node hears the pointer until the lock ends.
export interface PointerLockHost {
	request: (node: unknown, options: PointerLockOptions) => Promise<void>;
	exit: (node: unknown) => void;
	holds: (node: unknown) => boolean;
}

export function refusedLock(why: string): Promise<void> {
	return new Promise<void>((resolve, reject): void => { reject(new Error(`requestPointerLock: ${why}`)); });
}

export function requestLock(lock: PointerLockHost | null, node: unknown, options: PointerLockOptions): Promise<void> {
	if (lock === null) { return refusedLock("this host has no pointer to lock"); }
	return (lock as PointerLockHost).request(node, options);
}

export function exitLock(lock: PointerLockHost | null, node: unknown): void {
	if (lock !== null) { (lock as PointerLockHost).exit(node); }
}

export function holdsLock(lock: PointerLockHost | null, node: unknown): boolean {
	return lock !== null && (lock as PointerLockHost).holds(node);
}
