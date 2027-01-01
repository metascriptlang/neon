import { runApp } from "../../src/platform/native/host";
import { createSignal } from "../../src/core/signal";
import { flush } from "../../src/core/runtime";
import { View, Pressable } from "../../src/components/primitives";
import { Image } from "../../src/components/image";
import { NeonNode } from "../../src/render/node";
import { nmTeardown, nmLastPressableTag, nmProp } from "./nativeBridgeMock.h";

test "a native view is given its gradients placed in its frame, and again when only the gradient or the frame changes" {
	const [css, setCss] = createSignal<string | null>("linear-gradient(to right, red, blue)");
	const [width, setWidth] = createSignal<number>(100);
	runApp((): NeonNode => <View>
		<Pressable style={{ width: width(), height: 20, backgroundImage: css() }} onPress={(): void => {}} />
	</View>);
	const tag = nmLastPressableTag();
	const sent = (): string => nmProp(tag, "backgroundImage") as string;
	assert sent() === "l 1 0 0 1 0 0 0 10 100 10 2 0 255 0 0 1 1 0 0 255 1", "first " + sent();
	setCss("linear-gradient(to right, red, lime)");
	flush();
	assert sent().endsWith("1 0 255 0 1"), "another gradient " + sent();
	setWidth(60);
	flush();
	assert sent().startsWith("l 1 0 0 1 0 0 0 10 60 10 "), "another frame " + sent();
	setCss(null);
	flush();
	assert sent() === "", "cleared " + sent();
	nmTeardown();
}

test "an Image refuses a gradient by name" {
	let message = "";
	try { runApp((): NeonNode => <Image source={{ uri: "a.png" }} style={{ width: 10, height: 10, backgroundImage: "linear-gradient(red, blue)" }} />); }
	catch (e) { message = (e as Error).message; }
	assert message.indexOf("linear-gradient(red, blue)\" on a <image>") >= 0, message;
	nmTeardown();
}
