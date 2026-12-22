import { View, Text } from "../../../src/components/primitives";
import { NeonNode } from "../../../src/render/hostTypes";
import { element } from "../../../src/macros/ui/element";
import { createStyles, styleOf } from "../../../src/macros/ui/style";
import { useWindowDimensions, useColorScheme, useSafeAreaInsets, useKeyboard } from "../../../src/render/environment";
import { Dimensions, usePixelRatio, useFontScale } from "../../../src/api/dimensions";
import { NeonEvent } from "../../../src/render/event";
import { createSignal } from "../../../src/core/signal";
import { screen } from "./windowBreakpoints";

const sheet = createStyles({ side: { width: 10, height: 5, when: { [screen.wide]: { width: 20 } } } });

export function WindowView(): NeonNode {
	const [side, setSide] = createSignal<number>(0);
	const window = useWindowDimensions();
	const ratio = usePixelRatio();
	const font = useFontScale();
	const scheme = useColorScheme();
	const insets = useSafeAreaInsets();
	const keyboard = useKeyboard();
	const atMount = `${window().width}x${window().height}`;
	return element(<View>
		<Text>{`mounted ${atMount}`}</Text>
		<Text>{`now ${window().width}x${window().height}`}</Text>
		<Text>{`main ${Dimensions.get("window").width}x${Dimensions.get("window").height}`}</Text>
		<Text>{`${ratio()} ${font()} ${scheme()} ${insets().top} ${keyboard().height}`}</Text>
		<View style={sheet.side} onLayout={(e: NeonEvent): void => { setSide(e.width); }} />
		<Text>{`side ${side()}`}</Text>
	</View>);
}
