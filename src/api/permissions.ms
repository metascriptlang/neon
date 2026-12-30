import { PermissionReply, permissionServices } from "./permissionServices";
import { Alert, AlertButton } from "./alert";

when (js && !server) {
	import { browserPermissionServices as platform } from "../platform/browser/permissions";
} else when (!raiser && ((ios && !neonSwiftUI) || android)) {
	import { nativePermissionServices as platform } from "../platform/native/permissions";
} else when (!raiser && !js && (macos || windows || linux)) {
	import { ionPermissionServices as platform } from "../platform/ion/permissions";
} else {
	import type { PermissionServices } from "./permissionServices";
	const platform: PermissionServices | null = null;
}

export type PermissionStatus = "granted" | "denied" | "undetermined";
export type PermissionName = "camera" | "microphone" | "location" | "notifications";

export interface PermissionResponse {
	status: PermissionStatus;
	granted: boolean;
	canAskAgain: boolean;
	expires: string;
}

function response(reply: PermissionReply): PermissionResponse {
	return {
		status: reply.status as PermissionStatus,
		granted: reply.status === "granted",
		canAskAgain: reply.canAskAgain,
		expires: "never",
	};
}

export class Permissions {
	static async check(permission: PermissionName): Promise<PermissionResponse> {
		const name: string = permission;
		return response(await permissionServices(platform, "Permissions.check").permissionStatus(name));
	}

	static async request(permission: PermissionName): Promise<PermissionResponse> {
		const name: string = permission;
		return response(await permissionServices(platform, "Permissions.request").requestPermission(name));
	}
}

export type PermissionsAndroidResult = "granted" | "denied" | "never_ask_again";

export interface Rationale {
	title: string;
	message: string;
	buttonPositive?: string | null;
	buttonNegative?: string | null;
	buttonNeutral?: string | null;
}

export interface AndroidPermissionNames {
	READ_CALENDAR: string;
	WRITE_CALENDAR: string;
	CAMERA: string;
	READ_CONTACTS: string;
	WRITE_CONTACTS: string;
	GET_ACCOUNTS: string;
	ACCESS_FINE_LOCATION: string;
	ACCESS_COARSE_LOCATION: string;
	ACCESS_BACKGROUND_LOCATION: string;
	RECORD_AUDIO: string;
	READ_PHONE_STATE: string;
	CALL_PHONE: string;
	READ_CALL_LOG: string;
	WRITE_CALL_LOG: string;
	ADD_VOICEMAIL: string;
	USE_SIP: string;
	PROCESS_OUTGOING_CALLS: string;
	BODY_SENSORS: string;
	BODY_SENSORS_BACKGROUND: string;
	SEND_SMS: string;
	RECEIVE_SMS: string;
	READ_SMS: string;
	RECEIVE_WAP_PUSH: string;
	RECEIVE_MMS: string;
	READ_EXTERNAL_STORAGE: string;
	WRITE_EXTERNAL_STORAGE: string;
	BLUETOOTH_CONNECT: string;
	BLUETOOTH_SCAN: string;
	BLUETOOTH_ADVERTISE: string;
	ACCESS_MEDIA_LOCATION: string;
	ACCEPT_HANDOVER: string;
	ACTIVITY_RECOGNITION: string;
	ANSWER_PHONE_CALLS: string;
	READ_PHONE_NUMBERS: string;
	UWB_RANGING: string;
	POST_NOTIFICATIONS: string;
	NEARBY_WIFI_DEVICES: string;
	READ_MEDIA_IMAGES: string;
	READ_MEDIA_VIDEO: string;
	READ_MEDIA_AUDIO: string;
	READ_MEDIA_VISUAL_USER_SELECTED: string;
}

export interface AndroidPermissionResults {
	GRANTED: PermissionsAndroidResult;
	DENIED: PermissionsAndroidResult;
	NEVER_ASK_AGAIN: PermissionsAndroidResult;
}

async function showRationale(rationale: Rationale): Promise<void> {
	await new Promise<void>((resolve) => {
		const buttons: AlertButton[] = [];
		const neutral = rationale.buttonNeutral ?? "";
		const negative = rationale.buttonNegative ?? "";
		if (neutral !== "") { buttons.push({ text: neutral, onPress: (): void => { resolve(); } }); }
		if (negative !== "") { buttons.push({ text: negative, onPress: (): void => { resolve(); } }); }
		buttons.push({ text: rationale.buttonPositive ?? "OK", onPress: (): void => { resolve(); } });
		Alert.alert(rationale.title, rationale.message, buttons, { onDismiss: (): void => { resolve(); } });
	});
}

