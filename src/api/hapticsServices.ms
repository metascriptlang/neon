export interface HapticsServices {
	haptic: (kind: string, style: string) => void;
}

let installed: HapticsServices | null = null;
let replaced = false;

export function installHapticsServices(services: HapticsServices | null): void {
	installed = services;
	replaced = true;
}

export function hapticsServices(platform: HapticsServices | null, api: string): HapticsServices {
	const services = replaced ? installed : platform;
	if (services === null) { throw new Error(`${api} is not available on this host`); }
	return services;
}
