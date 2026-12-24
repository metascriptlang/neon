export interface StorageServices {
	storageGet: (key: string) => string | null;
	storageSet: (key: string, value: string) => void;
	storageRemove: (key: string) => void;
	storageClear: () => void;
	storageKeys: () => string[];
}

let installed: StorageServices | null = null;
let replaced = false;

export function installStorageServices(services: StorageServices | null): void {
	installed = services;
	replaced = true;
}

export function storageServices(platform: StorageServices | null, api: string): StorageServices {
	const services = replaced ? installed : platform;
	if (services === null) { throw new Error(`${api} is not available on this host`); }
	return services;
}
