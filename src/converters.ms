// Prelude surface for build.ms globalImports — makes bare JSX work in any
// Neon file with zero imports:
//
//   render(<App/>, host, parent);        // converter fires at the parameter boundary
//
// A bare <jsx/> lowers wherever a NeonNode is expected — a component's return, an
// annotated const, a render call — because the converter is selected by that type.
//
// Every file of an app sees what this module exports, so it holds what an author writes and nothing the emitted code
// calls: the macros bind that themselves (tests/macros/innerNameNotInScopeRejected.ms).

import { Node, NodeKind } from "std/meta";
import { NeonNode } from "./render/hostTypes";

export { element } from "./macros/ui/element";
export { Accessor } from "./core/signal";
export { NeonNode } from "./render/hostTypes";
export { render } from "./render/host";
export { renderToString } from "./render/ssr";

when (js) {
	export {
		DOMRect,
		TextMetrics,
		CanvasRenderingContext2D,
		HTMLElement,
		HTMLAnchorElement,
		HTMLAreaElement,
		HTMLMediaElement,
		HTMLAudioElement,
		HTMLBaseElement,
		HTMLQuoteElement,
		HTMLBodyElement,
		HTMLBRElement,
		HTMLButtonElement,
		HTMLCanvasElement,
		HTMLTableCaptionElement,
		HTMLTableColElement,
		HTMLDataElement,
		HTMLDataListElement,
		HTMLModElement,
		HTMLDetailsElement,
		HTMLDialogElement,
		HTMLDivElement,
		HTMLDListElement,
		HTMLEmbedElement,
		HTMLFieldSetElement,
		HTMLFormElement,
		HTMLHeadingElement,
		HTMLHeadElement,
		HTMLHRElement,
		HTMLHtmlElement,
		HTMLIFrameElement,
		HTMLImageElement,
		HTMLInputElement,
		HTMLLabelElement,
		HTMLLegendElement,
		HTMLLIElement,
		HTMLLinkElement,
		HTMLMapElement,
		HTMLMenuElement,
		HTMLMetaElement,
		HTMLMeterElement,
		HTMLObjectElement,
		HTMLOListElement,
		HTMLOptGroupElement,
		HTMLOptionElement,
		HTMLOutputElement,
		HTMLParagraphElement,
		HTMLPictureElement,
		HTMLPreElement,
		HTMLProgressElement,
		HTMLScriptElement,
		HTMLSelectElement,
		HTMLSlotElement,
		HTMLSourceElement,
		HTMLSpanElement,
		HTMLStyleElement,
		HTMLTableElement,
		HTMLTableSectionElement,
		HTMLTableCellElement,
		HTMLTemplateElement,
		HTMLTextAreaElement,
		HTMLTimeElement,
		HTMLTitleElement,
		HTMLTableRowElement,
		HTMLTrackElement,
		HTMLUListElement,
		HTMLVideoElement,
		HTMLElementTagNameMap,
	} from "./render/htmlElements";
}

export converter jsxToNode(n: Node): NeonNode {
	return { kind: NodeKind.MacroInvocation, line: n.line, column: n.column, macroName: "element", macroArgs: [n] };
}

export { For, ForList, Repeat, Show, Match, Case, Errored, Loading } from "./macros/ui/flow";
export { refreshPass } from "./macros/refresh";
