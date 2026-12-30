// What the SwiftUI host reaches of the system: a count kept between launches, the network as it changes, the device, a tap
// felt at the start, and the clipboard, which a watch does not have.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { useSafeAreaInsets } from "../../src/render/environment";
import { Text, View } from "../../src/components/primitives";
import { AsyncStorage } from "../../src/api/asyncStorage";
import { useNetInfo } from "../../src/api/netInfo";
import { Clipboard } from "../../src/api/clipboard";
import { DeviceInfo } from "../../src/api/deviceInfo";
import { Haptics, NotificationFeedbackType } from "../../src/api/haptics";
import { getTimeZone } from "../../src/api/localization";
import { Vibration } from "../../src/api/vibration";
import { runApp } from "../../src/platform/native/host";
import "../../src/platform/swiftui/library";

function App(): NeonNode {
	const insets = useSafeAreaInsets();
	const net = useNetInfo();
	const [launches, setLaunches] = createSignal<number>(0);
	const [copied, setCopied] = createSignal("no clipboard");
	const count = async (): Promise<void> => {
		const kept = await AsyncStorage.getItem("launches");
		const now = kept === null ? 1 : parseInt(kept as string) + 1;
		await AsyncStorage.setItem("launches", String(now));
		console.error(`launch ${String(now)}`);
		setLaunches(now);
		await Haptics.notificationAsync(NotificationFeedbackType.Success);
		Vibration.vibrate();
		if (DeviceInfo.getSystemName() !== "watchOS") {
			Clipboard.setString(`launch ${String(now)}`);
			setCopied(await Clipboard.getString());
		}
		console.error(`charge ${String(await DeviceInfo.getBatteryLevel())}`);
	};
	count();
	return element(
		<View style={{ flex: 1, backgroundColor: "#000000", paddingTop: insets().top, paddingLeft: 10 }}>
			<Text style={{ fontSize: 16, color: "#ffffff" }}>Launch {String(launches())}</Text>
			<Text style={{ fontSize: 16, color: "#a6e3a1" }}>Network: {net().type}</Text>
			<Text style={{ fontSize: 16, color: "#ffffff" }}>{DeviceInfo.getDeviceId()}, {DeviceInfo.getSystemName()} {DeviceInfo.getSystemVersion()}</Text>
			<Text style={{ fontSize: 16, color: "#ffffff" }}>{getTimeZone()}</Text>
			<Text style={{ fontSize: 16, color: "#f9e2af" }}>Copied: {copied()}</Text>
		</View>
	);
}

runApp(App);
