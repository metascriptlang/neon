import { flush } from "../../src/core/runtime";
import { NeonNode } from "../../src/render/node";
import { Style } from "../../src/render/style";
import { HostNode, MockNode, mockNode, mockHost, render } from "../../src/render/host";
import { publishSafeArea } from "../../src/render/environment";
import { Text } from "../../src/components/primitives";
import {
	Navigation,
	NavigationContainer,
	ScreenProps,
	createBottomTabNavigator,
	createDrawerNavigator,
	createStackNavigator,
} from "../../src/navigation/index";
import { clock } from "./navHarness";

interface Names { One: null; Inner: null }

const Outer = createStackNavigator<Names>();
const Inside = createStackNavigator<Names>();
const Tab = createBottomTabNavigator<Names>();
const Drawer = createDrawerNavigator<Names>();

let current: Navigation<Names> | null = null;

function Remembered(props: ScreenProps<Names>): NeonNode {
	current = props.navigation;
	return <Text>remembered</Text>;
}

function Plain(props: ScreenProps<Names>): NeonNode { return <Text>plain</Text>; }

function Nested(props: ScreenProps<Names>): NeonNode {
	return <Inside.Navigator><Inside.Screen name="Inner" component={Plain} /></Inside.Navigator>;
}

function hasRole(node: MockNode, role: string): boolean {
	for (const a of node.attrs) {
		if (a.name === "accessibilityRole" && a.value === role) { return true; }
	}
	return false;
}

function bars(node: MockNode, above: MockNode[], role: string, up: int32, out: string[]): void {
	if (hasRole(node, role)) {
		const bar = up === 0 ? node : above[above.length - up];
		const s = bar.style as Style;
		out.push((s.height ?? "auto").toString() + "/" + (s.paddingTop ?? 0).toString() + "/" + (s.paddingBottom ?? 0).toString());
	}
	const path = above.slice(0);
	path.push(node);
	for (const child of node.children) { bars(child, path, role, up, out); }
}

function measured(root: MockNode, role: string, up: int32): string {
	const out: string[] = [];
	bars(root, [], role, up, out);
	return out.join(" ");
}

function shown(app: NeonNode): MockNode {
	const root: MockNode = mockNode("root");
	render(app, mockHost(), root as unknown as HostNode);
	return root;
}

test "the outermost header that shows stands below the status bar, and one inside it does not add it again" {
	publishSafeArea(47, 0, 34, 0);
	const both = shown(<NavigationContainer><Outer.Navigator><Outer.Screen name="One" component={Nested} /></Outer.Navigator></NavigationContainer>);
	assert measured(both, "header", 2) === "99/47/0 52/0/0", measured(both, "header", 2);
	const inner = shown(<NavigationContainer><Outer.Navigator><Outer.Screen name="One" component={Nested} options={{ headerShown: false }} /></Outer.Navigator></NavigationContainer>);
	assert measured(inner, "header", 2) === "99/47/0", measured(inner, "header", 2);
	publishSafeArea(0, 0, 0, 0);
	assert measured(inner, "header", 2) === "52/0/0", measured(inner, "header", 2);
}

test "a tab bar keeps its tabs clear of the edge it stands at" {
	publishSafeArea(47, 0, 34, 0);
	const low = shown(<NavigationContainer><Tab.Navigator><Tab.Screen name="One" component={Plain} /></Tab.Navigator></NavigationContainer>);
	assert measured(low, "tablist", 0) === "90/0/34", measured(low, "tablist", 0);
	const high = shown(<NavigationContainer><Tab.Navigator tabBarPosition="top"><Tab.Screen name="One" component={Plain} /></Tab.Navigator></NavigationContainer>);
	assert measured(high, "tablist", 0) === "103/47/0", measured(high, "tablist", 0);
	publishSafeArea(0, 0, 0, 0);
	assert measured(low, "tablist", 0) === "56/0/0", measured(low, "tablist", 0);
}

test "a drawer's rows start below the status bar and end above the home indicator" {
	publishSafeArea(47, 0, 34, 0);
	const root = shown(<NavigationContainer><Drawer.Navigator><Drawer.Screen name="One" component={Remembered} /></Drawer.Navigator></NavigationContainer>);
	(current as Navigation<Names>).toggleDrawer();
	flush();
	clock.step(2);
	const panels: string[] = [];
	const walk = (node: MockNode): void => {
		const s = node.style as Style | null;
		if (s !== null && s.width === 280) { panels.push((s.paddingTop ?? 0).toString() + "/" + (s.paddingBottom ?? 0).toString()); }
		for (const child of node.children) { walk(child); }
	};
	walk(root);
	publishSafeArea(0, 0, 0, 0);
	assert panels.join(" ") === "59/46", panels.join(" ");
}
