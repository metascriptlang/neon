import { Node, bindSym } from "std/meta";
import {
	LiveNode, LiveNodes, For, ForKeyedBy, ForUnkeyed, Show, ShowKeyed, ShowWith, ShowKeyedWith, Match, Case, CaseKeyed, CaseWith, CaseKeyedWith,
} from "./flow";
import { HtmlElements, HtmlGlobalAttributes } from "../../render/htmlTags";

// These names live apart from the element macro because bindSym(name) at an expansion looks in the macro's own module
// before the app's file (.inbox/compiler 2026-12-31-bindsym-of-a-computed-name-…): imported there, they would hide an app's own Show.
export function flowTags(): Node[] {
	return [
		bindSym("LiveNode") as Node, bindSym("LiveNodes") as Node, bindSym("For") as Node, bindSym("ForKeyedBy") as Node, bindSym("ForUnkeyed") as Node,
		bindSym("Show") as Node, bindSym("ShowKeyed") as Node, bindSym("ShowWith") as Node, bindSym("ShowKeyedWith") as Node,
		bindSym("Match") as Node, bindSym("Case") as Node, bindSym("CaseKeyed") as Node, bindSym("CaseWith") as Node, bindSym("CaseKeyedWith") as Node,
	];
}

export function htmlTables(): Node[] { return [bindSym("HtmlElements") as Node, bindSym("HtmlGlobalAttributes") as Node]; }
