import { hapticsServices } from "./hapticsServices";

when (js && !server) {
	import { browserHapticsServices as platform } from "../platform/browser/haptics";
} else when (!raiser && (ios || android)) {
	import { nativeHapticsServices as platform } from "../platform/native/haptics";
} else when (!raiser && !js && (macos || windows || linux)) {
	import { ionHapticsServices as platform } from "../platform/ion/haptics";
} else {
	import type { HapticsServices } from "./hapticsServices";
	const platform: HapticsServices | null = null;
}

// Integer enums: MetaScript enums take integer initializers only, where expo's hold strings.
export enum ImpactFeedbackStyle {
	Light,
	Medium,
	Heavy,
	Soft,
	Rigid,
}

export enum NotificationFeedbackType {
	Success,
	Warning,
	Error,
}

function impactName(style: ImpactFeedbackStyle): string {
	return match (style) {
		ImpactFeedbackStyle.Light => "light",
		ImpactFeedbackStyle.Medium => "medium",
		ImpactFeedbackStyle.Heavy => "heavy",
		ImpactFeedbackStyle.Soft => "soft",
		ImpactFeedbackStyle.Rigid => "rigid",
	};
}

function notificationName(type: NotificationFeedbackType): string {
	return match (type) {
		NotificationFeedbackType.Success => "success",
		NotificationFeedbackType.Warning => "warning",
		NotificationFeedbackType.Error => "error",
	};
}

export class Haptics {
	static impact(style: ImpactFeedbackStyle = ImpactFeedbackStyle.Medium): void {
		hapticsServices(platform, "Haptics.impact").haptic("impact", impactName(style));
	}

	static notification(type: NotificationFeedbackType = NotificationFeedbackType.Success): void {
		hapticsServices(platform, "Haptics.notification").haptic("notification", notificationName(type));
	}

	static selection(): void {
		hapticsServices(platform, "Haptics.selection").haptic("selection", "");
	}
}
