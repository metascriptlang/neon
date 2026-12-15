// Flutter's ScrollBehavior.getScrollPhysics (widgets/scroll_configuration.dart:226-257 @f101991), by the platform the
// program is built for: a Void scroller has no theme above it to pick another.
import { ScrollPhysics, BouncingScrollPhysics, ClampingScrollPhysics, RangeMaintainingScrollPhysics } from "./physics";
import { ScrollDecelerationRate } from "pulse/src/scrollSimulation";

export function defaultScrollPhysics(): ScrollPhysics {
	when (ios) {
		return new BouncingScrollPhysics(ScrollDecelerationRate.Normal, new RangeMaintainingScrollPhysics());
	} else when (macos) {
		return new BouncingScrollPhysics(ScrollDecelerationRate.Fast, new RangeMaintainingScrollPhysics());
	} else {
		return new ClampingScrollPhysics(new RangeMaintainingScrollPhysics());
	}
}
