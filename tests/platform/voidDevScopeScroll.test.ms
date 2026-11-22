import { element } from "../../src/macros/ui/element";
import { resetErrorHalt } from "../../src/core/runtime";
import { render, HostNode } from "../../src/render/host";
import { NeonNode } from "../../src/render/hostTypes";
import { Void, View, Text, ScrollView } from "../../src/components/primitives";
import { VoidNode } from "../../src/platform/void/host";
import { AreaWindow, WindowArea, windowHost, windowNode, deliverResize } from "../../src/platform/void/windowHost";
import { NodeRef, scroll } from "../../../void/src/void2d/node";
import { FontId, addFont } from "../../../void/src/void2d/font";
import { DevScope, DevRef, DevRefusal, DevActRefusal, ScopeNode, openDevScope, scopeTree, scopeScroll } from "../../src/devtools/scope";

function loadedFont(): FontId {
	const r = addFont("../void/assets/font.ttf");
	if (!r.ok) { throw new Error("the test font did not load from ../void/assets/font.ttf"); }
	return r.value;
}

function testWindow(areas: WindowArea[]): AreaWindow {
	return {
		name: "dev scope scroll window",
		font: loadedFont(),
		pixelWidth: (): int32 => 640 as int32,
		pixelHeight: (): int32 => 360 as int32,
		requestFrame: (): void => {},
		dirty: (): void => {},
		setImeRect: (pixelX: int32, pixelY: int32, pixelW: int32, pixelH: int32): void => {},
		opened: (area: WindowArea): void => { areas.push(area); },
		released: (area: WindowArea): void => {},
	};
}

class Fixture {
	area: WindowArea;
	inner: DevScope;
	held: DevScope;
	plain: DevScope;
	outer: VoidNode;
	dispose: () => void;

	constructor(area: WindowArea, inner: DevScope, held: DevScope, plain: DevScope, outer: VoidNode, dispose: () => void) {
		this.area = area;
		this.inner = inner;
		this.held = held;
		this.plain = plain;
		this.outer = outer;
		this.dispose = dispose;
	}
}

// Three scopes in a row: one holding its own ScrollView, one held inside a ScrollView outside it, one with nothing
// to scroll. Each box is 100x100, because a ScrollView grows to fill its parent.
function mount(): Fixture {
	resetErrorHalt();
	const areas: WindowArea[] = [];
	const dispose = render(element(
		<Void>
			<View style={{ flexDirection: "row" }}>
				<View style={{ width: 100, height: 100 }}>
					<ScrollView style={{ width: 100, height: 100 }}>
						<View style={{ width: 100, height: 300 }}><Text>top</Text></View>
					</ScrollView>
				</View>
				<View style={{ width: 100, height: 100 }}>
					<ScrollView style={{ width: 100, height: 100 }}>
						<View style={{ width: 100, height: 50 }}><Text>held</Text></View>
						<View style={{ width: 100, height: 300 }} />
					</ScrollView>
				</View>
				<View style={{ width: 100, height: 100 }}><Text>plain</Text></View>
			</View>
		</Void>
	), windowHost(testWindow(areas)), windowNode("window"));
	const area = areas[0];
	const tree = area.vh.tree;
	const row = tree.childrenOf(area.vh.root as VoidNode)[0];
	const boxes = tree.childrenOf(row);
	const outer = tree.childrenOf(boxes[1])[0];
	const heldRoot = tree.childrenOf(tree.childrenOf(outer)[0])[0];
	const inner = openDevScope(area.vh.host, boxes[0] as unknown as HostNode);
	const held = openDevScope(area.vh.host, heldRoot as unknown as HostNode);
	const plain = openDevScope(area.vh.host, boxes[2] as unknown as HostNode);
	if (!inner.ok || !held.ok || !plain.ok) { throw new Error("the scopes did not open"); }
	deliverResize(area, 640 as int32, 360 as int32, 1.0);
	area.vh.layout(area.logicalWidth(), area.logicalHeight());
	return new Fixture(area, inner.value, held.value, plain.value, outer, dispose);
}

function rootOf(scope: DevScope): ScopeNode {
	const t = scopeTree(scope, { maxNodes: 100 as int32, maxDepth: 10 as int32 });
	if (!t.ok) { throw new Error(`tree refused: ${t.error.detail}`); }
	return t.value.root;
}

function textY(n: ScopeNode, text: string): float32 {
	if (n.text === text) { return n.y; }
	for (const c of n.children) {
		const y = textY(c, text);
		if (y > -1.0e9) { return y; }
	}
	return -1.0e10;
}

function why(r: Result<void, DevActRefusal>): string {
	return r.ok ? "ok" : `${r.error.reason.toString()}: ${r.error.detail}`;
}

test "a scroll in a scope moves its own ScrollView's content by that many points, as a later tree shows" {
	const f = mount();
	const before = textY(rootOf(f.inner), "top");
	const r = scopeScroll(f.inner, rootOf(f.inner).ref, 0.0, 120.0);
	assert r.ok, why(r);
	const after = textY(rootOf(f.inner), "top");
	assert before - after === 120.0, `the content moved up by 120: before ${before}, after ${after}`;
	f.dispose();
}

test "a scroll whose wheel would move a ScrollView outside the scope is refused as intercepted, and nothing moves" {
	const f = mount();
	const r = scopeScroll(f.held, rootOf(f.held).ref, 0.0, 120.0);
	assert !r.ok && r.error.reason === DevRefusal.Intercepted, why(r);
	assert ((f.outer.scroller as NodeRef).scroll().y) === 0.0, `the outside ScrollView stayed: ${(f.outer.scroller as NodeRef).scroll().y}`;
	f.dispose();
}

test "a scroll where nothing under the point scrolls or listens is refused as unsupported" {
	const f = mount();
	const r = scopeScroll(f.plain, rootOf(f.plain).ref, 0.0, 120.0);
	assert !r.ok && r.error.reason === DevRefusal.Unsupported, why(r);
	f.dispose();
}
