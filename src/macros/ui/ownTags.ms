import { Node, bindSym } from "std/meta";
import {
	LiveNode as _LiveNode, LiveNodes as _LiveNodes, For as _For, ForKeyedBy as _ForKeyedBy, ForUnkeyed as _ForUnkeyed, Show as _Show, ShowKeyed as _ShowKeyed,
	ShowWith as _ShowWith, ShowKeyedWith as _ShowKeyedWith, Match as _Match, Case as _Case, CaseKeyed as _CaseKeyed, CaseWith as _CaseWith, CaseKeyedWith as _CaseKeyedWith,
} from "./flow";
import { HtmlElements as _HtmlElements, HtmlGlobalAttributes as _HtmlGlobalAttributes } from "../../render/htmlTags";

// These names live apart from the element macro because bindSym(name) at an expansion looks in the macro's own module
// before the app's file (.inbox/compiler 2026-12-31-bindsym-of-a-computed-name-…): imported there, they would hide an app's own Show.
export function flowTags(): Node[] {
	return [
		bindSym("_LiveNode") as Node, bindSym("_LiveNodes") as Node, bindSym("_For") as Node, bindSym("_ForKeyedBy") as Node, bindSym("_ForUnkeyed") as Node,
		bindSym("_Show") as Node, bindSym("_ShowKeyed") as Node, bindSym("_ShowWith") as Node, bindSym("_ShowKeyedWith") as Node,
		bindSym("_Match") as Node, bindSym("_Case") as Node, bindSym("_CaseKeyed") as Node, bindSym("_CaseWith") as Node, bindSym("_CaseKeyedWith") as Node,
	];
}

export function htmlTables(): Node[] { return [bindSym("_HtmlElements") as Node, bindSym("_HtmlGlobalAttributes") as Node]; }
