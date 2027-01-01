import { element } from "../macros/ui/element";
import { NeonEvent } from "../render/event";
import { Style } from "../render/style";
import { Accessor } from "../core/signal";
import { NeonNode } from "../render/node";
import { AccessibilityProps, View } from "./primitives";

export function accessibleView(
	props: AccessibilityProps,
	style: Accessor<Style>,
	onLayout: ((e: NeonEvent) => void) | null,
	children: NeonNode | null,
): NeonNode {
	return element(<View
		style={style}
		accessible={props.accessible}
		accessibilityRole={props.accessibilityRole}
		accessibilityLabel={props.accessibilityLabel}
		accessibilityHint={props.accessibilityHint}
		accessibilityState={props.accessibilityState}
		role={props.role}
		accessibilityValue={props.accessibilityValue}
		accessibilityLiveRegion={props.accessibilityLiveRegion}
		importantForAccessibility={props.importantForAccessibility}
		accessibilityElementsHidden={props.accessibilityElementsHidden}
		accessibilityViewIsModal={props.accessibilityViewIsModal}
		accessibilityLabelledBy={props.accessibilityLabelledBy}
		nativeID={props.nativeID}
		accessibilityActions={props.accessibilityActions}
		onAccessibilityAction={props.onAccessibilityAction}
		tabIndex={props.tabIndex}
		onLayout={onLayout}
	>{children}</View>);
}
