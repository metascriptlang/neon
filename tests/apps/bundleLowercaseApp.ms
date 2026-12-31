import { element } from "../../src/macros/ui/element";
import { render } from "../../src/render/host";
import { domHost, documentBody } from "../../src/platform/browser/dom";

render(element(<view testID="box"><text>Hello</text></view>), domHost(), documentBody());
