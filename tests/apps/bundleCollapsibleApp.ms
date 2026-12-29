import { element } from "../../src/macros/ui/element";
import { render, View } from "../../src/index";
import { Collapsible } from "../../src/components/collapsible";
import { domHost, documentBody } from "../../src/platform/browser/dom";

render(element(<Collapsible collapsed={false}><View style={{ width: 10, height: 10 }} /></Collapsible>), domHost(), documentBody());