export class PermissionsAndroid {
	static PERMISSIONS: AndroidPermissionNames = {
		READ_CALENDAR: "android.permission.READ_CALENDAR",
		WRITE_CALENDAR: "android.permission.WRITE_CALENDAR",
		CAMERA: "android.permission.CAMERA",
		READ_CONTACTS: "android.permission.READ_CONTACTS",
		WRITE_CONTACTS: "android.permission.WRITE_CONTACTS",
		GET_ACCOUNTS: "android.permission.GET_ACCOUNTS",
		ACCESS_FINE_LOCATION: "android.permission.ACCESS_FINE_LOCATION",
		ACCESS_COARSE_LOCATION: "android.permission.ACCESS_COARSE_LOCATION",
		ACCESS_BACKGROUND_LOCATION: "android.permission.ACCESS_BACKGROUND_LOCATION",
		RECORD_AUDIO: "android.permission.RECORD_AUDIO",
		READ_PHONE_STATE: "android.permission.READ_PHONE_STATE",
		CALL_PHONE: "android.permission.CALL_PHONE",
		READ_CALL_LOG: "android.permission.READ_CALL_LOG",
		WRITE_CALL_LOG: "android.permission.WRITE_CALL_LOG",
		ADD_VOICEMAIL: "com.android.voicemail.permission.ADD_VOICEMAIL",
		USE_SIP: "android.permission.USE_SIP",
		PROCESS_OUTGOING_CALLS: "android.permission.PROCESS_OUTGOING_CALLS",
		BODY_SENSORS: "android.permission.BODY_SENSORS",
		BODY_SENSORS_BACKGROUND: "android.permission.BODY_SENSORS_BACKGROUND",
		SEND_SMS: "android.permission.SEND_SMS",
		RECEIVE_SMS: "android.permission.RECEIVE_SMS",
		READ_SMS: "android.permission.READ_SMS",
		RECEIVE_WAP_PUSH: "android.permission.RECEIVE_WAP_PUSH",
		RECEIVE_MMS: "android.permission.RECEIVE_MMS",
		READ_EXTERNAL_STORAGE: "android.permission.READ_EXTERNAL_STORAGE",
		WRITE_EXTERNAL_STORAGE: "android.permission.WRITE_EXTERNAL_STORAGE",
		BLUETOOTH_CONNECT: "android.permission.BLUETOOTH_CONNECT",
		BLUETOOTH_SCAN: "android.permission.BLUETOOTH_SCAN",
		BLUETOOTH_ADVERTISE: "android.permission.BLUETOOTH_ADVERTISE",
		ACCESS_MEDIA_LOCATION: "android.permission.ACCESS_MEDIA_LOCATION",
		ACCEPT_HANDOVER: "android.permission.ACCEPT_HANDOVER",
		ACTIVITY_RECOGNITION: "android.permission.ACTIVITY_RECOGNITION",
		ANSWER_PHONE_CALLS: "android.permission.ANSWER_PHONE_CALLS",
		READ_PHONE_NUMBERS: "android.permission.READ_PHONE_NUMBERS",
		UWB_RANGING: "android.permission.UWB_RANGING",
		POST_NOTIFICATIONS: "android.permission.POST_NOTIFICATIONS",
		NEARBY_WIFI_DEVICES: "android.permission.NEARBY_WIFI_DEVICES",
		READ_MEDIA_IMAGES: "android.permission.READ_MEDIA_IMAGES",
		READ_MEDIA_VIDEO: "android.permission.READ_MEDIA_VIDEO",
		READ_MEDIA_AUDIO: "android.permission.READ_MEDIA_AUDIO",
		READ_MEDIA_VISUAL_USER_SELECTED: "android.permission.READ_MEDIA_VISUAL_USER_SELECTED",
	};

	static RESULTS: AndroidPermissionResults = {
		GRANTED: "granted",
		DENIED: "denied",
		NEVER_ASK_AGAIN: "never_ask_again",
	};

	static async check(permission: string): Promise<boolean> {
		return await permissionServices(platform, "PermissionsAndroid.check").androidPermissionGranted(permission);
	}

	static async request(permission: string, rationale: Rationale | null = null): Promise<PermissionsAndroidResult> {
		const services = permissionServices(platform, "PermissionsAndroid.request");
		if (rationale !== null && (await services.androidShouldShowRationale(permission))) {
			await showRationale(rationale);
		}
		const results = await services.androidRequestPermissions([permission]);
		return results[0].status as PermissionsAndroidResult;
	}

	static async requestMultiple(permissions: string[]): Promise<Map<string, PermissionsAndroidResult>> {
		const results = await permissionServices(platform, "PermissionsAndroid.requestMultiple").androidRequestPermissions(permissions);
		const byPermission = new Map<string, PermissionsAndroidResult>();
		for (let i = 0; i < permissions.length; i += 1) {
			byPermission.set(permissions[i], results[i].status as PermissionsAndroidResult);
		}
		return byPermission;
	}
}
