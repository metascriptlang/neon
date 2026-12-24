export interface ClipboardServices {
	getClipboard: () => Promise<string>;
	setClipboard: (text: string) => void;
}

let installed: ClipboardServices | null = null;
let replaced = false;

export function installClipboardServices(services: ClipboardServices | null): void {
	installed = services;
	replaced = true;
}

export function clipboardServices(platform: ClipboardServices | null, api: string): ClipboardServices {
	const services = replaced ? installed : platform;
	if (services === null) { throw new Error(`${api} is not available on this host`); }
	return services;
}
