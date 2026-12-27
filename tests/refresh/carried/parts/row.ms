import { createSignal } from "../../../../src/core/signal";

export function Row(props: { name: string }): NeonNode {
	const [count, setCount] = createSignal(0);
	return <p>{props.name}{count().toString()}</p>;
}
