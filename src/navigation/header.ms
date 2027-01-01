import { Accessor, accessor } from "../core/signal";
import {
	GestureResponderHandlers,
	PanResponder,
	PanResponderGestureState,
} from "../components/panResponder";
import { createMemo } from "../core/memo";
import { NeonNode, Host } from "../render/hostTypes";
import { RowHome, regionNode, builtRow } from "../render/node";
import { Row } from "../render/reconcile";
import { Style, TextAlign } from "../render/style";
import { Platform } from "../api/platform";
import { StackLayout } from "./layout";
import { NeonEvent } from "../render/event";
import { createComponent } from "../render/component";
import { createContext, useContext } from "../render/context";
import { useSafeAreaInsets } from "../render/environment";
import { View, Text, Pressable } from "../components/primitives";
import { Show } from "../macros/ui/flow";
import {
	DrawerAction,
	NavigatorCore,
	Navigation,
	HeaderItemProps,
	HeaderTitleProps,
	NavigatorLink,
	ScopeContext,
	ScreenOptions,
	ScreenProps,
	currentScope,
	screenScope,
} from "./core";
import { NavigatorMotion, transparentOf } from "./navigatorMotion";

type RowList = () => Row[];

const HeaderShownContext = createContext<Accessor<boolean> | null>(null);

// React Navigation elements/Screen.tsx: the status bar's height belongs to the outermost header that shows.
export function useStatusBarHeight(): Accessor<number> {
	const above = useContext(HeaderShownContext);
	const insets = useSafeAreaInsets();
	return accessor((): number => above !== null && above() ? 0 : insets().top);
}

export function Slot(props: { node: Accessor<NeonNode | null> }): NeonNode {
	const read = props.node;
	return regionNode((h: Host, home: RowHome): RowList => createMemo<Row[]>((): Row[] => {
		const node = read();
		if (node === null) { return [] as Row[]; }
		return [builtRow(h, home, node as NeonNode)];
	}));
}

function tintOf(tint: Accessor<string> | null): Accessor<string> {
	const theme = currentScope("header button").container.theme;
	return accessor((): string => {
		return tint === null ? theme().colors.primary : (tint as Accessor<string>)();
	});
}

const BACK_BUTTON: Style = {
	flexDirection: "row",
	alignItems: "center",
	paddingLeft: 8,
	paddingRight: 8,
	height: 44,
};

const MENU_BUTTON: Style = {
	paddingLeft: 12,
	paddingRight: 12,
	height: 44,
	justifyContent: "center",
};

export function backAccessibilityLabel(label: string): string {
	return label !== "" && label !== "Back" ? label + ", back" : "Go back";
}

export function HeaderBackButton(props: {
	label?: Accessor<string> | null;
	tintColor?: Accessor<string> | null;
	onPress: () => void;
}): NeonNode {
	const label = props.label;
	const tint = props.tintColor;
	const color = tintOf(tint);
	const text = accessor((): string => label === null ? "Back" : (label as Accessor<string>)());
	const press = props.onPress;
	return <Pressable style={BACK_BUTTON}
		accessibilityRole="button" accessibilityLabel={backAccessibilityLabel(text())}
		onPress={(e: NeonEvent): void => { press(); }}>
		<Text style={{ color: color(), fontSize: 17 }}>{"‹ " + text()}</Text>
	</Pressable>;
}

export function DrawerToggleButton(props: { tintColor?: Accessor<string> | null }): NeonNode {
	const tint = props.tintColor;
	const color = tintOf(tint);
	const scope = currentScope("DrawerToggleButton");
	const toggle = (e: NeonEvent): void => {
		let link: NavigatorLink | null = scope.link;
		while (link !== null) {
			const here = link as NavigatorLink;
			if (here.drawerAction(DrawerAction.Toggle)) { return; }
			link = here.parent();
		}
		throw new Error("DrawerToggleButton: no drawer navigator around this screen");
	};
	return <Pressable style={MENU_BUTTON}
		accessibilityRole="button" accessibilityLabel="Show navigation menu" onPress={toggle}>
		<Text style={{ color: color(), fontSize: 22 }}>☰</Text>
	</Pressable>;
}

