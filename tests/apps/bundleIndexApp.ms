import { element } from "../../src/macros/ui/element";
import { render, View } from "../../src/index";
import { domHost, documentBody } from "../../src/platform/browser/dom";

render(element(<View style={{ width: 10, height: 10 }} />), domHost(), documentBody());
