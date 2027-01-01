import { NeonNode } from "../../src/render/node";
import { NeonEvent, neonEvent } from "../../src/render/event";
import { HostNode, MockNode, mockNode, mockHost, render, fireEventWith } from "../../src/render/host";
import { Avatar } from "../../src/components/avatar";
import { Badge } from "../../src/components/badge";
import { BottomSheet } from "../../src/components/bottomSheet";
import { Card } from "../../src/components/card";
import { Checkbox } from "../../src/components/checkbox";
import { Chip } from "../../src/components/chip";
import { Dialog, DialogAction } from "../../src/components/dialog";
import { Divider } from "../../src/components/divider";
import { ImageBackground } from "../../src/components/imageBackground";
import { KeyboardAvoidingView } from "../../src/components/keyboardAvoidingView";
import { AccessibilityAction, Text, Void } from "../../src/components/primitives";
import { ProgressBar } from "../../src/components/progressBar";
import { RadioButton, RadioGroup } from "../../src/components/radio";
import { SafeAreaView } from "../../src/components/safeAreaView";
import { SegmentedControl } from "../../src/components/segmentedControl";
import { Snackbar } from "../../src/components/snackbar";
import { TouchableOpacity } from "../../src/components/touchable";
import { DateTimePicker } from "../../neon-ui/src/dateTimePicker";
import { Picker } from "../../neon-ui/src/picker";
import { Slider } from "../../neon-ui/src/slider";

type Heard = (e: NeonEvent) => void;

interface Control {
	name: string;
	make: (on: Heard) => NeonNode;
}

const ACTIONS: AccessibilityAction[] = [{ name: "activate" }];

const CONTROLS: Control[] = [
	{ name: "Avatar", make: (on: Heard): NeonNode => <Avatar label="A" accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Badge", make: (on: Heard): NeonNode => <Badge value="1" accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "BottomSheet", make: (on: Heard): NeonNode => <BottomSheet visible={true} accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Card", make: (on: Heard): NeonNode => <Card accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Card pressed", make: (on: Heard): NeonNode => <Card onPress={(e: NeonEvent): void => {}} accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Checkbox", make: (on: Heard): NeonNode => <Checkbox accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Chip", make: (on: Heard): NeonNode => <Chip label="c" accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Dialog", make: (on: Heard): NeonNode => <Dialog visible={true} title="t" accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "DialogAction", make: (on: Heard): NeonNode => <DialogAction label="ok" accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Divider", make: (on: Heard): NeonNode => <Divider accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "ImageBackground", make: (on: Heard): NeonNode => <ImageBackground accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "KeyboardAvoidingView", make: (on: Heard): NeonNode => <KeyboardAvoidingView accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "ProgressBar", make: (on: Heard): NeonNode => <ProgressBar accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "RadioButton", make: (on: Heard): NeonNode => <RadioButton accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "RadioGroup", make: (on: Heard): NeonNode => <RadioGroup options={[]} accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "SafeAreaView", make: (on: Heard): NeonNode => <SafeAreaView accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "SegmentedControl", make: (on: Heard): NeonNode => <SegmentedControl values={["a"]} accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Snackbar", make: (on: Heard): NeonNode => <Snackbar visible={true} message="m" accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "TouchableOpacity", make: (on: Heard): NeonNode => <TouchableOpacity accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Void", make: (on: Heard): NeonNode => <Void fallback={<Text>f</Text>} accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "DateTimePicker", make: (on: Heard): NeonNode => <DateTimePicker value="2027-01-01" accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Picker", make: (on: Heard): NeonNode => <Picker items={[]} accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
	{ name: "Slider", make: (on: Heard): NeonNode => <Slider accessibilityActions={ACTIONS} accessibilityLiveRegion="polite" onAccessibilityAction={on} /> },
];

function attrOf(n: MockNode, name: string): string {
	for (const a of n.attrs) {
		if (a.name === name) { return a.value ?? ""; }
	}
	return "";
}

function announcing(n: MockNode): MockNode | null {
	if (attrOf(n, "accessibilityActions") !== "") { return n; }
	for (const child of n.children) {
		const found = announcing(child);
		if (found !== null) { return found; }
	}
	return null;
}

function heardBy(control: Control): string {
	let seen = "";
	const root: MockNode = mockNode("root");
	const host = mockHost();
	host.features.overlayRoot = (node: HostNode): HostNode => root as unknown as HostNode;
	const dispose = render(control.make((e: NeonEvent): void => { seen += e.value; }), host, root as unknown as HostNode);
	const node = announcing(root);
	if (node === null) { dispose(); return "announces none"; }
	const e = neonEvent("accessibilityaction");
	e.value = "activate";
	fireEventWith(node, "onAccessibilityAction", e);
	const region = attrOf(node, "accessibilityLiveRegion");
	dispose();
	return region + ">" + seen;
}

test "every control that takes the accessibility props announces its actions and hears one" {
	let deaf = "";
	for (const control of CONTROLS) {
		const heard = heardBy(control);
		if (heard !== "polite>activate") { deaf += control.name + ": " + heard + "; "; }
	}
	assert deaf === "", deaf;
}
