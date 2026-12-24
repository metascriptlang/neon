import { View, Text, Pressable, ScrollView, ScrollViewHandle } from "../../../src/components/primitives";
import { Image } from "../../../src/components/image";
import { Modal } from "../../../src/components/modal";
import { createSignal } from "../../../src/core/signal";
import { onCleanup } from "../../../src/core/cleanup";
import { NeonNode } from "../../../src/render/hostTypes";
import { NeonEvent } from "../../../src/render/event";
import { element } from "../../../src/macros/ui/element";
import { useAnimatedValue } from "../../../src/motion/neon";
import { imageCursor } from "../../../src/render/style";

let cleanups: int32 = 0;
let imageErrors: int32 = 0;
let stripHandle: ScrollViewHandle | null = null;
let heardScroll: number = -1;

const MISSING = "tests/platform/fixtures/missing.png";

export function imageErrorCount(): int32 {
	return imageErrors;
}

export function MissingImage(): NeonNode {
	return element(<Image source={{ uri: MISSING }} style={{ width: 10, height: 10 }} />);
}

export function LoopingLayout(): NeonNode {
	const [w, setW] = createSignal<number>(100);
	return element(<View style={{ width: w(), height: 10 }} onLayout={(e: NeonEvent): void => { setW(e.width === 100 ? 200 : 100); }} />);
}

export function GridView(): NeonNode {
	return element(<View style={{ display: "grid", gridTemplateColumns: { tracks: [{ size: { kind: "fr", value: 1.0 }, max: null }], repeat: null, repeatStart: null, repeatCount: null } }} />);
}

export function Sheet(): NeonNode {
	const [open, setOpen] = createSignal(true);
	return element(<View>
		<Text>{open() ? "open" : "closed"}</Text>
		<Modal visible={open()} onRequestClose={(): void => { setOpen(false); }}><Text>sheet</Text></Modal>
	</View>);
}

export function PointedView(): NeonNode {
	return element(<View style={{ width: 10, height: 10, cursor: imageCursor(MISSING, 2, 3, "pointer") }} />);
}

export function HeardImage(): NeonNode {
	return element(<Image source={{ uri: MISSING }} style={{ width: 10, height: 10 }}
		onError={(e: NeonEvent): void => { imageErrors += 1; }} />);
}

export function cleanupCount(): int32 {
	return cleanups;
}

export function Card(title: string): NeonNode {
	const [count, setCount] = createSignal<int32>(0);
	onCleanup((): void => { cleanups += 1; });
	return element(
		<View style={{ flexDirection: "column", padding: 4 }}>
			<Text>{title}</Text>
			<Pressable onPress={(e: NeonEvent): void => { setCount(count() + 1); }}>
				<Text>{`pressed ${count()}`}</Text>
			</Pressable>
			<View onPointerDown={(e: NeonEvent): void => { e.stopPropagation(); }}>
				<Text>stop</Text>
			</View>
		</View>
	);
}

export function Promised(): NeonNode {
	const [opacity] = useAnimatedValue(1.0);
	const [label, setLabel] = createSignal("waiting");
	return element(
		<Pressable onPress={(e: NeonEvent): void => { Promise.resolve(0).then((unused: int32): void => { setLabel("settled"); }); }}>
			<Text>{`${label()} ${opacity()}`}</Text>
		</Pressable>
	);
}

export function Ticker(): NeonNode {
	const [label, setLabel] = createSignal("waiting");
	setTimeout((): void => { setLabel("fired"); }, 20);
	return element(<Text>{label()}</Text>);
}

export function Lingering(): NeonNode {
	onCleanup((): void => {
		setTimeout((): void => { throw new Error("a lingering timer fired"); }, 20);
	});
	return element(<Text>lingering</Text>);
}

export function ScrollingStrip(): NeonNode {
	return element(<ScrollView style={{ height: 50 }} ref={(h: ScrollViewHandle): void => { stripHandle = h; }}
		onScroll={(e: NeonEvent): void => { heardScroll = e.y; }}>
		<View style={{ height: 1000 }}><Text>tall</Text></View>
	</ScrollView>);
}

export function jumpStrip(): number {
	const handle = stripHandle;
	if (handle === null) { throw new Error("the strip has no handle yet"); }
	handle.scrollTo({ x: 0, y: 40, animated: false });
	return heardScroll;
}

export function heardStripScroll(): number {
	return heardScroll;
}
