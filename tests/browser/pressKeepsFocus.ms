import { domHost, documentBody } from "../../src/platform/browser/dom";
import { render } from "../../src/render/host";
import { element } from "../../src/macros/ui/element";
import { Text, TextInput, View } from "../../src/components/primitives";
import { createSignal } from "../../src/core/signal";
import { NeonEvent, preventDefault } from "../../src/render/event";

const [log, setLog] = createSignal("");

render(element(<View>
	<TextInput accessibilityLabel="Field" style={{ width: 200, height: 40 }} />
	<View onPointerDown={(e: NeonEvent): void => { setLog(log() + `around ${e.defaultPrevented};`); }}>
		<View accessibilityLabel="Keeps" style={{ width: 200, height: 40 }} onPointerDown={(e: NeonEvent): void => { e.preventDefault(); }} />
		<View style={{ width: 200 }} onPointerDownCapture={(e: NeonEvent): void => { e.preventDefault(); }}>
			<View accessibilityLabel="Keeps first" style={{ width: 200, height: 40 }} />
		</View>
		<View accessibilityLabel="Takes" style={{ width: 200, height: 40 }} />
	</View>
	<span id="log">{log()}</span>
</View>), domHost(), documentBody());
