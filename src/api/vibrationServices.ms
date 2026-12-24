export interface VibrationServices {
	vibrate: (pattern: int32[], repeat: boolean) => void;
	cancelVibration: () => void;
}

let installed: VibrationServices | null = null;
let replaced = false;

export function installVibrationServices(services: VibrationServices | null): void {
	installed = services;
	replaced = true;
}

export function vibrationServices(platform: VibrationServices | null, api: string): VibrationServices {
	const services = replaced ? installed : platform;
	if (services === null) { throw new Error(`${api} is not available on this host`); }
	return services;
}
