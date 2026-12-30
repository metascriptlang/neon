import { INT32_MAX, checkedInt32 } from "./hostCodec";
import { vibrationServices } from "./vibrationServices";

when (js && !server) {
	import { browserVibrationServices as platform } from "../platform/browser/vibration";
} else when (!raiser && ((ios && !neonSwiftUI) || android)) {
	import { nativeVibrationServices as platform } from "../platform/native/vibration";
} else when (!raiser && !js && (macos || windows || linux)) {
	import { ionVibrationServices as platform } from "../platform/ion/vibration";
} else {
	import type { VibrationServices } from "./vibrationServices";
	const platform: VibrationServices | null = null;
}

function milliseconds(field: string, value: number): int32 {
	return checkedInt32("Vibration.vibrate", field, Math.round(value), 0, INT32_MAX);
}

export class Vibration {
	static vibrate(pattern: number | number[] = 400, repeat: boolean = false): void {
		const steps: int32[] = [];
		if (typeof pattern === "number") {
			steps.push(0);
			steps.push(milliseconds("pattern", pattern));
		} else {
			for (let i = 0; i < pattern.length; i += 1) {
				steps.push(milliseconds(`pattern[${i}]`, pattern[i]));
			}
		}
		vibrationServices(platform, "Vibration.vibrate").vibrate(steps, repeat);
	}

	static cancel(): void {
		vibrationServices(platform, "Vibration.cancel").cancelVibration();
	}
}
