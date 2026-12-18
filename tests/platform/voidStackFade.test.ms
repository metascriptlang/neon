import { flush } from "../../src/core/runtime";
import { NeonNode } from "../../src/render/node";
import { render } from "../../src/render/host";
import { ManualFrames, useManualFrames } from "../../src/animation/frame";
import { Void, View, Text } from "../../src/components/primitives";
import { NavigationContainer, ScreenProps, createNavigationContainerRef, createStackNavigator } from "../../src/navigation/index";
import { AreaWindow, WindowArea, windowHost, windowNode, deliverResize } from "../../src/platform/void/windowHost";
import { VoidNode } from "../../src/platform/void/host";
import { addFont } from "../../../void/src/void2d/font";

interface StackParams {
	Home: null;
	Detail: null;
}

const Stack = createStackNavigator<StackParams>();

function Page(props: ScreenProps<StackParams>): NeonNode {
	return <View style={{ width: 200, height: 100, backgroundColor: "#ff0000" }}><Text>page</Text></View>;
}

function translucent(area: WindowArea, n: VoidNode, out: string[]): void {
	const alpha = n.ref.paint().alpha;
	if (alpha < 1.0) { out.push(`<${n.tag}> alpha ${alpha}`); }
	for (const c of area.vh.tree.childrenOf(n)) { translucent(area, c, out); }
}

// Opens Detail over Home with the stack's fade on a Void window host and runs the fade's first frame.
function fadeToDetail(clock: ManualFrames): [WindowArea, () => void] {
	const font = addFont("../void/assets/font.ttf");
	if (!font.ok) { throw new Error("the test font did not load; run from the Neon checkout root beside ../void"); }
	const areas: WindowArea[] = [];
	const window: AreaWindow = {
		name: "stack fade", font: font.value,
		pixelWidth: (): int32 => 640 as int32, pixelHeight: (): int32 => 360 as int32,
		requestFrame: (): void => {}, dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		opened: (area: WindowArea): void => { areas.push(area); }, released: (area: WindowArea): void => {},
	};
	const ref = createNavigationContainerRef();
	const stop = render(<Void><NavigationContainer ref={ref}>
		<Stack.Navigator initialRouteName="Home" screenOptions={{ headerShown: false, animation: "fade" }}>
			<Stack.Screen name="Home" component={Page} />
			<Stack.Screen name="Detail" component={Page} />
		</Stack.Navigator>
	</NavigationContainer></Void>, windowHost(window), windowNode("window"));
	const area = areas[0];
	deliverResize(area, 640 as int32, 360 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	ref.navigate("Detail");
	flush();
	clock.step(1);
	return [area, stop];
}

test "a stack fade on the Void host ends fully opaque when its frames come one by one" {
	const clock = useManualFrames();
	const [area, stop] = fadeToDetail(clock);
	clock.runAll();
	const left: string[] = [];
	translucent(area, area.vh.root as VoidNode, left);
	assert left.length === 0, left.join(", ");
	stop();
}

test "a stack fade on the Void host whose next frame comes after its duration ends fully opaque on that frame" {
	const clock = useManualFrames();
	const [area, stop] = fadeToDetail(clock);
	const mid: string[] = [];
	translucent(area, area.vh.root as VoidNode, mid);
	assert mid.length > 0, "the first frame is part way";
	clock.advance(2000);
	const left: string[] = [];
	translucent(area, area.vh.root as VoidNode, left);
	assert left.length === 0, left.join(", ");
	stop();
}
