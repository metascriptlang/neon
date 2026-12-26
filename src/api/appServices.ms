import { AppServices, installedAppServices } from "./services";

when (js && !server) {
	import { browserAppServices } from "../platform/browser/appServices";
	import { hasPage } from "../platform/browser/environment";
}

function hostServices(): AppServices | null {
	const installed = installedAppServices();
	when (js && !server) {
		if (installed === null && hasPage()) { return browserAppServices; }
	}
	return installed;
}

export function appServices(api: string): AppServices {
	const services = hostServices();
	if (services === null) {
		throw new Error(
			api + ": no host has installed app services; start the app through runApp or domHost",
		);
	}
	return services;
}

export function hasAppServices(): boolean {
	return hostServices() !== null;
}