export function Header(props: {
	title: Accessor<string>;
	options: Accessor<ScreenOptions>;
	back: Accessor<boolean>;
	backTitle: Accessor<string>;
	onBack: () => void;
	menu: Accessor<boolean>;
	statusBarHeight: Accessor<number>;
}): NeonNode {
	const options = props.options;
	const theme = currentScope("Header").container.theme;
	const tint = accessor((): string => {
		const color = options().headerTintColor;
		return color === null ? theme().colors.primary : color as string;
	});
	const bar = accessor((): Style => {
		const base: Style = {
			flexDirection: "row",
			alignItems: "center",
			height: 52 + props.statusBarHeight(),
			paddingTop: props.statusBarHeight(),
			paddingLeft: 4,
			paddingRight: 8,
			backgroundColor: theme().colors.card,
		};
		const extra = options().headerStyle;
		if (extra === null) { return base; }
		return { ...base, backgroundColor: (extra as Style).backgroundColor };
	});
	const item = (make: ((props: HeaderItemProps) => NeonNode) | null): NeonNode | null => {
		if (make === null) { return null; }
		return (make as (props: HeaderItemProps) => NeonNode)({
			tintColor: tint(),
			canGoBack: props.back(),
		});
	};
	const left = accessor((): NeonNode | null => item(options().headerLeft));
	const right = accessor((): NeonNode | null => item(options().headerRight));
	const customTitle = accessor((): NeonNode | null => {
		const make = options().headerTitle;
		if (make === null || typeof make === "string") { return null; }
		return (make as (props: HeaderTitleProps) => NeonNode)({
			children: props.title(),
			tintColor: tint(),
		});
	});
	const hasLeft = accessor((): boolean => options().headerLeft !== null);
	const showBack = accessor((): boolean => props.back() && shown(options().headerBackVisible, !hasLeft()));
	const showMenu = accessor((): boolean => !hasLeft() && !props.back() && props.menu());
	const align = accessor((): TextAlign => {
		const own = options().headerTitleAlign;
		if (own !== null) { return own === "center" ? "center" : "left"; }
		return Platform.OS === "ios" ? "center" : "left";
	});
	const titleBox = accessor((): Style => ({
		flex: 1,
		flexDirection: "row",
		justifyContent: align() === "center" ? "center" : "flex-start",
		paddingLeft: 8,
		paddingRight: 8,
	}));
	const titleColor = accessor((): string => {
		const color = options().headerTintColor;
		return color === null ? theme().colors.text : color as string;
	});
	const titleText = accessor((): Style => ({
		color: titleColor(),
		fontSize: 17,
		fontWeight: "bold",
		textAlign: align(),
	}));
	const onBack = props.onBack;
	return <View style={{ flexDirection: "column" }}><View style={bar}>
		<Show when={showBack()}>
			<HeaderBackButton label={props.backTitle} tintColor={tint} onPress={onBack} />
		</Show>
		<Show when={showMenu()}>
			<DrawerToggleButton tintColor={tint} />
		</Show>
		<Slot node={left} />
		<View style={titleBox}>
			<Show when={customTitle() === null}>
				<Text style={titleText}
					accessibilityRole="header">{props.title()}</Text>
			</Show>
			<Slot node={customTitle} />
		</View>
		<Slot node={right} />
	</View><View style={{ height: 1, backgroundColor: theme().colors.border }} /></View>;
}

export function titleOf<PL>(entry: Navigation<PL>): string {
	const options = entry.options();
	const headerTitle = options.headerTitle;
	if (headerTitle !== null && typeof headerTitle === "string") { return headerTitle as string; }
	const title = options.title;
	return title === null ? entry.route.name : title as string;
}

export function shown(value: boolean | null, fallback: boolean): boolean {
	return value === null ? fallback : value as boolean;
}

export const EDGE_WIDTH = 24;

function backGesture<PL>(
	core: NavigatorCore<PL>,
	motion: NavigatorMotion<PL>,
	entry: Navigation<PL>,
): GestureResponderHandlers {
	const own = motion.of(entry);
	const settle = (): void => {
		if (contained<PL>(core.snapshot(), entry)) { motion.settleIn(entry); }
	};
	const pan = PanResponder.create({
		onMoveShouldSetPanResponder: (e: NeonEvent, g: PanResponderGestureState): boolean => {
			return g.dx > 10 && Math.abs(g.dx) > Math.abs(g.dy) * 2;
		},
		onPanResponderGrant: (e: NeonEvent, g: PanResponderGestureState): void => {
			own.animated.cancel();
			own.moving.set(true);
		},
		onPanResponderMove: (e: NeonEvent, g: PanResponderGestureState): void => {
			const width = core.layout.extentX();
			const moved = width > 0 ? Math.max(0, Math.min(1, g.dx / width)) : 0;
			own.animated.set(1 - moved);
		},
		onPanResponderRelease: (e: NeonEvent, g: PanResponderGestureState): void => {
			const width = core.layout.extentX();
			const moved = width > 0 ? g.dx / width : 0;
			if (moved > 0.35 || g.vx > 0.5) {
				core.goBackFrom(entry.route.key);
			}
			settle();
		},
		onPanResponderTerminate: (e: NeonEvent, g: PanResponderGestureState): void => { settle(); },
	});
	return pan.panHandlers;
}

