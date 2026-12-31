import { Haptics, ImpactFeedbackStyle, NotificationFeedbackType } from "../../src/api/haptics";
import { installHapticsServices } from "../../src/api/hapticsServices";
import { ionHapticsServices } from "../../src/platform/ion/haptics";

test "Haptics on an Ion desktop host give no feedback and no error, as the browser host does where navigator.vibrate is absent" {
	installHapticsServices(ionHapticsServices);
	Haptics.impact(ImpactFeedbackStyle.Heavy);
	Haptics.notification(NotificationFeedbackType.Error);
	Haptics.selection();
}
