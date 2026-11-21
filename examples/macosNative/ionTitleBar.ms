// An Ion window opened with an overlay titlebar: Neon draws under it, keeps its inset clear, and a press on the bar
// strip drags the window.
//   msc build examples/macosNative/ionTitleBar.ms --output=out/macosIonTitleBar
//   out/macosIonTitleBar            (run from the neon checkout: the font path is relative)
//   out/macosIonTitleBar --check    exits 0 when the open window reports a non-zero inset

import { createSignal } from "../../src/core/signal";
import { element } from "../../src/macros/ui/element";
import { NeonNode } from "../../src/render/node";
import { Void, View, Text } from "../../src/components/primitives";
import { runWindow, DesktopOptions, desktopOptions, windowTitleBarInset, startWindowDrag } from "../../src/platform/ion/window";
import { harnessIsCheck } from "./harness.h";
import { exit } from "std/process";

when (macos) {
	@compile("./harness.m", "-fobjc-arc");
}

function App(): NeonNode {
	const [inset, setInset] = createSignal({ height: 0, leading: 0 });
	setTimeout((): void => {
		const now = windowTitleBarInset();
		setInset({ height: now.height, leading: now.leading });
		if (harnessIsCheck() !== 0) {
			const ok = now.height > 0 && now.leading > 0;
			console.log(`${ok ? "ok  " : "FAIL"} inset height=${now.height} leading=${now.leading}, want both above 0`);
			exit(ok ? 0 : 1);
		}
	}, 500);
	return element(
		<Void style={{ backgroundColor: "#1e1e2e" }}>
			<View style={{ height: inset().height, paddingLeft: inset().leading, backgroundColor: "#313244", justifyContent: "center" }}
				onPointerDown={(): void => { startWindowDrag(); }}>
				<Text style={{ color: "#cdd6f4" }}>Drag me</Text>
			</View>
			<Text style={{ color: "#a6e3a1", padding: 16 }}>{`inset ${inset().height} x ${inset().leading}`}</Text>
		</Void>
	);
}

const opts: DesktopOptions = { ...desktopOptions("Neon overlay titlebar", 480, 240), font: "../void/assets/font.ttf", titleBar: "overlay" };
exit(runWindow(opts, App));
