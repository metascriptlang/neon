export interface SettingsServices {
	settingsGet: (key: string) => string | null;
	settingsSet: (values: string) => void;
	watchSettings: () => void;
}

let installed: SettingsServices | null = null;
let replaced = false;
let listener: () => void = (): void => {};

export function installSettingsServices(services: SettingsServices | null): void {
	installed = services;
	replaced = true;
}

export function installedSettingsServices(platform: SettingsServices | null): SettingsServices | null {
	return replaced ? installed : platform;
}

export function listenSettings(next: () => void): void {
	listener = next;
}

export function settingsEvent(): void {
	listener();
}