function contained<PL>(list: Navigation<PL>[], entry: Navigation<PL>): boolean {
	for (const candidate of list) {
		if (candidate === entry) { return true; }
	}
	return false;
}

export function screenView<PL>(
	core: NavigatorCore<PL>,
	motion: NavigatorMotion<PL>,
	entry: Navigation<PL>,
	menu: boolean,
	at: Accessor<number>,
): NeonNode {
	const scope = screenScope<PL>(core, entry);
	const key = entry.route.key;
	const stacked = motion.stacked;
	const options = accessor((): ScreenOptions => entry.options());
	const position = accessor((): int32 => at() as int32);
	const closing = createMemo<boolean>((prev: boolean | null): boolean => motion.isClosing(entry));
	const transparent = accessor((): boolean => stacked && transparentOf<PL>(entry));
	const visible = createMemo<boolean>((prev: boolean | null): boolean => {
		if (!stacked) { return core.currentKey() === key; }
		return closing() || position() >= motion.lowestVisible();
	});
	const frame = accessor((): Style => {
		const base: Style = {
			position: "absolute",
			top: 0,
			left: 0,
			right: 0,
			bottom: 0,
			flexDirection: "column",
			display: visible() ? "flex" : "none",
			backgroundColor: transparent() ? null : core.container.theme().colors.background,
		};
		const p = motion.of(entry).progress();
		if (p >= 1) { return base; }
		const kind = motion.animationOf(entry);
		if (kind === "fade") { return { ...base, opacity: p }; }
		if (kind === "slide_from_bottom") {
			return { ...base, transform: `translateY(${(1 - p) * core.layout.extentY()}px)` };
		}
		if (kind === "slide_from_right") {
			return { ...base, transform: `translateX(${(1 - p) * core.layout.extentX()}px)` };
		}
		return base;
	});
	const headerShown = accessor((): boolean => {
		const presentation = options().presentation;
		const overlay = presentation !== null && presentation === "transparentModal";
		return shown(options().headerShown, !overlay);
	});
	const above = useContext(HeaderShownContext);
	const headerAbove = accessor((): boolean => headerShown() || (above !== null && above()));
	const statusBarHeight = useStatusBarHeight();
	const back = accessor((): boolean => stacked && position() > 0);
	const backTitle = createMemo<string>((prev: string | null): string => {
		const below = position() - 1;
		if (!stacked || below < 0) { return "Back"; }
		const own = options().headerBackTitle;
		if (own !== null) { return own as string; }
		return titleOf<PL>(motion.rendered()[below]);
	});
	const showMenu = accessor((): boolean => menu);
	const title = accessor((): string => titleOf<PL>(entry));
	const swipeBack = accessor((): boolean => {
		if (!stacked || position() <= 0 || closing()) { return false; }
		if (motion.animationOf(entry) !== "slide_from_right") { return false; }
		return shown(options().gestureEnabled, Platform.OS === "ios");
	});
	const edge = accessor((): Style => ({
		position: "absolute",
		left: 0,
		top: headerShown() ? 53 + statusBarHeight() : 0,
		bottom: 0,
		width: EDGE_WIDTH,
	}));
	const content = accessor((): Style => {
		const own = options().contentStyle;
		const base: Style = { flex: 1, flexDirection: "column" };
		return own === null ? base : { ...base, ...(own as Style) };
	});
	const handlers = backGesture<PL>(core, motion, entry);
	const props: ScreenProps<PL> = { navigation: entry, route: entry.route };
	const body = createComponent(entry.config.component, props);
	const below = HeaderShownContext.provider({
		value: accessor((): Accessor<boolean> | null => headerAbove),
		children: <View style={content}>{body}</View>,
	});
	const goBack = (): void => { entry.goBack(); };
	return <ScopeContext value={scope as unknown}>
		<View style={frame}>
			<Show when={headerShown()}>
				<Header title={title} options={options} back={back} backTitle={backTitle}
					onBack={goBack} menu={showMenu} statusBarHeight={statusBarHeight} />
			</Show>
			{below}
			<Show when={swipeBack()}>
				<View {...handlers} style={edge} />
			</Show>
		</View>
	</ScopeContext>;
}
