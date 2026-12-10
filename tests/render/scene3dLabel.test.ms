import { element } from "../../src/macros/ui/element";
import { HostNode, mockNode, mockHost, render } from "../../src/render/host";
import { Void } from "../../src/components/primitives";
import { Scene3D, Label3D } from "../../src/components/scene3d";
import { rgba } from "../../../void/src/void2d/types";
import { FontId } from "../../../void/src/void2d/font";
import { Align } from "../../../void/src/void2d/textLayout";

function mountError(body: () => void): string {
	try { body(); } catch (error) { return error.message; }
	return "";
}

test "Label3D refuses a mount outside Scene3D before it allocates a label" {
	const message = mountError((): void => {
		render(element(<Void><Label3D text="lost" /></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	});
	assert message === "Label3D: mount inside Scene3D within Void", message;
}

test "Label3D refuses half an outline before it allocates a label" {
	const message = mountError((): void => {
		render(element(<Void><Scene3D>
			<Label3D text="edge" outlineWidth={1.0} />
		</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	});
	assert message === "Label3D: provide outlineWidth and outlineColor together", message;
	const other = mountError((): void => {
		render(element(<Void><Scene3D>
			<Label3D text="edge" outlineColor={rgba(0.0, 0.0, 0.0, 1.0)} />
		</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	});
	assert other === "Label3D: provide outlineWidth and outlineColor together", other;
}

test "Label3D refuses textStyle beside fontFamily, and a fontWeight with no fontFamily, before it allocates a label" {
	const both = mountError((): void => {
		render(element(<Void><Scene3D>
			<Label3D text="edge" fontFamily="Stat" textStyle={{ font: 0 as FontId, size: 16.0, letterSpacing: 0.0, lineSpacing: 0.0, maxWidth: 0.0, align: Align.Left }} />
		</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	});
	assert both === "Label3D: textStyle carries its own font; give textStyle or fontFamily, fontWeight and fontStyle, not both", both;
	const bare = mountError((): void => {
		render(element(<Void><Scene3D>
			<Label3D text="edge" fontWeight="bold" />
		</Scene3D></Void>), mockHost(), mockNode("root") as unknown as HostNode);
	});
	assert bare === "Label3D: fontWeight and fontStyle choose a face in a fontFamily; give the fontFamily", bare;
}
