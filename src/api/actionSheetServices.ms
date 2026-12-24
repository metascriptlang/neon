export interface ActionSheetRequest {
	title: string;
	message: string;
	options: string[];
	cancelButtonIndex: int32;
	destructiveButtonIndices: int32[];
	disabledButtonIndices: int32[];
	tintColor: string;
	cancelButtonTintColor: string;
	disabledButtonTintColor: string;
	userInterfaceStyle: string;
	done: (index: int32) => void;
}

export interface ActionSheetServices {
	showActionSheet: (request: ActionSheetRequest) => void;
	dismissActionSheet: () => void;
}

let installed: ActionSheetServices | null = null;
let replaced = false;

export function installActionSheetServices(services: ActionSheetServices | null): void {
	installed = services;
	replaced = true;
}

export function actionSheetServices(platform: ActionSheetServices | null, api: string): ActionSheetServices {
	const services = replaced ? installed : platform;
	if (services === null) { throw new Error(`${api} is not available on this host`); }
	return services;
}
