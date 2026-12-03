import { createSignal } from "../../src/core/signal";
import { HostNode, mockNode, mockHost, render, mockToString } from "../../src/render/host";
import { flush, resetErrorHalt } from "../../src/core/runtime";
import { refreshReset } from "../../src/render/refresh";

const [tick, setTick] = createSignal<int32>(1);
let bodyRuns = 0;

function TickProbe(): NeonNode {
	bodyRuns += 1;
	const seen = tick();
	return <p>{`tick ${seen}`}</p>;
}

function App(): NeonNode {
	return <section><TickProbe /></section>;
}

test "a component body's untracked read under Refresh is refused in debug and not tracked in release, as without Refresh" {
	refreshReset();
	const root = mockNode("root");
	let message = "";
	let dispose: (() => void) | null = null;
	try {
		dispose = render(<App />, mockHost(), root as unknown as HostNode);
	} catch (e) {
		message = e.message;
	}
	resetErrorHalt();
	when (debug) {
		assert message.indexOf("[STRICT_READ_UNTRACKED]") >= 0, "got [" + message + "] " + mockToString(root);
	} else {
		assert message === "", "a release build reads without a check: [" + message + "]";
		setTick(2);
		flush();
		assert bodyRuns === 1, `the body ran ${bodyRuns} times: an untracked read must not rerun it`;
	}
	if (dispose !== null) { (dispose as () => void)(); }
}
