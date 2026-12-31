// The same hundred rows on whichever host the build picked (bench/hosts/run.sh), changing by a fixed timetable that
// driver.m measures: one label from 11 s, a hundred from 15 s, each at every frame. HOSTS_ONLY=scroll|one|many keeps to
// one part for 40 s, for a profiler, and HOSTS_WAY=40 scrolls so many points a frame in place of 5.
// HOSTS_ONLY=list scrolls a FlatList of ten thousand of the same rows, which mounts them as they come.
// HOSTS_ONLY=churn takes the hundred rows away and puts them back a hundred times, and prints the memory as it goes.
import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { For, Show } from "../../src/macros/ui/flow";
import { NeonNode } from "../../src/render/node";
import { Pressable, ScrollView, Text, View } from "../../src/components/primitives";
import { FlatList, ListRenderItemInfo } from "../../src/components/flatList";
import { hostsMemory, hostsOnly } from "./driver.h";

when (macos || ios) { @compile("./driver.m", "-fobjc-arc"); }

const WORDS = [
	"Lunch at noon", "The build is green again after the fix to the scroller",
	"Xin chào, tối nay mình ăn gì?", "Ok", "A longer message that has to wrap onto a second line here",
];
const ROWS = 100;
const [one, setOne] = createSignal(0);
const [many, setMany] = createSignal(0);
const [there, setThere] = createSignal(true);

function Row(props: { index: number }): NeonNode {
	const count = (): number => (props.index === 0 ? one() : 0) + many();
	return element(
		<View style={{ flexDirection: "row", alignItems: "center", gap: 8, marginBottom: 6, padding: 10, borderRadius: 14, backgroundColor: "#212633" }}>
			<View style={{ width: 30, height: 30, borderRadius: 15, backgroundColor: "#f38ba8" }} />
			<View style={{ flexGrow: 1, flexShrink: 1 }}>
				<Text style={{ fontSize: 15, fontWeight: "bold", color: "#ffffff" }}>Row {String(props.index + 1)}</Text>
				<Text style={{ fontSize: 13, color: "#a8b2c7" }}>{WORDS[props.index % WORDS.length]}</Text>
			</View>
			<Pressable
				style={{ paddingLeft: 10, paddingRight: 10, height: 30, borderRadius: 15, justifyContent: "center", backgroundColor: "#fab387" }}
				onPress={(): void => { setOne(one() + 1); }}
			>
				<Text style={{ fontSize: 14, color: "#11111b" }}>{String(count())}</Text>
			</Pressable>
		</View>
	);
}

export function Rows(): NeonNode {
	const rows: number[] = [];
	for (let i = 0; i < ROWS; i++) { rows.push(i); }
	const every = (from: number, to: number, change: () => void): void => {
		const start = performance.now();
		const step = (): void => {
			change();
			if (performance.now() - start < to) { setTimeout(step, 16); }
		};
		setTimeout(step, from);
	};
	const tickOne = (): void => { setOne(one() + 1); };
	const tickMany = (): void => { setMany(many() + 1); };
	if (hostsOnly("list")) {
		for (let i = ROWS; i < 10000; i++) { rows.push(i); }
		return element(
			<FlatList
				data={rows} style={{ flexGrow: 1, flexShrink: 1, backgroundColor: "#000000" }}
				renderItem={(info: ListRenderItemInfo<number>): NeonNode => element(<Row index={info.item} />)}
			/>
		);
	}
	if (hostsOnly("one")) { every(1000, 40000, tickOne); }
	if (hostsOnly("many")) { every(1000, 40000, tickMany); }
	if (hostsOnly("churn")) {
		let turns = 0;
		const turn = (): void => {
			if (turns % 40 === 0) { hostsMemory(`${turns / 2} times`); }
			if (turns === 200) { console.error("end"); return; }
			turns += 1;
			setThere(!there());
			setTimeout(turn, 100);
		};
		setTimeout(turn, 3000);
	}
	if (hostsOnly("")) {
		every(11000, 14000, tickOne);
		every(15000, 18000, tickMany);
	}
	return element(
		<View style={{ flexGrow: 1, flexShrink: 1, backgroundColor: "#000000" }}>
			<Show when={there()}>
				<ScrollView style={{ flexGrow: 1, flexShrink: 1 }}>
					<For each={rows}>{(i: number): NeonNode => element(<Row index={i} />)}</For>
				</ScrollView>
			</Show>
		</View>
	);
}
