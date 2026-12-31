import { runNativeWindow, nativeWindowOptions } from "../../src/platform/macos/ion";
import { NeonNode } from "../../src/render/node";
import { View, Text } from "../../src/components/primitives";
import { exit } from "std/process";

const ENDED_WITHOUT_STOPPING: int32 = 3;

function stored(): string {
	throw new Error("no storage on this host");
}

function App(): NeonNode {
	setTimeout((): void => { exit(ENDED_WITHOUT_STOPPING); }, 3000);
	const greeting = stored();
	return <View><Text>{greeting}</Text></View>;
}

exit(runNativeWindow(nativeWindowOptions("throws", 320, 200), App, null));
