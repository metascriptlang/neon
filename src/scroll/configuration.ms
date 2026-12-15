// Flutter's ScrollBehavior.getScrollPhysics (widgets/scroll_configuration.dart:226-257 @f101991) by the target
// platform: a Void scroller has no theme above it to pick another.
import { ScrollPhysics, BouncingScrollPhysics, ClampingScrollPhysics, RangeMaintainingScrollPhysics } from "./physics";
import { TargetPlatform, targetPlatform } from "./platform";
import { ScrollDecelerationRate } from "pulse/src/scrollSimulation";

export function defaultScrollPhysics(): ScrollPhysics {
	const platform = targetPlatform();
	if (platform === TargetPlatform.IOS) { return new BouncingScrollPhysics(ScrollDecelerationRate.Normal, new RangeMaintainingScrollPhysics()); }
	if (platform === TargetPlatform.MacOS) { return new BouncingScrollPhysics(ScrollDecelerationRate.Fast, new RangeMaintainingScrollPhysics()); }
	return new ClampingScrollPhysics(new RangeMaintainingScrollPhysics());
}
