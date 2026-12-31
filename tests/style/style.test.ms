// Typed style sheet → host.features.setStyle → void host projection → yoga layout.
// S1 (docs/STYLE.md §9): static styles only — no variants, no layering, no
// reactive fields. The legacy string-attr path must keep working alongside it.

import { element } from "../../src/macros/ui/element";
import { NeonNode, el, attr, evt, text, dynText } from "../../src/render/node";
import { render } from "../../src/render/host";
import { createVoidHost, layoutOf, layoutPassAt, VoidNode } from "../../src/platform/void/host";
import { content, local } from "../../../void/src/void2d/node";
import { createStyles, styleOf } from "../../src/macros/ui/style";

const sheet = createStyles({
	box: { flexDirection: "column", width: 200, height: 120 },
	row: { height: 20 },
	btn: { width: 80, height: 40 },
});

test "typed style sheet drives void layout" {
	const app = element(
		<div style={sheet.box}>
			<p style={sheet.row}>Hi</p>
			<button style={sheet.btn}>+</button>
		</div>
	);
	const vh = createVoidHost();
	render(app, vh.host, vh.root);

	const div = vh.tree.childrenOf(vh.root as VoidNode)[0];
	assert vh.tree.childrenOf(div).length === 2, "div has p + button";
	const p = vh.tree.childrenOf(div)[0];
	const button = vh.tree.childrenOf(div)[1];

	assert div.flex !== null, "div style projected to FlexStyle";
	assert button.flex !== null, "button style projected to FlexStyle";

	layoutPassAt(layoutOf(vh.tree, div), 200.0, 120.0);
	assert button.ref.content().w === 80.0, "button width from typed style";
	assert button.ref.content().h === 40.0, "button height from typed style";
	assert p.ref.local().y === 0.0, "p at top of column";
	assert button.ref.local().y === 20.0, "button below p";
}

test "legacy string style attr still works" {
	const app = element(<div style="width:50;height:10"></div>);
	const vh = createVoidHost();
	render(app, vh.host, vh.root);

	const div = vh.tree.childrenOf(vh.root as VoidNode)[0];
	assert div.flex !== null, "string style still parsed";
	layoutPassAt(layoutOf(vh.tree, div), 50.0, 10.0);
	assert div.ref.content().w === 50.0, "string style width survives";
}

test "inline style literal routes through the typed channel" {
	const app = element(<div style={{ width: 40, height: 10 }}></div>);
	const vh = createVoidHost();
	render(app, vh.host, vh.root);
	const div = vh.tree.childrenOf(vh.root as VoidNode)[0];
	assert div.flex !== null, "inline literal projected";
	layoutPassAt(layoutOf(vh.tree, div), 40.0, 10.0);
	assert div.ref.content().w === 40.0, "inline width applies";
}

test "a style prop attaches a Style to the node" {
	const styled = createVoidHost();
	render(<div style={sheet.btn}></div>, styled.host, styled.root);
	assert styled.tree.childrenOf(styled.root as VoidNode)[0].flex !== null, "the host received the style";
	const plain = createVoidHost();
	render(<div></div>, plain.host, plain.root);
	const unstyled = plain.tree.childrenOf(plain.root as VoidNode)[0];
	assert unstyled.style === null, "no authored style was attached";
	assert unstyled.flex !== null, "an unstyled element still has default layout";
}
